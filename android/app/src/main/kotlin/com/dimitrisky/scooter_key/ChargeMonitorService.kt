package com.dimitrisky.scooter_key

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build

private const val WATCH_NOTIFICATION_ID = 4032
private const val ALERT_NOTIFICATION_ID = 4033

private fun Context.chargeNotification(alert: Boolean): Notification.Builder {
    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val channel = if (alert) {
            NotificationChannel(
                "charge_target",
                "90% charge alert",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        } else {
            NotificationChannel(
                "charge_monitor",
                "Scooter status",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Keeps your locked or charging scooter connected in the background"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        Notification.Builder(this, channel.id)
    } else {
        @Suppress("DEPRECATION")
        Notification.Builder(this).apply {
            if (alert) setDefaults(Notification.DEFAULT_ALL).setPriority(Notification.PRIORITY_HIGH)
        }
    }
    return builder
        .setSmallIcon(R.drawable.ic_key)
        .setContentIntent(shortcut())
        .setVisibility(Notification.VISIBILITY_PUBLIC)
}

internal fun Context.showChargeAlert(level: Int) {
    val notification = chargeNotification(true)
        .setContentTitle("Scooter battery at $level%")
        .setContentText("90% target reached. Unplug the charger to stop charging.")
        .setAutoCancel(true)
        .build()
    getSystemService(NotificationManager::class.java).notify(ALERT_NOTIFICATION_ID, notification)
}

internal fun Context.buildWatchNotification(title: String, text: String): Notification {
    val disconnectIntent = Intent(this, ChargeMonitorService::class.java).apply {
        action = ChargeMonitorService.ACTION_DISCONNECT
    }
    val disconnectPending = PendingIntent.getService(
        this,
        4032,
        disconnectIntent,
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
    return chargeNotification(false)
        .setContentTitle(title)
        .setContentText(text)
        .setStyle(Notification.BigTextStyle().bigText(text))
        .setOngoing(true)
        .setOnlyAlertOnce(true)
        .addAction(
            Notification.Action.Builder(null, "Disconnect", disconnectPending).build()
        )
        .build()
}

internal fun Context.updateWatchNotification(title: String, text: String) {
    if (!ChargeMonitorService.isRunning || ChargeMonitorService.stopRequested) return
    getSystemService(NotificationManager::class.java)
        .notify(WATCH_NOTIFICATION_ID, buildWatchNotification(title, text))
}

internal fun Context.cancelWatchNotification() {
    getSystemService(NotificationManager::class.java).cancel(WATCH_NOTIFICATION_ID)
}

/**
 * Unified foreground service (`connectedDevice`) that keeps ScooterKey's BLE
 * session and auto-reconnect loop alive while the scooter is locked (within
 * the user's time limit) or charging below 90%. Uses a standard
 * `VISIBILITY_PUBLIC` notification with only a read-only status summary and a
 * `Disconnect` action — never an `Unlock` button on the lock screen.
 */
class ChargeMonitorService : Service() {
    companion object {
        const val ACTION_DISCONNECT = "com.dimitrisky.scooter_key.ACTION_DISCONNECT"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val DEFAULT_TITLE = "Scooter status"
        const val DEFAULT_TEXT = "Keeping Bluetooth ready nearby."
        var onDisconnectRequested: (() -> Unit)? = null
        @Volatile var isStarting = false
        @Volatile var isRunning = false
        @Volatile var stopRequested = false
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            isStarting = false
            isRunning = false
            stopRequested = false
            onDisconnectRequested?.invoke()
            cancelWatchNotification()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: DEFAULT_TITLE
        val text = intent?.getStringExtra(EXTRA_TEXT)?.takeIf { it.isNotBlank() } ?: DEFAULT_TEXT
        val notification = buildWatchNotification(title, text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                WATCH_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(WATCH_NOTIFICATION_ID, notification)
        }
        isStarting = false
        isRunning = true
        if (stopRequested) {
            isRunning = false
            stopRequested = false
            cancelWatchNotification()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        isStarting = false
        isRunning = false
        stopRequested = false
        onDisconnectRequested?.invoke()
        cancelWatchNotification()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf(startId)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        isStarting = false
        isRunning = false
        stopRequested = false
        cancelWatchNotification()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isStarting = false
        isRunning = false
        stopRequested = false
        cancelWatchNotification()
        super.onDestroy()
    }
}
