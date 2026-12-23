package com.ambi.gold_paper_trading

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder

/**
 * Native foreground service ("always watching" mode, spec 35).
 * Provides an ongoing device-check notification. Android/OEM scheduling
 * may still delay or stop the WorkManager worker; this is not reliable
 * always-on protection. The service itself
 * performs NO price checks - checking logic stays in the Dart worker.
 */
class OroWatchService : Service() {
    companion object {
        const val EXTRA_TEXT = "text"
        private const val CHANNEL_ID = "oro_watch"
        private const val NOTIF_ID = 42
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Sona watch", NotificationManager.IMPORTANCE_MIN
            )
            channel.description = "Shows while Sona is watching your open positions"
            channel.setShowBadge(false)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: "Watching open positions"
        startForeground(NOTIF_ID, buildNotification(text))
        return START_STICKY
    }

    private fun buildNotification(text: String): Notification {
        val openApp = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        return builder
            .setContentTitle("Sona device checks")
            .setContentText(text)
            // Monochrome status-bar icon; applicationInfo.icon is the
            // coloured launcher icon and renders as a white blob.
            .setSmallIcon(R.drawable.ic_stat_sona)
            .setContentIntent(openApp)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }
}
