package dev.tailpower.tailpower_app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

object PowerActionExecutor {
    const val PREFS_NAME = "tailpower_widget"
    private val pool = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun execute(context: Context, action: String) {
        val appCtx = context.applicationContext
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val token = prefs.getString("token", "")?.trim().orEmpty()
        val deviceName = prefs.getString("deviceName", "Laptop") ?: "Laptop"

        if (token.isEmpty()) {
            toast(appCtx, "Open TailPower and unlock once to enable quick actions")
            return
        }

        val paths = listOf(
            "Tailscale" to prefs.getString("tailscaleUrl", "").orEmpty().trim().trimEnd('/'),
            "Wi-Fi" to prefs.getString("wifiUrl", "").orEmpty().trim().trimEnd('/'),
            "Hotspot" to prefs.getString("hotspotUrl", "").orEmpty().trim().trimEnd('/'),
        ).filter { it.second.isNotEmpty() }

        if (paths.isEmpty()) {
            toast(appCtx, "No laptop paths configured in TailPower")
            return
        }

        pool.execute {
            val payload = """{"action":"$action","delay_seconds":0,"force":false}"""
            for ((label, baseUrl) in paths) {
                try {
                    val conn = URL("$baseUrl/api/power").openConnection() as HttpURLConnection
                    conn.requestMethod = "POST"
                    conn.connectTimeout = 1800
                    conn.readTimeout = 2000
                    conn.doOutput = true
                    conn.setRequestProperty("Content-Type", "application/json")
                    conn.setRequestProperty("Authorization", "Bearer $token")
                    OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                        writer.write(payload)
                        writer.flush()
                    }
                    val code = conn.responseCode
                    conn.disconnect()
                    if (code in 200..299) {
                        val verb = when (action) {
                            "shutdown" -> "Shutting down"
                            "sleep" -> "Sleeping"
                            "restart" -> "Restarting"
                            "lock" -> "Locked"
                            else -> action
                        }
                        toast(appCtx, "$verb $deviceName via $label")
                        return@execute
                    } else if (code == 401) {
                        toast(appCtx, "TailPower session expired — open app to unlock")
                        return@execute
                    }
                } catch (_: Exception) {
                    // Automatically try the next path (Tailscale -> Wi-Fi -> Hotspot).
                }
            }
            toast(appCtx, "Could not reach $deviceName on Tailscale, Wi-Fi, or Hotspot")
        }
    }

    private fun toast(context: Context, message: String) {
        mainHandler.post {
            Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
        }
    }
}
