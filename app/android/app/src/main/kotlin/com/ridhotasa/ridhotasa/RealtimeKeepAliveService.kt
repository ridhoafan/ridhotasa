package com.ridhotasa.ridhotasa

import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Lightweight Android 14/15 `remoteMessaging` Foreground Service keeping the
 * real-time WebSocket alive in the background so messages, calls, Kangen pokes,
 * and Locket photos trigger audible heads-up notifications even when FCM is off.
 */
class RealtimeKeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        NotificationHelper.ensureKeepAliveChannel(this)

        if (intent?.action == ACTION_STOP) {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val openIntent = Intent(this, MainActivity::class.java).apply {
            setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val openPi = PendingIntent.getActivity(
            this,
            3101,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, NotificationHelper.CHANNEL_KEEPALIVE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("ridhotasa tersambung")
            .setContentText("Siap menerima pesan & panggilan masuk")
            .setContentIntent(openPi)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            ServiceCompat.startForeground(
                this,
                NotificationHelper.ID_KEEPALIVE,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING
            )
        } else {
            startForeground(NotificationHelper.ID_KEEPALIVE, notification)
        }

        return START_STICKY
    }

    companion object {
        const val ACTION_START = "com.ridhotasa.ridhotasa.action.START_KEEPALIVE"
        const val ACTION_STOP = "com.ridhotasa.ridhotasa.action.STOP_KEEPALIVE"
    }
}
