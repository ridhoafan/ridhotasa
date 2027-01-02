package com.ridhotasa.ridhotasa

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import java.io.File

/**
 * Centralized v1.2.0 Android Notification engine with 3 `IMPORTANCE_HIGH` v2 channels
 * (custom bundled raw `.wav` sounds + vibration + heads-up banners) so calls, chats,
 * Kangen pokes, and Locket photos always ring loud & clear with or without Firebase.
 */
object NotificationHelper {
    private const val PREFS_NAME = "ridhotasa_notif_prefs"
    private const val KEY_CHAT_PRESET = "chat_sound_preset"
    private const val KEY_RING_PRESET = "ringtone_preset"
    private const val KEY_VIBRATE = "vibration_enabled"

    const val CHANNEL_KEEPALIVE = "ridhotasa_keepalive_v1"

    const val ID_INCOMING_CALL = 4102
    const val ID_KANGEN = 4103
    const val ID_LOCKET = 4104
    const val ID_KEEPALIVE = 4105
    const val ID_BEREAL = 4106
    private const val ID_CHAT_BASE = 4200

    fun savePreferences(
        context: Context,
        chatPreset: String?,
        ringtonePreset: String?,
        vibrationEnabled: Boolean?
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().apply {
            if (chatPreset != null) putString(KEY_CHAT_PRESET, chatPreset)
            if (ringtonePreset != null) putString(KEY_RING_PRESET, ringtonePreset)
            if (vibrationEnabled != null) putBoolean(KEY_VIBRATE, vibrationEnabled)
            apply()
        }
        ensureAllChannels(context)
    }

    fun getChatPreset(context: Context): String =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_CHAT_PRESET, "pop") ?: "pop"

    fun getRingtonePreset(context: Context): String =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_RING_PRESET, "cozy") ?: "cozy"

    fun isVibrationEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_VIBRATE, true)

    private fun rawUri(context: Context, rawResId: Int): Uri =
        Uri.parse("android.resource://${context.packageName}/$rawResId")

    private fun ensureCallChannel(context: Context, preset: String): String {
        val normalized = when (preset) {
            "piano", "system" -> preset
            else -> "cozy"
        }
        val channelId = "ridhotasa_calls_v2_$normalized"
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(channelId) != null) return channelId

        val soundUri = when (normalized) {
            "piano" -> rawUri(context, R.raw.ridhotasa_ring_piano)
            "system" -> RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            else -> rawUri(context, R.raw.ridhotasa_ring_cozy)
        }
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        val channel = NotificationChannel(
            channelId,
            "Panggilan Masuk ridhotasa",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Dering panggilan suara & video dari pasanganmu"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 400, 600)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setSound(soundUri, attrs)
        }
        nm.createNotificationChannel(channel)
        return channelId
    }

    private fun ensureChatChannel(context: Context, preset: String, vibrate: Boolean): String {
        val normalized = when (preset) {
            "chime", "bell", "silent" -> preset
            else -> "pop"
        }
        val vibSuffix = if (vibrate) "v" else "nv"
        val channelId = "ridhotasa_chat_v2_${normalized}_$vibSuffix"
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(channelId) != null) return channelId

        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val soundUri = when (normalized) {
            "silent" -> null
            "chime" -> rawUri(context, R.raw.ridhotasa_msg_chime)
            "bell" -> rawUri(context, R.raw.ridhotasa_msg_bell)
            else -> rawUri(context, R.raw.ridhotasa_msg_pop)
        }

        val channel = NotificationChannel(
            channelId,
            "Pesan Obrolan",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Notifikasi pesan masuk, foto, dan pesan suara"
            enableVibration(vibrate)
            if (vibrate) {
                vibrationPattern = longArrayOf(0, 180, 90, 180)
            }
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setSound(soundUri, attrs)
        }
        nm.createNotificationChannel(channel)
        return channelId
    }

    private fun ensureKangenChannel(context: Context, vibrate: Boolean): String {
        val vibSuffix = if (vibrate) "v" else "nv"
        val channelId = "ridhotasa_kangen_v2_$vibSuffix"
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(channelId) != null) return channelId

        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(
            channelId,
            "Kangen & Foto Locket",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Kabar kangen & foto Locket terbaru dari pasanganmu"
            enableVibration(vibrate)
            if (vibrate) {
                vibrationPattern = longArrayOf(0, 140, 100, 260)
            }
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setSound(rawUri(context, R.raw.ridhotasa_kangen), attrs)
        }
        nm.createNotificationChannel(channel)
        return channelId
    }

    fun ensureKeepAliveChannel(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_KEEPALIVE) != null) return
        val channel = NotificationChannel(
            CHANNEL_KEEPALIVE,
            "Koneksi Latar Belakang",
            NotificationManager.IMPORTANCE_MIN
        ).apply {
            description = "Menjaga notifikasi pesan & panggilan tetap masuk seketika"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }
        nm.createNotificationChannel(channel)
    }

    fun ensureAllChannels(context: Context) {
        ensureCallChannel(context, getRingtonePreset(context))
        ensureChatChannel(context, getChatPreset(context), isVibrationEnabled(context))
        ensureKangenChannel(context, isVibrationEnabled(context))
        ensureKeepAliveChannel(context)
    }

    fun showIncomingCall(
        context: Context,
        callId: String,
        partnerName: String,
        mode: String,
        ringtonePresetOverride: String? = null
    ) {
        val preset = ringtonePresetOverride ?: getRingtonePreset(context)
        val channelId = ensureCallChannel(context, preset)

        val fullScreenIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "incoming_call")
            putExtra("call_id", callId)
            putExtra("partner_name", partnerName)
            putExtra("mode", mode)
        }
        val fullScreenPi = PendingIntent.getActivity(
            context,
            2001,
            fullScreenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val acceptIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "accept_call")
            putExtra("call_id", callId)
            putExtra("partner_name", partnerName)
            putExtra("mode", mode)
        }
        val acceptPi = PendingIntent.getActivity(
            context,
            2002,
            acceptIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val declineIntent = Intent(context, CallActionReceiver::class.java).apply {
            action = CallActionReceiver.ACTION_DECLINE
            putExtra("call_id", callId)
        }
        val declinePi = PendingIntent.getBroadcast(
            context,
            2003,
            declineIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val person = Person.Builder().setName(partnerName).build()
        val subtitle = when (mode) {
            "video" -> "$partnerName ngajak video call nih"
            "nobar" -> "$partnerName ngajak nobar nih"
            else -> "$partnerName ngajak ngobrol nih"
        }

        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(partnerName)
            .setContentText(subtitle)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setFullScreenIntent(fullScreenPi, true)
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(person, declinePi, acceptPi))
            .build()

        // Loop ringtone continuously until answered, declined, or canceled!
        notification.flags = notification.flags or Notification.FLAG_INSISTENT

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(ID_INCOMING_CALL, notification)
    }

    fun dismissIncomingCall(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(ID_INCOMING_CALL)
    }

    fun showChatMessage(
        context: Context,
        channelIdKey: String,
        channelName: String,
        senderName: String,
        body: String,
        soundPresetOverride: String? = null,
        vibrateOverride: Boolean? = null
    ) {
        val preset = soundPresetOverride ?: getChatPreset(context)
        val vibrate = vibrateOverride ?: isVibrationEnabled(context)
        val notifChannelId = ensureChatChannel(context, preset, vibrate)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "open_chat")
            putExtra("channel_id", channelIdKey)
        }
        val reqCode = 2200 + (channelIdKey.hashCode() and 0xFF)
        val openPi = PendingIntent.getActivity(
            context,
            reqCode,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val sender = Person.Builder().setName(senderName).build()
        val messagingStyle = NotificationCompat.MessagingStyle(sender)
            .setConversationTitle(if (channelName.isNotBlank()) "#$channelName" else null)
            .addMessage(body, System.currentTimeMillis(), sender)

        val notification = NotificationCompat.Builder(context, notifChannelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(senderName)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .setStyle(messagingStyle)
            .build()

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(ID_CHAT_BASE + (channelIdKey.hashCode() and 0x7F), notification)
    }

    fun clearChatNotifications(context: Context, channelIdKey: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(ID_CHAT_BASE + (channelIdKey.hashCode() and 0x7F))
    }

    fun showKangen(
        context: Context,
        senderName: String,
        message: String,
        vibrateOverride: Boolean? = null
    ) {
        val vibrate = vibrateOverride ?: isVibrationEnabled(context)
        val channelId = ensureKangenChannel(context, vibrate)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "open_chat")
        }
        val pi = PendingIntent.getActivity(
            context,
            2101,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("$senderName mengirim kangen")
            .setContentText(message.ifBlank { "Kangen nih~" })
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_SOCIAL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(ID_KANGEN, notification)
    }

    fun showLocketPhoto(
        context: Context,
        senderName: String,
        caption: String,
        thumbPath: String?,
        vibrateOverride: Boolean? = null
    ) {
        val vibrate = vibrateOverride ?: isVibrationEnabled(context)
        val channelId = ensureKangenChannel(context, vibrate)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "open_locket")
        }
        val pi = PendingIntent.getActivity(
            context,
            2102,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Foto Locket baru dari $senderName")
            .setContentText(caption.ifBlank { "Ketuk untuk melihat foto terbarunya" })
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_SOCIAL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(pi)

        if (!thumbPath.isNullOrBlank()) {
            try {
                val file = File(thumbPath)
                if (file.exists()) {
                    val bmp = BitmapFactory.decodeFile(file.absolutePath)
                    if (bmp != null) {
                        builder.setLargeIcon(bmp)
                        builder.setStyle(
                            NotificationCompat.BigPictureStyle()
                                .bigPicture(bmp)
                                .setSummaryText(caption.ifBlank { "Foto Locket dari $senderName" })
                        )
                    }
                }
            } catch (_: Throwable) {}
        }

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(ID_LOCKET, builder.build())
    }

    fun showBeRealPrompt(
        context: Context,
        senderName: String,
        message: String,
        vibrateOverride: Boolean? = null
    ) {
        val vibrate = vibrateOverride ?: isVibrationEnabled(context)
        val channelId = ensureKangenChannel(context, vibrate)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("ridhotasa://open/bereal")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("action", "open_bereal")
        }
        val pi = PendingIntent.getActivity(
            context,
            2103,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("$senderName ngajak BeReal!")
            .setContentText(message.ifBlank { "Waktunya foto 2 kamera bareng sekarang" })
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_SOCIAL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(ID_BEREAL, notification)
    }
}
