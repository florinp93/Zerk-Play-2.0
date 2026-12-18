package cloud.zerk.play

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import androidx.media3.extractor.text.SubtitleParser
import cloud.zerk.play.mkv.MatroskaExtractor
import io.github.peerless2012.ass.media.AssHandler

@OptIn(UnstableApi::class)
class ZerkExtractors(private val ass: AssHandler? = null) : ExtractorsFactory {
    private val defaults = DefaultExtractorsFactory()
    private var subtitleParserFactory: SubtitleParser.Factory = DefaultSubtitleParserFactory()
    private var textTrackTranscodingEnabled = true

    @Synchronized
    override fun experimentalSetTextTrackTranscodingEnabled(textTrackTranscodingEnabled: Boolean): ExtractorsFactory {
        this.textTrackTranscodingEnabled = textTrackTranscodingEnabled
        defaults.experimentalSetTextTrackTranscodingEnabled(textTrackTranscodingEnabled)
        return this
    }

    @Synchronized
    override fun setSubtitleParserFactory(subtitleParserFactory: SubtitleParser.Factory): ExtractorsFactory {
        this.subtitleParserFactory = subtitleParserFactory
        defaults.setSubtitleParserFactory(subtitleParserFactory)
        return this
    }

    @Synchronized
    override fun experimentalSetCodecsToParseWithinGopSampleDependencies(codecsToParseWithinGopSampleDependencies: Int): ExtractorsFactory {
        defaults.experimentalSetCodecsToParseWithinGopSampleDependencies(codecsToParseWithinGopSampleDependencies)
        return this
    }

    override fun createExtractors(): Array<Extractor> = swap(defaults.createExtractors())

    override fun createExtractors(uri: Uri, responseHeaders: Map<String, List<String>>): Array<Extractor> =
        swap(defaults.createExtractors(uri, responseHeaders))

    @Synchronized
    private fun swap(extractors: Array<Extractor>): Array<Extractor> {
        val flags = if (textTrackTranscodingEnabled) 0 else MatroskaExtractor.FLAG_EMIT_RAW_SUBTITLE_DATA
        return Array(extractors.size) { i ->
            if (extractors[i] is androidx.media3.extractor.mkv.MatroskaExtractor) {
                if (ass != null) ZerkAssMatroskaExtractor(subtitleParserFactory, flags, ass) else MatroskaExtractor(subtitleParserFactory, flags)
            }
            else extractors[i]
        }
    }
}
