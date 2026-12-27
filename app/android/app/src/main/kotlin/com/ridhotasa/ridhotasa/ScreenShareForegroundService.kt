package com.ridhotasa.ridhotasa

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Dedicated Android 14/15 `mediaProjection` Foreground Service.
 *
 * Strictly started ONLY AFTER the user grants screen-capture consent via
 * `Helper.requestCapturePermission()` to satisfy Android 14/15 security checks.
 */
class ScreenShareForegroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannel(this)

        if (intent?.action == ACTION_STOP) {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            stopSelf()
            NativeEventDispatcher.emit(mapOf("event" to "screen_share_stopped"))
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Lagi berbagi layar di ridhotasa"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: "Ketuk untuk kembali ke Nobar"

        val openIntent = Intent(this, MainActivity::class.java).apply {
            setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("action", "open_room")
        }
        val openPi = PendingIntent.getActivity(
            this,
            3001,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, ScreenShareForegroundService::class.java).apply {
            setAction(ACTION_STOP)
        }
        val stopPi = PendingIntent.getService(
            this,
            3002,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openPi)
            .setOngoing(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .addAction(0, "Berhenti Share", stopPi)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        return START_NOT_STICKY
    }

    companion object {
        const val CHANNEL_ID = "ridhotasa_screen_share"
        const val NOTIFICATION_ID = 4110
        const val ACTION_START = "com.ridhotasa.ridhotasa.action.START_SCREEN_SHARE"
        const val ACTION_STOP = "com.ridhotasa.ridhotasa.action.STOP_SCREEN_SHARE"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        fun ensureChannel(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Berbagi Layar Nobar",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Aktif saat kamu sedang share layar untuk nobar"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }
}
