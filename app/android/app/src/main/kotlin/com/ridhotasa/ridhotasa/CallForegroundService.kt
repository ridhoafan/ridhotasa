package com.ridhotasa.ridhotasa

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.ServiceCompat

/**
 * Keeps voice & 8-hour sleep-call sessions alive on Android 14/15 (SDK 35)
 * with typed Foreground Service (`phoneCall|microphone`), `NotificationCompat.CallStyle`,
 * `PARTIAL_WAKE_LOCK`, and low-latency Wi-Fi lock.
 */
class CallForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannels(this)

        when (intent?.action) {
            ACTION_STOP -> {
                releaseLocks()
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SET_WAKELOCK -> {
                val enabled = intent.getBooleanExtra(EXTRA_WAKELOCK_ENABLED, true)
                if (enabled) acquireLocks() else releaseLocks()
                return START_STICKY
            }
            else -> {
                val partnerName = intent?.getStringExtra(EXTRA_PARTNER_NAME) ?: "Ruang Berdua"
                val isMuted = intent?.getBooleanExtra(EXTRA_IS_MUTED, false) ?: false
                val sleepMode = intent?.getBooleanExtra(EXTRA_SLEEP_MODE, false) ?: false

                acquireLocks()
                val notification = buildOngoingNotification(this, partnerName, isMuted, sleepMode)
                startTypedForeground(notification)
                return START_STICKY
            }
        }
    }

    private fun startTypedForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            try {
                ServiceCompat.startForeground(
                    this,
                    ONGOING_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL or
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            } catch (_: SecurityException) {
                // Graceful fallback to microphone-only type if OEM ROM restricts phoneCall type.
                ServiceCompat.startForeground(
                    this,
                    ONGOING_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            ServiceCompat.startForeground(
                this,
                ONGOING_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            )
        } else {
            startForeground(ONGOING_NOTIFICATION_ID, notification)
        }
    }

    private fun acquireLocks() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ridhotasa:CallWakeLock")
                wakeLock?.setReferenceCounted(false)
            }
            if (wakeLock?.isHeld == false) {
                // 12-hour safety ceiling for overnight sleep calls.
                wakeLock?.acquire(12 * 60 * 60 * 1000L)
            }

            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm.createWifiLock(mode, "ridhotasa:CallWifiLock")
                wifiLock?.setReferenceCounted(false)
            }
            if (wifiLock?.isHeld == false) {
                wifiLock?.acquire()
            }
        } catch (_: Exception) {
            // Non-fatal if device denies optional Wi-Fi lock.
        }
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
            if (wifiLock?.isHeld == true) wifiLock?.release()
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        releaseLocks()
        super.onDestroy()
    }

    companion object {
        const val CHANNEL_ONGOING_CALL = "ridhotasa_ongoing_call"
        const val CHANNEL_INCOMING_CALL = "ridhotasa_incoming_call"
        const val CHANNEL_NUDGE = "ridhotasa_nudge"

        const val ONGOING_NOTIFICATION_ID = 4101
        const val INCOMING_NOTIFICATION_ID = 4102
        const val NUDGE_NOTIFICATION_ID = 4103

        const val ACTION_START = "com.ridhotasa.ridhotasa.action.START_CALL_FGS"
        const val ACTION_UPDATE = "com.ridhotasa.ridhotasa.action.UPDATE_CALL_FGS"
        const val ACTION_STOP = "com.ridhotasa.ridhotasa.action.STOP_CALL_FGS"
        const val ACTION_SET_WAKELOCK = "com.ridhotasa.ridhotasa.action.SET_WAKELOCK"

        const val EXTRA_PARTNER_NAME = "partner_name"
        const val EXTRA_IS_MUTED = "is_muted"
        const val EXTRA_SLEEP_MODE = "sleep_mode"
        const val EXTRA_WAKELOCK_ENABLED = "wakelock_enabled"

        fun ensureChannels(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            val ongoing = NotificationChannel(
                CHANNEL_ONGOING_CALL,
                "Panggilan Berlangsung",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Menjaga suara Ruang Berdua tetap aktif saat layar mati"
                setShowBadge(false)
            }
            nm.createNotificationChannel(ongoing)

            val incoming = NotificationChannel(
                CHANNEL_INCOMING_CALL,
                "Panggilan Masuk",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Dering panggilan masuk dari pasanganmu"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 450, 350, 450)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                val ringtone = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                setSound(ringtone, attrs)
            }
            nm.createNotificationChannel(incoming)

            val nudge = NotificationChannel(
                CHANNEL_NUDGE,
                "Kangen & Kabar Hangat",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Notifikasi kangen & foto Locket terbaru"
            }
            nm.createNotificationChannel(nudge)
        }

        fun buildOngoingNotification(
            context: Context,
            partnerName: String,
            isMuted: Boolean,
            sleepMode: Boolean
        ): Notification {
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("action", "open_room")
            }
            val openPi = PendingIntent.getActivity(
                context,
                1001,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val hangupIntent = Intent(context, CallActionReceiver::class.java).apply {
                action = CallActionReceiver.ACTION_HANGUP
            }
            val hangupPi = PendingIntent.getBroadcast(
                context,
                1002,
                hangupIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val muteIntent = Intent(context, CallActionReceiver::class.java).apply {
                action = CallActionReceiver.ACTION_MUTE_TOGGLE
            }
            val mutePi = PendingIntent.getBroadcast(
                context,
                1003,
                muteIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val person = Person.Builder().setName(partnerName).build()
            val statusText = when {
                sleepMode && isMuted -> "Mode Tidur 🌙 · Mic mati"
                sleepMode -> "Mode Tidur 🌙 · Suara bisik aktif"
                isMuted -> "Ruang Berdua · Mic mati"
                else -> "Ruang Berdua · Tersambung"
            }

            return NotificationCompat.Builder(context, CHANNEL_ONGOING_CALL)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(partnerName)
                .setContentText(statusText)
                .setContentIntent(openPi)
                .setOngoing(true)
                .setCategory(NotificationCompat.CATEGORY_CALL)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setUsesChronometer(true)
                .setStyle(NotificationCompat.CallStyle.forOngoingCall(person, hangupPi))
                .addAction(
                    0,
                    if (isMuted) "Nyalakan Mic" else "Mute",
                    mutePi
                )
                .build()
        }

        fun showIncomingCallNotification(
            context: Context,
            callId: String,
            partnerName: String,
            mode: String
        ) {
            ensureChannels(context)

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
                "nobar" -> "$partnerName ngajak nobar nih 🍿"
                else -> "$partnerName ngajak ngobrol nih"
            }

            val notification = NotificationCompat.Builder(context, CHANNEL_INCOMING_CALL)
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

            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(INCOMING_NOTIFICATION_ID, notification)
        }

        fun dismissIncomingCallNotification(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(INCOMING_NOTIFICATION_ID)
        }
    }
}
