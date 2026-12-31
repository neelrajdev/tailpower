package dev.tailpower.tailpower_app

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "tailpower/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncConfig" -> {
                        val prefs = getSharedPreferences(PowerActionExecutor.PREFS_NAME, MODE_PRIVATE)
                        prefs.edit()
                            .putString("deviceName", call.argument<String>("deviceName") ?: "My Laptop")
                            .putString("tailscaleUrl", call.argument<String>("tailscaleUrl") ?: "")
                            .putString("wifiUrl", call.argument<String>("wifiUrl") ?: "")
                            .putString("hotspotUrl", call.argument<String>("hotspotUrl") ?: "")
                            .putString("token", call.argument<String>("token") ?: "")
                            .apply()
                        TailPowerWidgetProvider.updateAll(this)
                        result.success(null)
                    }
                    "clearConfig" -> {
                        val prefs = getSharedPreferences(PowerActionExecutor.PREFS_NAME, MODE_PRIVATE)
                        prefs.edit().remove("token").apply()
                        TailPowerWidgetProvider.updateAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
