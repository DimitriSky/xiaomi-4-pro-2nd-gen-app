package com.dimitrisky.scooter_key

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build

private fun Context.chargeNotification(alert: Boolean): Notification.Builder {
    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val channel = if (alert) {
            NotificationChannel("charge_target", "90% charge alert", NotificationManager.IMPORTANCE_HIGH)
        } else {
            NotificationChannel("charge_monitor", "Charging monitor", NotificationManager.IMPORTANCE_LOW)
                .apply { setShowBadge(false) }
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        Notification.Builder(this, channel.id)
    } else {
        @Suppress("DEPRECATION")
        Notification.Builder(this).apply {
            if (alert) setDefaults(Notification.DEFAULT_ALL).setPriority(Notification.PRIORITY_HIGH)
        }
    }
    return builder.setSmallIcon(R.drawable.ic_key).setContentIntent(shortcut())
}

internal fun Context.showChargeAlert(level: Int) {
    val notification = chargeNotification(true)
        .setContentTitle("Scooter battery at $level%")
        .setContentText("90% target reached. Unplug the charger to stop charging.")
        .setAutoCancel(true)
        .build()
    getSystemService(NotificationManager::class.java).notify(4033, notification)
}

// Keeps the existing Flutter BLE connection alive only during a monitored charge.
class ChargeMonitorService : Service() {
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = chargeNotification(false)
            .setContentTitle("Monitoring scooter charge")
            .setContentText("Keep the scooter within Bluetooth range for the 90% alert.")
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(4032, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(4032, notification)
        }
        return START_NOT_STICKY
    }
}
