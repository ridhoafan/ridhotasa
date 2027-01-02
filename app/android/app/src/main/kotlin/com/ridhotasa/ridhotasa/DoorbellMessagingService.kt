package com.ridhotasa.ridhotasa

import android.content.Context
import android.os.PowerManager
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
                NotificationHelper.showIncomingCall(this, callId, callerName, mode)
            }
            "call_cancel" -> {
                NotificationHelper.dismissIncomingCall(this)
            }
            "chat_message" -> {
                val channelId = data["channel_id"] ?: "obrolan"
                val channelName = data["channel_name"] ?: channelId
                val senderName = data["sender_name"] ?: "Pasanganmu"
                val body = data["body"] ?: "Mengirim pesan baru"
                NotificationHelper.showChatMessage(this, channelId, channelName, senderName, body)
            }
            "locket_photo" -> {
                applyWidgetSyncPayload(data)
                WidgetSyncWorker.enqueueOneShot(applicationContext)
                val senderName = data["sender_name"] ?: "Pasanganmu"
                val caption = data["locket_caption"] ?: data["caption"] ?: ""
                NotificationHelper.showLocketPhoto(this, senderName, caption, null)
            }
            "widget_sync" -> {
                applyWidgetSyncPayload(data)
                WidgetSyncWorker.enqueueOneShot(applicationContext)
            }
            "nudge" -> {
                val senderName = data["sender_name"] ?: "Pasanganmu"
                val text = data["message"] ?: "Kangen nih~"
                NotificationHelper.showKangen(this, senderName, text)
                WidgetSyncWorker.enqueueOneShot(applicationContext)
            }
            "bereal_prompt" -> {
                wakeScreenBriefly()
                val senderName = data["sender_name"] ?: "Pasanganmu"
                val text = data["message"] ?: "Waktunya BeReal berdua! Foto sekarang yuk"
                NotificationHelper.showBeRealPrompt(this, senderName, text)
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
}
