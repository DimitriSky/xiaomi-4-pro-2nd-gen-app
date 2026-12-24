package com.dimitrisky.scooter_key

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.view.View
import android.widget.RemoteViews

private const val WATCH_NOTIFICATION_ID = 4032
private const val ALERT_NOTIFICATION_ID = 4033

internal data class WatchNotificationPayload(
    val title: String = ChargeMonitorService.DEFAULT_TITLE,
    val text: String = ChargeMonitorService.DEFAULT_TEXT,
    val status: String = "connected",
    val locked: Boolean? = null,
    val charging: Boolean = false,
    val battery: Int? = null,
    val range: String? = null,
    val timeLeft: String? = null,
    val detail: String? = null,
    val frontWheelLogo: Boolean = false,
) {
    fun writeToIntent(intent: Intent) {
        intent.putExtra(ChargeMonitorService.EXTRA_TITLE, title)
        intent.putExtra(ChargeMonitorService.EXTRA_TEXT, text)
        intent.putExtra(ChargeMonitorService.EXTRA_STATUS, status)
        if (locked != null) {
            intent.putExtra(ChargeMonitorService.EXTRA_HAS_LOCK, true)
            intent.putExtra(ChargeMonitorService.EXTRA_LOCKED, locked)
        }
        intent.putExtra(ChargeMonitorService.EXTRA_CHARGING, charging)
        if (battery != null) {
            intent.putExtra(ChargeMonitorService.EXTRA_BATTERY, battery)
        }
        if (range != null) intent.putExtra(ChargeMonitorService.EXTRA_RANGE, range)
        if (timeLeft != null) intent.putExtra(ChargeMonitorService.EXTRA_TIME_LEFT, timeLeft)
        if (detail != null) intent.putExtra(ChargeMonitorService.EXTRA_DETAIL, detail)
        intent.putExtra(ChargeMonitorService.EXTRA_FRONT_WHEEL_LOGO, frontWheelLogo)
    }

    companion object {
        fun fromMap(args: Map<String, Any?>?): WatchNotificationPayload {
            if (args == null) return WatchNotificationPayload()
            return WatchNotificationPayload(
                title = (args["title"] as? String)?.takeIf { it.isNotBlank() }
                    ?: ChargeMonitorService.DEFAULT_TITLE,
                text = (args["text"] as? String)?.takeIf { it.isNotBlank() }
                    ?: ChargeMonitorService.DEFAULT_TEXT,
                status = (args["status"] as? String)?.takeIf { it.isNotBlank() }
                    ?: "connected",
                locked = args["locked"] as? Boolean,
                charging = args["charging"] as? Boolean ?: false,
                battery = (args["battery"] as? Number)?.toInt()?.coerceIn(0, 100),
                range = (args["range"] as? String)?.takeIf { it.isNotBlank() },
                timeLeft = (args["timeLeft"] as? String)?.takeIf { it.isNotBlank() },
                detail = (args["detail"] as? String)?.takeIf { it.isNotBlank() },
                frontWheelLogo = args["frontWheelLogo"] as? Boolean ?: false,
            )
        }

        fun fromIntent(intent: Intent?): WatchNotificationPayload {
            if (intent == null) return WatchNotificationPayload()
            val hasLock = intent.getBooleanExtra(ChargeMonitorService.EXTRA_HAS_LOCK, false)
            val batteryRaw = intent.getIntExtra(ChargeMonitorService.EXTRA_BATTERY, -1)
            return WatchNotificationPayload(
                title = intent.getStringExtra(ChargeMonitorService.EXTRA_TITLE)
                    ?.takeIf { it.isNotBlank() } ?: ChargeMonitorService.DEFAULT_TITLE,
                text = intent.getStringExtra(ChargeMonitorService.EXTRA_TEXT)
                    ?.takeIf { it.isNotBlank() } ?: ChargeMonitorService.DEFAULT_TEXT,
                status = intent.getStringExtra(ChargeMonitorService.EXTRA_STATUS)
                    ?.takeIf { it.isNotBlank() } ?: "connected",
                locked = if (hasLock) {
                    intent.getBooleanExtra(ChargeMonitorService.EXTRA_LOCKED, false)
                } else {
                    null
                },
                charging = intent.getBooleanExtra(ChargeMonitorService.EXTRA_CHARGING, false),
                battery = if (batteryRaw in 0..100) batteryRaw else null,
                range = intent.getStringExtra(ChargeMonitorService.EXTRA_RANGE)
                    ?.takeIf { it.isNotBlank() },
                timeLeft = intent.getStringExtra(ChargeMonitorService.EXTRA_TIME_LEFT)
                    ?.takeIf { it.isNotBlank() },
                detail = intent.getStringExtra(ChargeMonitorService.EXTRA_DETAIL)
                    ?.takeIf { it.isNotBlank() },
                frontWheelLogo = intent.getBooleanExtra(
                    ChargeMonitorService.EXTRA_FRONT_WHEEL_LOGO,
                    false,
                ),
            )
        }
    }
}

private fun Context.chargeNotification(
    alert: Boolean,
    smallIcon: Int = if (alert) R.drawable.ic_stat_charging else R.drawable.ic_stat_scooter,
): Notification.Builder {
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
                description = "Shows live scooter status and keeps Bluetooth ready in the background"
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
        .setSmallIcon(smallIcon)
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

private fun Context.buildWatchRemoteViews(payload: WatchNotificationPayload): RemoteViews {
    val views = RemoteViews(packageName, R.layout.watch_notification)

    val (dotRes, statusText) = when (payload.status) {
        "connected" -> R.drawable.watch_dot_connected to
            if (payload.charging) "Connected · Charging" else "Connected"
        "reconnecting" -> R.drawable.watch_dot_searching to "Connecting…"
        "searching" -> R.drawable.watch_dot_searching to "Searching…"
        else -> R.drawable.watch_dot_offline to "Out of range"
    }
    views.setImageViewResource(R.id.watch_status_dot, dotRes)
    views.setTextViewText(R.id.watch_status_label, statusText)

    when (payload.locked) {
        true -> {
            views.setViewVisibility(R.id.watch_lock_chip, View.VISIBLE)
            views.setImageViewResource(R.id.watch_lock_icon, R.drawable.ic_watch_lock)
            views.setTextViewText(R.id.watch_lock_label, "Locked")
            views.setTextColor(R.id.watch_lock_label, getColor(R.color.watch_locked))
        }
        false -> {
            views.setViewVisibility(R.id.watch_lock_chip, View.VISIBLE)
            views.setImageViewResource(R.id.watch_lock_icon, R.drawable.ic_watch_unlock)
            views.setTextViewText(R.id.watch_lock_label, "Unlocked")
            views.setTextColor(R.id.watch_lock_label, getColor(R.color.watch_unlocked))
        }
        null -> {
            views.setViewVisibility(R.id.watch_lock_chip, View.GONE)
        }
    }

    val battery = payload.battery
    if (battery != null) {
        views.setViewVisibility(R.id.watch_battery_row, View.VISIBLE)
        views.setViewVisibility(
            R.id.watch_bolt_icon,
            if (payload.charging) View.VISIBLE else View.GONE,
        )
        views.setTextViewText(R.id.watch_battery_pct, "$battery%")
        views.setProgressBar(R.id.watch_battery_bar, 100, battery, false)
        val rightLabel = when {
            payload.charging -> "→ 90%"
            payload.range != null -> payload.range
            else -> ""
        }
        views.setTextViewText(R.id.watch_right_metric, rightLabel)
        views.setViewVisibility(
            R.id.watch_right_metric,
            if (rightLabel.isNotEmpty()) View.VISIBLE else View.GONE,
        )
    } else {
        views.setViewVisibility(R.id.watch_battery_row, View.GONE)
    }

    val detailText = payload.detail ?: payload.text
    views.setTextViewText(R.id.watch_detail, detailText)
    return views
}

private fun Context.buildWatchCompactRemoteViews(payload: WatchNotificationPayload): RemoteViews {
    val views = RemoteViews(packageName, R.layout.watch_notification_compact)

    val (dotRes, baseStatus) = when (payload.status) {
        "connected" -> R.drawable.watch_dot_connected to
            if (payload.charging) "Connected · Charging" else "Connected"
        "reconnecting" -> R.drawable.watch_dot_searching to "Connecting…"
        "searching" -> R.drawable.watch_dot_searching to "Searching…"
        else -> R.drawable.watch_dot_offline to "Out of range"
    }
    val statusText = if (payload.timeLeft != null && !payload.charging) {
        "$baseStatus · ${payload.timeLeft}"
    } else {
        baseStatus
    }
    views.setImageViewResource(R.id.watch_status_dot, dotRes)
    views.setTextViewText(R.id.watch_status_label, statusText)

    when (payload.locked) {
        true -> {
            views.setViewVisibility(R.id.watch_lock_chip, View.VISIBLE)
            views.setImageViewResource(R.id.watch_lock_icon, R.drawable.ic_watch_lock)
            views.setTextViewText(R.id.watch_lock_label, "Locked")
            views.setTextColor(R.id.watch_lock_label, getColor(R.color.watch_locked))
        }
        false -> {
            views.setViewVisibility(R.id.watch_lock_chip, View.VISIBLE)
            views.setImageViewResource(R.id.watch_lock_icon, R.drawable.ic_watch_unlock)
            views.setTextViewText(R.id.watch_lock_label, "Unlocked")
            views.setTextColor(R.id.watch_lock_label, getColor(R.color.watch_unlocked))
        }
        null -> {
            views.setViewVisibility(R.id.watch_lock_chip, View.GONE)
        }
    }

    val battery = payload.battery
    if (battery != null) {
        views.setViewVisibility(R.id.watch_battery_row, View.VISIBLE)
        views.setViewVisibility(R.id.watch_detail, View.GONE)
        views.setViewVisibility(
            R.id.watch_bolt_icon,
            if (payload.charging) View.VISIBLE else View.GONE,
        )
        views.setTextViewText(R.id.watch_battery_pct, "$battery%")
        views.setProgressBar(R.id.watch_battery_bar, 100, battery, false)
        val rightLabel = when {
            payload.charging -> "→ 90%"
            payload.range != null -> payload.range
            else -> ""
        }
        views.setTextViewText(R.id.watch_right_metric, rightLabel)
        views.setViewVisibility(
            R.id.watch_right_metric,
            if (rightLabel.isNotEmpty()) View.VISIBLE else View.GONE,
        )
    } else {
        views.setViewVisibility(R.id.watch_battery_row, View.GONE)
        views.setViewVisibility(R.id.watch_detail, View.VISIBLE)
        views.setTextViewText(R.id.watch_detail, payload.detail ?: payload.text)
    }

    return views
}

private fun smallIconFor(payload: WatchNotificationPayload): Int = when {
    payload.status != "connected" -> R.drawable.ic_stat_searching
    payload.charging -> R.drawable.ic_stat_charging
    payload.locked == true -> R.drawable.ic_stat_lock
    payload.frontWheelLogo -> R.drawable.ic_stat_scooter_front
    else -> R.drawable.ic_stat_scooter
}

internal fun Context.buildWatchNotification(payload: WatchNotificationPayload): Notification {
    val compactViews = buildWatchCompactRemoteViews(payload)
    val expandedViews = buildWatchRemoteViews(payload)
    val builder = chargeNotification(false, smallIcon = smallIconFor(payload))
        .setContentTitle(payload.title)
        .setContentText(payload.text)
        .setCustomContentView(compactViews)
        .setCustomBigContentView(expandedViews)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
        builder.setStyle(Notification.DecoratedCustomViewStyle())
    }
    return builder.build()
}

internal fun Context.updateWatchNotification(payload: WatchNotificationPayload) {
    if (!ChargeMonitorService.isRunning || ChargeMonitorService.stopRequested) return
    getSystemService(NotificationManager::class.java)
        .notify(WATCH_NOTIFICATION_ID, buildWatchNotification(payload))
}

internal fun Context.cancelWatchNotification() {
    getSystemService(NotificationManager::class.java).cancel(WATCH_NOTIFICATION_ID)
}

/**
 * Unified foreground service (`connectedDevice`) that keeps ScooterKey's BLE
 * session and auto-reconnect loop alive while locked, charging below 90%, or
 * within the user's background auto-connect window. Displays a custom read-only
 * visual status card with no motor-unlock or disconnect actions on the lock screen.
 */
class ChargeMonitorService : Service() {
    companion object {
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STATUS = "status"
        const val EXTRA_HAS_LOCK = "has_lock"
        const val EXTRA_LOCKED = "locked"
        const val EXTRA_CHARGING = "charging"
        const val EXTRA_BATTERY = "battery"
        const val EXTRA_RANGE = "range"
        const val EXTRA_TIME_LEFT = "time_left"
        const val EXTRA_DETAIL = "detail"
        const val EXTRA_FRONT_WHEEL_LOGO = "front_wheel_logo"
        const val DEFAULT_TITLE = "Scooter status"
        const val DEFAULT_TEXT = "Keeping Bluetooth ready nearby."
        var onDisconnectRequested: (() -> Unit)? = null
        @Volatile var surviveRecents = false
        @Volatile var isStarting = false
        @Volatile var isRunning = false
        @Volatile var stopRequested = false
        @Volatile internal var latestPayload: WatchNotificationPayload? = null
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val payload = latestPayload ?: WatchNotificationPayload.fromIntent(intent)
        val notification = buildWatchNotification(payload)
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
            latestPayload = null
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
        latestPayload = null
        onDisconnectRequested?.invoke()
        cancelWatchNotification()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf(startId)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (surviveRecents && (isRunning || isStarting) && !stopRequested) {
            super.onTaskRemoved(rootIntent)
            return
        }
        isStarting = false
        isRunning = false
        stopRequested = false
        latestPayload = null
        onDisconnectRequested?.invoke()
        cancelWatchNotification()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isStarting = false
        isRunning = false
        stopRequested = false
        latestPayload = null
        cancelWatchNotification()
        super.onDestroy()
    }
}
