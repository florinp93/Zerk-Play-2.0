package cloud.zerk.play

import android.app.Activity
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object KeepAwake {
    fun install(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "zerk/keep_awake").setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    if (call.arguments == true) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
