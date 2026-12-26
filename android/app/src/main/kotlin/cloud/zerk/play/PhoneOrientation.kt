package cloud.zerk.play

import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object PhoneOrientation {
    fun install(activity: Activity, messenger: BinaryMessenger, tv: Boolean) {
        val handheld = !tv && activity.resources.configuration.touchscreen != Configuration.TOUCHSCREEN_NOTOUCH
        MethodChannel(messenger, "zerk/orientation").setMethodCallHandler { call, result ->
            when (call.method) {
                "handheld" -> result.success(handheld)
                "free" -> {
                    if (handheld) {
                        val wanted = if (call.arguments == true) {
                            ActivityInfo.SCREEN_ORIENTATION_FULL_USER
                        } else {
                            ActivityInfo.SCREEN_ORIENTATION_USER_LANDSCAPE
                        }
                        if (activity.requestedOrientation != wanted) activity.requestedOrientation = wanted
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
