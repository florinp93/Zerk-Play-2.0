package cloud.zerk.play

import android.content.Context
import android.media.AudioManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object UiSounds {
    fun install(context: Context, messenger: BinaryMessenger, videoPlaying: () -> Boolean) {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        MethodChannel(messenger, "zerk/sounds").setMethodCallHandler { call, result ->
            if (call.method != "play") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val effect = when (call.arguments as? String) {
                "up" -> AudioManager.FX_FOCUS_NAVIGATION_UP
                "down" -> AudioManager.FX_FOCUS_NAVIGATION_DOWN
                "left" -> AudioManager.FX_FOCUS_NAVIGATION_LEFT
                "right" -> AudioManager.FX_FOCUS_NAVIGATION_RIGHT
                "click" -> AudioManager.FX_KEY_CLICK
                "invalid" -> AudioManager.FX_KEYPRESS_INVALID
                else -> null
            }
            if (effect != null && !videoPlaying()) audio.playSoundEffect(effect)
            result.success(null)
        }
    }
}
