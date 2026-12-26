package cloud.zerk.play

import android.app.UiModeManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.ViewGroup
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs

class MainActivity : FlutterActivity() {
    private lateinit var videoLayer: FrameLayout
    private var player: ZerkPlayer? = null
    private var trailers: TrailerTextures? = null

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    override fun getRenderMode(): RenderMode = RenderMode.surface

    override fun getFlutterShellArgs(): FlutterShellArgs = super.getFlutterShellArgs().apply {
        if (DeviceCaps.lowEnd(this@MainActivity)) add("--enable-impeller=false")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val content = findViewById<FrameLayout>(android.R.id.content)
        videoLayer = FrameLayout(this).apply { visibility = android.view.View.GONE }
        content.addView(
            videoLayer, 0,
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
        )
        for (i in 0 until content.childCount) {
            if (Build.VERSION.SDK_INT >= 26) content.getChildAt(i).defaultFocusHighlightEnabled = false
        }
        player?.attach(videoLayer)
        val flutterView = (0 until content.childCount).map(content::getChildAt).filterIsInstance<FlutterView>().firstOrNull()
        val engine = flutterEngine
        val tv = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature(TvHome.FIRE_TV) ||
            (getSystemService(UI_MODE_SERVICE) as UiModeManager).currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
        if (flutterView != null && engine != null) ImeProxy.install(flutterView, engine.dartExecutor.binaryMessenger, tv)
        if (engine != null) Updater.install(this, engine.dartExecutor.binaryMessenger)
        if (engine != null) TvHome.install(this, engine.dartExecutor.binaryMessenger)
        if (engine != null) PhoneOrientation.install(this, engine.dartExecutor.binaryMessenger, tv)
        if (engine != null) KeepAwake.install(this, engine.dartExecutor.binaryMessenger)
        if (engine != null) TlsTrust.install(engine.dartExecutor.binaryMessenger)
        if (engine != null) UiSounds.install(this, engine.dartExecutor.binaryMessenger) { player?.playing == true }
        val fromHistory = intent?.flags?.and(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromHistory) TvHome.onIntent(intent, running = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        TvHome.onIntent(intent, running = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        player = ZerkPlayer(this, flutterEngine.dartExecutor.binaryMessenger).also {
            if (::videoLayer.isInitialized) it.attach(videoLayer)
        }
        trailers = TrailerTextures(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        player?.release()
        player = null
        trailers?.release()
        trailers = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onStop() {
        player?.pause()
        super.onStop()
    }
}
