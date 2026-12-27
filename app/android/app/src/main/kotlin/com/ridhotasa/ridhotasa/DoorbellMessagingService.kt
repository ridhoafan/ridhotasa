package com.ridhotasa.ridhotasa

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * High-priority data-only FCM "Doorbell" service that wakes Android out of Doze Mode
 * in <200ms without waiting for a cold Flutter isolate boot.
 *
 * Safe even when `google-services.json` is absent during local dev (Android simply
 * never invokes it when Firebase isn't configured).
 */
class DoorbellMessagingService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        if (data.isEmpty()) return

        when (data["type"]) {
            "incoming_call" -> {
                wakeScreenBriefly()
                val callId = data["call_id"] ?: ""
                val callerName = data["caller_name"] ?: "Pasanganmu"
                val mode = data["mode"] ?: "voice"
                CallForegroundService.showIncomingCallNotification(this, callId, callerName, mode)
            }
            "call_cancel" -> {
                CallForegroundService.dismissIncomingCallNotification(this)
            }
            "widget_sync" -> {
                applyWidgetSyncPayload(data)
                WidgetSyncWorker.enqueueOneShot(applicationContext)
            }
            "nudge" -> {
                val senderName = data["sender_name"] ?: "Pasanganmu"
                val text = data["message"] ?: "Kangen nih~ ♡"
                showNudgeNotification(senderName, text)
                WidgetSyncWorker.enqueueOneShot(applicationContext)
            }
        }
    }

    override fun onNewToken(token: String) {
        NativeEventDispatcher.emit(
            mapOf(
                "event" to "fcm_token_refreshed",
                "token" to token
            )
        )
    }

    private fun wakeScreenBriefly() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val lock = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
                "ridhotasa:DoorbellWake"
            )
            lock.acquire(6_000L)
        } catch (_: Exception) {}
    }

    private fun applyWidgetSyncPayload(data: Map<String, String>) {
        val prefs = getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val editor = prefs.edit()
        data["partner_name"]?.let { editor.putString("partner_name", it) }
        data["status_preset"]?.let { editor.putString("status_preset", it) }
        data["status_text"]?.let { editor.putString("status_text", it) }
        data["pinned_note"]?.let { editor.putString("pinned_note", it) }
        data["locket_caption"]?.let { editor.putString("locket_caption", it) }
        data["in_voice_room"]?.let { editor.putBoolean("in_voice_room", it == "true") }
        editor.apply()
        RidhotasaWidgetProvider.updateAllWidgets(applicationContext)
    }

    private fun showNudgeNotification(senderName: String, text: String) {
        CallForegroundService.ensureChannels(this)
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "open_chat")
        }
        val pi = PendingIntent.getActivity(
            this,
            2101,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(this, CallForegroundService.CHANNEL_NUDGE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("$senderName mengirim kangen ♡")
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(CallForegroundService.NUDGE_NOTIFICATION_ID, notification)
    }
}
