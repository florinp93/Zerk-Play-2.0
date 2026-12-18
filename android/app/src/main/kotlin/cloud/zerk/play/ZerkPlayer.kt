package cloud.zerk.play

import android.app.Activity
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.text.SpannableString
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.util.Log
import android.view.Gravity
import android.view.SurfaceView
import android.view.View
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.text.Cue
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.util.Util
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.FormatHolder
import androidx.media3.exoplayer.hls.HlsManifest
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.text.TextOutput
import androidx.media3.exoplayer.util.EventLogger
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.VideoRendererEventListener
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.SubtitleView
import io.flutter.plugin.common.BinaryMessenger
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.AssHandlerConfig
import io.github.peerless2012.ass.media.render.AssRenderer
import io.github.peerless2012.ass.media.type.AssRenderType
import io.github.peerless2012.ass.media.widget.AssSubtitleView
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

@OptIn(UnstableApi::class)
class ZerkPlayer(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener {

    private val methods = MethodChannel(messenger, "zerk/player")
    private val eventChannel = EventChannel(messenger, "zerk/player/events")
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    private var layer: FrameLayout? = null
    private var frame: AspectRatioFrameLayout? = null
    private var surface: SurfaceView? = null
    private var subtitles: SubtitleView? = null

    private var subtitleShadow: SubtitleView? = null

    private var assHandler: AssHandler? = null

    private val assFonts = mutableSetOf<String>()

    private var subtitleBox = false

    private var lastCues: List<Cue> = emptyList()

    private var subtitlePadding = 40f / 720

    private var subtitleLift = 0f

    private var resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT

    private var scope = 0f
    private var anamorphic = 1f
    private var videoAspect = 0f

    private var videoDecoder: String? = null

    private var audioDecoder: String? = null

    private var audioPassthrough: Boolean? = null

    private var shadowOffset = 2f / 720
    private var player: ExoPlayer? = null
    val playing: Boolean get() = player?.isPlaying == true

    private var mediaUrl: Uri? = null
    private val externalSubs = mutableListOf<MediaItem.SubtitleConfiguration>()

    private var pendingAudio: Int? = null
    private var pendingSub: Int? = null
    private var pendingExternalId: String? = null

    @Volatile private var copiedDolbyVision: String? = null

    private var announceLoaded = false

    @Volatile private var downmix = false
    @Volatile private var decodeAudio = false
    @Volatile private var subtitleDelayUs = 0L
    private var reselectingAudio = false
    private val reenableAudio = Runnable { finishAudioReselect() }
    private val loadDiagnostics = Runnable { logLoadState("not loaded after ${LOAD_DIAGNOSTIC_MS / 1000} s") }

    private val ticker = object : Runnable {
        override fun run() {
            emitState()
            main.postDelayed(this, 500)
        }
    }

    init {
        methods.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    fun attach(layer: FrameLayout) {
        this.layer = layer
    }

    fun pause() {
        player?.pause()
    }

    fun release() {
        close()
        methods.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "open" -> {
                    open(
                        call.argument<Map<String, Any?>>("subtitleStyle") ?: emptyMap(),
                        call.argument<List<String>>("passthrough"),
                        call.argument<Boolean>("encodeAc3") == true,
                        call.argument<Boolean>("downmix") == true,
                        DownmixTuning.from(call.argument<Map<String, Any?>>("downmixConfig")),
                    )
                    result.success(null)
                }
                "load" -> {
                    load(
                        Uri.parse(call.argument<String>("url")!!),
                        (call.argument<Number>("startMs") ?: 0).toLong(),
                        call.argument<Int>("audio"),
                        call.argument<Int>("sub"),
                        call.argument<String>("dolbyVision"),
                        call.argument<Boolean>("decodeAudio") == true,
                    )
                    result.success(null)
                }
                "play" -> { player?.play(); result.success(null) }
                "pause" -> { player?.pause(); result.success(null) }
                "togglePause" -> {
                    player?.let { if (it.isPlaying || it.playWhenReady) it.pause() else it.play() }
                    emitState()
                    result.success(null)
                }
                "seekTo" -> {
                    player?.seekTo((call.argument<Number>("ms") ?: 0).toLong())
                    emitState()
                    result.success(null)
                }
                "selectTrack" -> {
                    selectTrack(call.argument<String>("type")!!, call.argument<String>("id"))
                    result.success(null)
                }
                "addSubtitle" -> {
                    addSubtitle(
                        Uri.parse(call.argument<String>("url")!!),
                        call.argument<String>("format") ?: "srt",
                        call.argument<String>("title"),
                        call.argument<String>("language"),
                        call.argument<List<String>>("fonts").orEmpty(),
                    )
                    result.success(null)
                }
                "subtitleLift" -> {
                    subtitleLift = (call.argument<Number>("fraction") ?: 0).toFloat()
                    liftSubtitles()
                    result.success(null)
                }
                "downmix" -> {
                    setDownmix(call.argument<Boolean>("enabled") == true)
                    result.success(null)
                }
                "subtitleDelay" -> {
                    subtitleDelayUs = (call.argument<Number>("us") ?: 0).toLong()
                    result.success(null)
                }
                "speed" -> {
                    player?.setPlaybackSpeed((call.argument<Number>("speed") ?: 1).toFloat())
                    result.success(null)
                }
                "resizeMode" -> {
                    resizeMode = when (call.argument<String>("mode")) {
                        "zoom" -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                        "fill" -> AspectRatioFrameLayout.RESIZE_MODE_FILL
                        else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
                    }
                    frame?.resizeMode = resizeMode
                    result.success(null)
                }
                "screen" -> {
                    scope = (call.argument<Number>("scope") ?: 0).toFloat()
                    anamorphic = (call.argument<Number>("anamorphic") ?: 1).toFloat().coerceAtLeast(1f)
                    applyScreen()
                    updateAspect()
                    result.success(null)
                }
                "matchRefresh" -> result.success(DisplayModes.match(activity, (call.argument<Number>("fps") ?: 0).toDouble()))
                "stats" -> result.success(stats())
                "subtitleStyle" -> {
                    restyleSubtitles(call.argument<Map<String, Any?>>("style") ?: emptyMap())
                    result.success(null)
                }
                "displayHdr" -> result.success(DeviceCaps.displayHdr(activity))
                "capabilities" -> result.success(DeviceCaps.query(activity))
                "close" -> {
                    if (call.argument<Boolean>("keepRefresh") != true) DisplayModes.restore(activity)
                    close()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            Log.e(TAG, "${call.method} failed", e)
            result.error("player", e.message, null)
        }
    }

    private fun open(
        subtitleStyle: Map<String, Any?>, passthrough: List<String>?, encodeAc3: Boolean,
        downmixOn: Boolean, tuning: DownmixTuning?,
    ) {
        val layer = layer ?: throw IllegalStateException("No video layer")
        if (player != null) return
        downmix = downmixOn && tuning != null
        subtitleDelayUs = 0L
        val downmixProcessor = DialogueDownmixProcessor(tuning) { downmix }

        val surface = SurfaceView(activity).apply { keepScreenOn = true }
        val frame = AspectRatioFrameLayout(activity).apply {
            resizeMode = this@ZerkPlayer.resizeMode
            addView(surface, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        val shadow = SubtitleView(activity).apply { applyStyle(this, subtitleStyle, shadow = true) }
        val subtitles = SubtitleView(activity).apply { applyStyle(this, subtitleStyle, shadow = false) }
        layer.addView(frame, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT, Gravity.CENTER))
        layer.addView(shadow, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        layer.addView(subtitles, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        shadowOffset = (subtitleStyle["shadowOffsetFraction"] as? Number)?.toFloat() ?: (2f / 720)
        shadow.addOnLayoutChangeListener { v, _, top, _, bottom, _, _, _, _ ->
            val px = (bottom - top) * shadowOffset
            v.translationX = px
            v.translationY = px
        }
        layer.visibility = View.VISIBLE
        layer.addOnLayoutChangeListener(screenListener)

        val ass = if (subtitleStyle["applyEmbeddedStyles"] as? Boolean == true) createAssHandler() else null

        val renderers = object : DefaultRenderersFactory(activity) {
            override fun buildVideoRenderers(
                context: Context, extensionRendererMode: Int, mediaCodecSelector: MediaCodecSelector,
                enableDecoderFallback: Boolean, eventHandler: Handler, eventListener: VideoRendererEventListener,
                allowedVideoJoiningTimeMs: Long, out: ArrayList<Renderer>,
            ) {
                super.buildVideoRenderers(context, extensionRendererMode, mediaCodecSelector, enableDecoderFallback,
                    eventHandler, eventListener, allowedVideoJoiningTimeMs, out)
                val i = out.indexOfFirst { it is MediaCodecVideoRenderer }
                if (i >= 0) out[i] = CopiedDolbyVisionRenderer(context, mediaCodecSelector, allowedVideoJoiningTimeMs,
                    enableDecoderFallback, eventHandler, eventListener) { copiedDolbyVision }
            }

            override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink? {
                val sink = DefaultAudioSink.Builder(context)
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioOutputPlaybackParameters(enableAudioTrackPlaybackParams)
                    .setAudioProcessors(arrayOf(downmixProcessor))
                    .build()
                return Ac3EncodingAudioSink(sink, passthroughEncodings(passthrough), encodeAc3, { downmix }) { decodeAudio }
            }

            override fun buildMiscellaneousRenderers(
                context: Context, eventHandler: Handler, extensionRendererMode: Int, out: ArrayList<Renderer>,
            ) {
                super.buildMiscellaneousRenderers(context, eventHandler, extensionRendererMode, out)
                if (ass != null) out.add(SubtitleDelayRenderer(AssRenderer(ass)) { subtitleDelayUs })
            }

            override fun buildTextRenderers(
                context: Context, output: TextOutput, outputLooper: Looper, extensionRendererMode: Int, out: ArrayList<Renderer>,
            ) {
                super.buildTextRenderers(context, output, outputLooper, extensionRendererMode, out)
                for (i in out.indices) out[i] = SubtitleDelayRenderer(out[i]) { subtitleDelayUs }
            }
        }
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
            .setEnableDecoderFallback(true)
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("ZerkPlay/2.0 (Android TV)")
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
        val sources = DefaultMediaSourceFactory(DefaultDataSource.Factory(activity, http), ZerkExtractors(ass))
        if (ass != null) sources.setSubtitleParserFactory(ZerkAssParserFactory(ass))
        val exo = ExoPlayer.Builder(activity, renderers)
            .setMediaSourceFactory(sources)
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(),
                true,
            )
            .setHandleAudioBecomingNoisy(true)
            .setSeekBackIncrementMs(10_000)
            .setSeekForwardIncrementMs(10_000)
            .build()
        exo.setVideoSurfaceView(surface)
        if (ass != null) {
            frame.addView(AssSubtitleView(activity, ass), FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
            ass.init(exo)
        }
        assHandler = ass
        exo.addListener(this)
        exo.addAnalyticsListener(EventLogger())
        exo.addAnalyticsListener(object : AnalyticsListener {
            override fun onVideoDecoderInitialized(
                eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long,
            ) {
                videoDecoder = decoderName
            }

            override fun onAudioDecoderInitialized(
                eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long,
            ) {
                audioDecoder = decoderName
            }

            override fun onAudioTrackInitialized(eventTime: AnalyticsListener.EventTime, audioTrackConfig: AudioSink.AudioTrackConfig) {
                audioPassthrough = !Util.isEncodingLinearPcm(audioTrackConfig.encoding)
            }
        })

        this.surface = surface
        this.frame = frame
        this.subtitles = subtitles
        this.subtitleShadow = shadow
        subtitlePadding = (subtitleStyle["bottomPaddingFraction"] as? Number)?.toFloat() ?: (40f / 720)
        this.player = exo
        main.post(ticker)
    }

    private fun createAssHandler(): AssHandler? = try {
        AssHandler(AssRenderType.OVERLAY_OPEN_GL, AssHandlerConfig(maxRenderPixels = 1920 * 1080)).also { it.ass }
    } catch (e: Throwable) {
        Log.e(TAG, "libass unavailable", e)
        logEvent("libass unavailable, using text subtitles: ${e.message}")
        null
    }

    private val screenListener = View.OnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> applyScreen() }

    private fun applyScreen() {
        val layer = layer ?: return
        val height = if (anamorphic > 1f) layer.height else scopeHeight(scope, layer.width, layer.height)
        val target = if (height >= layer.height) FrameLayout.LayoutParams.MATCH_PARENT else height
        for (view in listOfNotNull(frame, subtitleShadow, subtitles)) {
            val lp = view.layoutParams as? FrameLayout.LayoutParams ?: continue
            if (lp.height == target && lp.gravity == Gravity.CENTER) continue
            lp.height = target
            lp.gravity = Gravity.CENTER
            view.post { view.layoutParams = lp }
        }
    }

    private fun updateAspect() {
        if (videoAspect <= 0f) return
        frame?.setAspectRatio(videoAspect / anamorphic)
    }

    private fun liftSubtitles() {
        val padding = maxOf(subtitlePadding, subtitleLift)
        subtitles?.setBottomPaddingFraction(padding)
        subtitleShadow?.setBottomPaddingFraction(padding)
    }

    private fun restyleSubtitles(style: Map<String, Any?>) {
        subtitles?.let { applyStyle(it, style, shadow = false) }
        subtitleShadow?.let {
            applyStyle(it, style, shadow = true)
            shadowOffset = (style["shadowOffsetFraction"] as? Number)?.toFloat() ?: shadowOffset
            val px = it.height * shadowOffset
            it.translationX = px
            it.translationY = px
        }
        subtitles?.setCues(boxed(lastCues))
        subtitlePadding = (style["bottomPaddingFraction"] as? Number)?.toFloat() ?: subtitlePadding
        liftSubtitles()
    }

    private fun applyStyle(view: SubtitleView, style: Map<String, Any?>, shadow: Boolean) {
        fun num(key: String, default: Double) = (style[key] as? Number)?.toDouble() ?: default
        fun color(key: String, default: Long) = ((style[key] as? Number)?.toLong() ?: default).toInt()
        val embedded = style["applyEmbeddedStyles"] as? Boolean ?: true
        val box = style["background"] as? Boolean ?: false
        if (!shadow) subtitleBox = box
        view.visibility = if (shadow && box) View.GONE else View.VISIBLE
        val text = if (shadow) color("shadowColor", 0xFF000000) else color("textColor", 0xFFFFFFFF)
        val edge = if (shadow) color("shadowColor", 0xFF000000) else color("outlineColor", 0xFF000000)
        view.setStyle(
            CaptionStyleCompat(
                text,
                if (box) color("backgroundColor", 0x99000000) else Color.TRANSPARENT,
                Color.TRANSPARENT,
                if (box) CaptionStyleCompat.EDGE_TYPE_NONE else CaptionStyleCompat.EDGE_TYPE_OUTLINE,
                edge,
                Typeface.create("sans-serif", if (style["bold"] as? Boolean == true) Typeface.BOLD else Typeface.NORMAL),
            ),
        )
        view.setFractionalTextSize(num("textSizeFraction", 52.0 / 720).toFloat())
        view.setBottomPaddingFraction(num("bottomPaddingFraction", 40.0 / 720).toFloat())
        view.setApplyEmbeddedStyles(embedded)
        view.setApplyEmbeddedFontSizes(embedded)
    }

    private fun close() {
        main.removeCallbacks(ticker)
        main.removeCallbacks(reenableAudio)
        main.removeCallbacks(loadDiagnostics)
        reselectingAudio = false
        subtitleDelayUs = 0L
        layer?.removeOnLayoutChangeListener(screenListener)
        videoAspect = 0f
        assHandler?.release()
        assHandler = null
        assFonts.clear()
        player?.let {
            it.removeListener(this)
            it.release()
        }
        player = null
        videoDecoder = null
        audioDecoder = null
        audioPassthrough = null
        layer?.apply {
            removeAllViews()
            visibility = View.GONE
        }
        surface = null
        frame = null
        subtitles = null
        subtitleShadow = null
        mediaUrl = null
        externalSubs.clear()
    }

    private fun load(url: Uri, startMs: Long, audio: Int?, sub: Int?, dolbyVision: String?, decodeOnly: Boolean) {
        val exo = player ?: throw IllegalStateException("Player not open")
        mediaUrl = url
        decodeAudio = decodeOnly
        val profile = dolbyVision?.substringAfter('.')?.substringBefore('.')?.toIntOrNull()
        copiedDolbyVision = dolbyVision?.takeIf { profile in DeviceCaps.dolbyVisionProfiles }
        externalSubs.clear()
        pendingAudio = audio
        pendingSub = sub ?: 0
        pendingExternalId = null
        announceLoaded = true
        main.removeCallbacks(reenableAudio)
        reselectingAudio = false
        exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
            .clearOverrides()
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false)
            .build()
        exo.setMediaItem(buildItem(), startMs)
        exo.prepare()
        exo.playWhenReady = true
        logEvent("load ${url.path} start $startMs ms, audio decode only $decodeOnly")
        main.removeCallbacks(loadDiagnostics)
        main.postDelayed(loadDiagnostics, LOAD_DIAGNOSTIC_MS)
    }

    private fun logEvent(message: String) {
        Log.i(TAG, message)
        emit(mapOf("event" to "log", "message" to message))
    }

    private fun logLoadState(prefix: String) {
        val exo = player ?: return
        val state = when (exo.playbackState) {
            Player.STATE_IDLE -> "idle"
            Player.STATE_BUFFERING -> "buffering"
            Player.STATE_READY -> "ready"
            else -> "ended"
        }
        val groups = exo.currentTracks.groups.joinToString(" ") { g ->
            val f = if (g.length > 0) g.getTrackFormat(0) else null
            "${g.type}:${f?.sampleMimeType}${if (g.isSupported) "" else "(unsupported)"}"
        }
        logEvent("$prefix: $state, buffered ${exo.bufferedPosition} ms, position ${exo.currentPosition} ms, " +
            "playWhenReady ${exo.playWhenReady}, tracks [$groups], video decoder $videoDecoder, audio decoder $audioDecoder")
    }

    private fun buildItem(): MediaItem {
        val url = mediaUrl!!
        val builder = MediaItem.Builder().setUri(url).setSubtitleConfigurations(externalSubs.toList())
        if (url.path?.endsWith(".m3u8") == true) builder.setMimeType(MimeTypes.APPLICATION_M3U8)
        return builder.build()
    }

    private fun addSubtitle(url: Uri, format: String, title: String?, language: String?, fonts: List<String>) {
        val exo = player ?: return
        addFonts(fonts)
        val id = "zerkext:${externalSubs.size}"
        externalSubs += MediaItem.SubtitleConfiguration.Builder(url)
            .setId(id)
            .setMimeType(if (format == "ass") MimeTypes.TEXT_SSA else MimeTypes.APPLICATION_SUBRIP)
            .setLabel(title)
            .setLanguage(language)
            .build()
        pendingAudio = currentOrdinal(C.TRACK_TYPE_AUDIO)
        pendingSub = null
        pendingExternalId = id
        announceLoaded = false
        val position = exo.currentPosition
        val playing = exo.playWhenReady
        exo.setMediaItem(buildItem(), position)
        exo.prepare()
        exo.playWhenReady = playing
    }

    private fun addFonts(paths: List<String>) {
        val ass = assHandler ?: return
        var added = 0
        for (path in paths) {
            if (!assFonts.add(path)) continue
            try {
                val file = java.io.File(path)
                synchronized(ass) { ass.ass.addFont(file.name, file.readBytes()) }
                added++
            } catch (e: Throwable) {
                Log.e(TAG, "font $path failed", e)
            }
        }
        if (paths.isNotEmpty()) logEvent("libass fonts: $added new of ${paths.size} handed over")
    }

    private fun selectTrack(type: String, id: String?) {
        val exo = player ?: return
        val trackType = if (type == "audio") C.TRACK_TYPE_AUDIO else C.TRACK_TYPE_TEXT
        val params = exo.trackSelectionParameters.buildUpon()
        if (id == null) {
            params.clearOverridesOfType(trackType).setTrackTypeDisabled(trackType, true)
        } else {
            val (g, t) = id.split(":").map { it.toInt() }
            val group = exo.currentTracks.groups.getOrNull(g) ?: return
            params.setTrackTypeDisabled(trackType, false)
                .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, t))
        }
        exo.trackSelectionParameters = params.build()
    }

    private fun setDownmix(enabled: Boolean) {
        if (downmix == enabled) return
        downmix = enabled
        Log.i(TAG, "stereo downmix ${if (enabled) "on" else "off"}")
        val exo = player ?: return
        if (reselectingAudio || exo.currentTracks.groups.none { it.type == C.TRACK_TYPE_AUDIO }) return
        reselectingAudio = true
        exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
            .build()
        main.postDelayed(reenableAudio, AUDIO_RESELECT_TIMEOUT_MS)
    }

    private fun finishAudioReselect() {
        main.removeCallbacks(reenableAudio)
        if (!reselectingAudio) return
        reselectingAudio = false
        val exo = player ?: return
        exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false)
            .build()
    }

    private fun passthroughEncodings(codecs: List<String>?): Set<Int>? = codecs?.takeIf { it.isNotEmpty() }?.flatMap {
        when (it) {
            "ac3" -> listOf(C.ENCODING_AC3)
            "eac3" -> listOf(C.ENCODING_E_AC3, C.ENCODING_E_AC3_JOC)
            "dts" -> listOf(C.ENCODING_DTS, C.ENCODING_DTS_HD)
            "dtshd" -> listOf(C.ENCODING_DTS, C.ENCODING_DTS_HD)
            "truehd" -> listOf(C.ENCODING_DOLBY_TRUEHD)
            else -> emptyList()
        }
    }?.toSet()

    private fun isExternal(format: Format) = format.id?.contains("zerkext:") == true

    private fun isBroadcastCaption(format: Format): Boolean {
        val mime = format.sampleMimeType ?: return false
        return mime == MimeTypes.APPLICATION_CEA608 || mime == MimeTypes.APPLICATION_CEA708 ||
            (mime == MimeTypes.APPLICATION_MEDIA3_CUES && format.codecs?.let { it == MimeTypes.APPLICATION_CEA608 || it == MimeTypes.APPLICATION_CEA708 } == true)
    }

    private fun ownTracks(tracks: Tracks, type: Int): List<Pair<Int, Int>> {
        val own = mutableListOf<Pair<Int, Int>>()
        tracks.groups.forEachIndexed { g, group ->
            if (group.type != type) return@forEachIndexed
            for (t in 0 until group.length) {
                val format = group.getTrackFormat(t)
                if (!isExternal(format) && !isBroadcastCaption(format)) own += g to t
            }
        }
        val numbers = own.map { (g, t) -> containerTrackNumber(tracks.groups[g].getTrackFormat(t)) }
        if (numbers.any { it == null }) return own
        return own.indices.sortedBy { numbers[it] }.map { own[it] }
    }

    private fun containerTrackNumber(format: Format): Long? =
        format.id?.let { TRAILING_NUMBER.find(it)?.groupValues?.get(1)?.toLongOrNull() }

    private fun findOrdinal(tracks: Tracks, type: Int, ordinal: Int): Pair<Int, Int>? =
        ownTracks(tracks, type).getOrNull(ordinal - 1)

    private fun currentOrdinal(type: Int): Int? {
        val tracks = player?.currentTracks ?: return null
        val i = ownTracks(tracks, type).indexOfFirst { (g, t) -> tracks.groups[g].isTrackSelected(t) }
        return if (i < 0) null else i + 1
    }

    private fun applyPending(tracks: Tracks) {
        val exo = player ?: return
        val params = exo.trackSelectionParameters.buildUpon()
        pendingAudio?.let { ordinal ->
            findOrdinal(tracks, C.TRACK_TYPE_AUDIO, ordinal)?.let { (g, t) ->
                params.setOverrideForType(TrackSelectionOverride(tracks.groups[g].mediaTrackGroup, t))
            }
        }
        val external = pendingExternalId
        val subTarget: Pair<Int, Int>? = when {
            external != null -> tracks.groups.withIndex().firstNotNullOfOrNull { (g, group) ->
                (0 until group.length).firstOrNull { group.getTrackFormat(it).id?.endsWith(external) == true }?.let { g to it }
            }
            (pendingSub ?: 0) > 0 -> findOrdinal(tracks, C.TRACK_TYPE_TEXT, pendingSub!!)
            else -> null
        }
        if (subTarget != null) {
            params.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                .setOverrideForType(TrackSelectionOverride(tracks.groups[subTarget.first].mediaTrackGroup, subTarget.second))
        }
        exo.trackSelectionParameters = params.build()
        pendingAudio = null
        pendingSub = null
        pendingExternalId = null
    }

    private fun hlsSubtitleIndexes(): Map<String, Int> {
        val manifest = player?.currentManifest as? HlsManifest ?: return emptyMap()
        return manifest.multivariantPlaylist.subtitles.mapNotNull { r ->
            val id = r.format.id ?: return@mapNotNull null
            val index = SUBTITLE_STREAM_INDEX.find(r.url.toString())?.groupValues?.get(1)?.toIntOrNull()
            index?.let { id to it }
        }.toMap()
    }

    private fun hlsSubtitleIndex(format: Format, hlsIndexes: Map<String, Int>): Int? {
        val id = format.id ?: return null
        return hlsIndexes[id] ?: hlsIndexes.entries.firstOrNull { id.endsWith(":${it.key}") }?.value
    }

    private fun trackList(tracks: Tracks): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val ordinals = mutableMapOf<Pair<Int, Int>, Int>()
        for (type in listOf(C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_TEXT)) {
            ownTracks(tracks, type).forEachIndexed { i, track -> ordinals[track] = i + 1 }
        }
        val hlsIndexes = hlsSubtitleIndexes()
        tracks.groups.forEachIndexed { g, group ->
            val type = when (group.type) {
                C.TRACK_TYPE_AUDIO -> "audio"
                C.TRACK_TYPE_TEXT -> "sub"
                else -> return@forEachIndexed
            }
            for (t in 0 until group.length) {
                val format = group.getTrackFormat(t)
                val external = isExternal(format)
                val ordinal = if (external) null else ordinals[g to t]
                val extIndex = if (external) format.id!!.substringAfter("zerkext:").toIntOrNull() else null
                out += mapOf(
                    "id" to "$g:$t",
                    "type" to type,
                    "ordinal" to ordinal,
                    "ffIndex" to if (external || group.type != C.TRACK_TYPE_TEXT) null else hlsSubtitleIndex(format, hlsIndexes),
                    "external" to external,
                    "url" to extIndex?.let { externalSubs.getOrNull(it)?.uri?.toString() },
                    "selected" to group.isTrackSelected(t),
                )
            }
        }
        return out
    }

    override fun onTracksChanged(tracks: Tracks) {
        if (tracks.groups.isEmpty()) return
        if (announceLoaded) {
            main.removeCallbacks(loadDiagnostics)
            logLoadState("tracks ready")
        }
        if (reselectingAudio && tracks.groups.none { it.type == C.TRACK_TYPE_AUDIO && it.isSelected }) main.post(reenableAudio)
        if (pendingAudio != null || pendingSub != null || pendingExternalId != null) applyPending(tracks)
        if (announceLoaded) {
            announceLoaded = false
            emitState()
            emit(mapOf("event" to "loaded"))
            return
        }
        emitState()
    }

    override fun onCues(cueGroup: CueGroup) {
        lastCues = cueGroup.cues
        subtitles?.setCues(boxed(lastCues))
        subtitleShadow?.setCues(shadowCues(lastCues))
    }

    private fun boxed(cues: List<Cue>): List<Cue> = if (subtitleBox) cues.map(::padCue) else cues

    private fun padCue(cue: Cue): Cue {
        val text = cue.text ?: return cue
        val padded = SpannableStringBuilder(text)
        var end = padded.length
        while (true) {
            val start = padded.lastIndexOf('\n', end - 1) + 1
            if (start < end) {
                padded.insert(end, "\u00A0")
                padded.insert(start, "\u00A0")
            }
            if (start == 0) break
            end = start - 1
        }
        return cue.buildUpon().setText(padded).build()
    }

    private fun shadowCues(cues: List<Cue>): List<Cue> = cues.mapNotNull { cue ->
        if (cue.bitmap != null) return@mapNotNull null
        val text = cue.text ?: return@mapNotNull cue
        val plain = if (text is Spanned) {
            SpannableString(text).apply {
                for (span in getSpans(0, length, ForegroundColorSpan::class.java)) removeSpan(span)
                for (span in getSpans(0, length, BackgroundColorSpan::class.java)) removeSpan(span)
            }
        } else {
            text
        }
        cue.buildUpon().setText(plain).clearWindowColor().build()
    }

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        if (videoSize.width == 0 || videoSize.height == 0) return
        videoAspect = videoSize.width * videoSize.pixelWidthHeightRatio / videoSize.height
        updateAspect()
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        if (announceLoaded) logLoadState("player state changed")
        emitState()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) = emitState()

    override fun onPlayerError(error: PlaybackException) {
        Log.w(TAG, "playback error", error)
        main.removeCallbacks(loadDiagnostics)
        emit(mapOf("event" to "error", "message" to "${error.errorCodeName}: ${error.cause?.message ?: error.message}"))
    }

    private fun emitState() {
        val exo = player ?: return
        val video = exo.videoFormat
        val transfer = when (video?.colorInfo?.colorTransfer) {
            null -> if (video == null) null else "bt.1886"
            C.COLOR_TRANSFER_ST2084 -> "pq"
            C.COLOR_TRANSFER_HLG -> "hlg"
            else -> "bt.1886"
        }
        emit(
            mapOf(
                "event" to "state",
                "position" to exo.currentPosition,
                "buffered" to exo.bufferedPosition,
                "duration" to exo.duration.takeIf { it != C.TIME_UNSET },
                "paused" to !exo.playWhenReady,
                "buffering" to (exo.playbackState == Player.STATE_BUFFERING),
                "ended" to (exo.playbackState == Player.STATE_ENDED),
                "volume" to (exo.volume * 100).toDouble(),
                "transfer" to transfer,
                "dolbyVision" to (video?.sampleMimeType == MimeTypes.VIDEO_DOLBY_VISION),
                "fps" to video?.frameRate?.takeIf { it > 0 }?.toDouble(),
                "tracks" to trackList(exo.currentTracks),
            ),
        )
    }

    private fun stats(): Map<String, Any?> {
        val exo = player ?: return emptyMap()
        val video = exo.videoFormat
        val audio = exo.audioFormat
        return mapOf(
            "videoMime" to video?.sampleMimeType,
            "videoCodecs" to video?.codecs,
            "width" to video?.width?.takeIf { it > 0 },
            "height" to video?.height?.takeIf { it > 0 },
            "fps" to video?.frameRate?.takeIf { it > 0 }?.toDouble(),
            "videoBitrate" to video?.bitrate?.takeIf { it > 0 },
            "videoDecoder" to videoDecoder,
            "audioMime" to audio?.sampleMimeType,
            "channels" to audio?.channelCount?.takeIf { it > 0 },
            "sampleRate" to audio?.sampleRate?.takeIf { it > 0 },
            "audioBitrate" to audio?.bitrate?.takeIf { it > 0 },
            "audioDecoder" to audioDecoder,
            "audioPassthrough" to audioPassthrough,
            "bufferedMs" to exo.totalBufferedDuration,
            "dropped" to exo.videoDecoderCounters?.droppedBufferCount,
            "speed" to exo.playbackParameters.speed.toDouble(),
        )
    }

    private fun emit(event: Map<String, Any?>) {
        sink?.success(event)
    }

    private class CopiedDolbyVisionRenderer(
        context: Context, selector: MediaCodecSelector, joiningTimeMs: Long, decoderFallback: Boolean,
        handler: Handler, listener: VideoRendererEventListener, private val codecs: () -> String?,
    ) : MediaCodecVideoRenderer(context, selector, joiningTimeMs, decoderFallback, handler, listener,
        DefaultRenderersFactory.MAX_DROPPED_VIDEO_FRAME_COUNT_TO_NOTIFY) {

        override fun onInputFormatChanged(formatHolder: FormatHolder): DecoderReuseEvaluation? {
            val dv = codecs()
            val format = formatHolder.format
            if (dv != null && format?.sampleMimeType == MimeTypes.VIDEO_H265) {
                formatHolder.format = format.buildUpon().setSampleMimeType(MimeTypes.VIDEO_DOLBY_VISION).setCodecs(dv).build()
            }
            return super.onInputFormatChanged(formatHolder)
        }
    }

    companion object {
        private const val TAG = "ZerkPlayer"
        private const val AUDIO_RESELECT_TIMEOUT_MS = 1_000L
        private const val LOAD_DIAGNOSTIC_MS = 8_000L
        private val TRAILING_NUMBER = Regex("""(\d+)$""")
        private val SUBTITLE_STREAM_INDEX = Regex("""CurrentSubtitleStreamIndex=(\d+)""")
    }
}
