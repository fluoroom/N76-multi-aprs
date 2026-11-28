package com.fluoroom.n76multiaprs

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Keeps the Flutter engine, Bluetooth link and GPS stream alive with the screen
 * off. The Dart engine owns all beacon timing; this service only holds the
 * process and shows progress.
 */
class BeaconForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "n76_beacon"
        const val NOTIFICATION_ID = 42076
        const val ACTION_START = "com.fluoroom.n76multiaprs.START"
        const val ACTION_UPDATE = "com.fluoroom.n76multiaprs.UPDATE"
        const val ACTION_STOP = "com.fluoroom.n76multiaprs.STOP"

        @Volatile
        var running = false

        fun intent(
            context: Context,
            action: String,
            text: String,
            useLocationType: Boolean = false,
        ): Intent = Intent(context, BeaconForegroundService::class.java).apply {
            this.action = action
            putExtra("text", text)
            putExtra("useLocationType", useLocationType)
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var currentText = "Multi-beacon running"
    private var useLocationType = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            // A sticky restart has no Flutter engine/timers behind it; do not
            // leave a lying notification and wake lock behind.
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }
        when (intent.action) {
            ACTION_STOP -> {
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                currentText = intent.getStringExtra("text") ?: currentText
                if (intent.hasExtra("useLocationType")) {
                    useLocationType =
                        intent.getBooleanExtra("useLocationType", useLocationType)
                }
                if (wakeLock?.isHeld != true) {
                    if (!startForegroundCompat()) return START_NOT_STICKY
                    acquireWakeLock()
                }
                updateNotification()
                return START_NOT_STICKY
            }
            else -> {
                currentText = intent.getStringExtra("text") ?: currentText
                if (intent.hasExtra("useLocationType")) {
                    useLocationType =
                        intent.getBooleanExtra("useLocationType", false)
                }
                if (!startForegroundCompat()) return START_NOT_STICKY
                acquireWakeLock()
                return START_NOT_STICKY
            }
        }
    }

    override fun onDestroy() {
        running = false
        releaseWakeLock()
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Do not leave a wake lock and an empty notification behind if the
        // user swipes the task away; the Dart engine may be gone at that point.
        stopForegroundCompat()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    private fun startForegroundCompat(): Boolean {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var flags = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            if (useLocationType) {
                flags = flags or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            }
            flags
        } else {
            0
        }
        return try {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                buildNotification(currentText),
                type,
            )
            running = true
            true
        } catch (error: RuntimeException) {
            Log.e("N76BeaconService", "startForeground failed", error)
            running = false
            stopSelf()
            false
        }
    }

    private fun stopForegroundCompat() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        releaseWakeLock()
    }

    private fun updateNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, buildNotification(currentText))
    }

    private fun buildNotification(text: String): Notification {
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_aprs)
            .setContentTitle("N76 Multi APRS")
            .setContentText(text)
            .setContentIntent(pending)
            .setOngoing(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Multi-beacon service",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps the radio link and beacon schedule running"
            setShowBadge(false)
        }
        getSystemService(NotificationManager::class.java)
            .createNotificationChannel(channel)
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val power = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "n76:multi-beacon",
        ).apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: RuntimeException) {
        }
        wakeLock = null
    }
}
