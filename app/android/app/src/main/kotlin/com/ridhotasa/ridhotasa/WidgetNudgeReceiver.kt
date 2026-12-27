package com.ridhotasa.ridhotasa

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.net.HttpURLConnection
import java.net.URL

/**
 * Handles 1-tap "Kangen ♡" directly from the Android Home Screen Widget
 * by firing `POST /api/ldr/nudge` in the background without opening the app.
 */
class WidgetNudgeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_SEND_KANGEN) return

        val pendingResult = goAsync()
        val appContext = context.applicationContext
        val creds = appContext.getSharedPreferences(WidgetSyncWorker.CREDS_PREFS, Context.MODE_PRIVATE)
        val baseUrl = creds.getString(WidgetSyncWorker.KEY_BASE_URL, "")?.trimEnd('/') ?: ""
        val token = creds.getString(WidgetSyncWorker.KEY_ACCESS_TOKEN, "") ?: ""

        if (baseUrl.isBlank() || token.isBlank()) {
            showToast(appContext, "Buka ridhotasa dulu ya ♡")
            pendingResult.finish()
            return
        }

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val conn = (URL("$baseUrl/api/ldr/nudge").openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    doOutput = true
                    connectTimeout = 8_000
                    readTimeout = 8_000
                    setRequestProperty("Authorization", "Bearer $token")
                    setRequestProperty("Content-Type", "application/json")
                }
                val payload = """{"message":"Kangen nih~ ♡"}"""
                conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                val code = conn.responseCode
                conn.disconnect()
                when (code) {
                    in 200..299 -> showToast(appContext, "Kangen terkirim ♡")
                    429 -> showToast(appContext, "Pelukannya baru aja sampai ♡")
                    else -> showToast(appContext, "Belum terkirim, cek sinyal dulu ya")
                }
            } catch (_: Exception) {
                showToast(appContext, "Sinyal lagi goyang, coba lagi bentar ya")
            } finally {
                pendingResult.finish()
            }
        }
    }

    private fun showToast(context: Context, message: String) {
        Handler(Looper.getMainLooper()).post {
            Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
        }
    }

    companion object {
        const val ACTION_SEND_KANGEN = "com.ridhotasa.ridhotasa.action.WIDGET_SEND_KANGEN"
    }
}
