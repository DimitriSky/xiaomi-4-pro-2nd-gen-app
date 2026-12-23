package com.dimitrisky.scooter_key

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.service.quicksettings.TileService
import android.widget.RemoteViews
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// Shortcuts can open the dashboard only. No external intent can actuate the motor.
private fun Context.dashboard() = Intent(this, MainActivity::class.java).apply {
    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
}

internal fun Context.shortcut() = PendingIntent.getActivity(
    this, 0, dashboard(), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
)

class MainActivity : FlutterActivity() {
    private val backgroundScan by lazy { BackgroundScan(applicationContext) }
    private var oauthChannel: MethodChannel? = null
    private var chargeChannel: MethodChannel? = null
    private var tactileFeedback: TactileFeedback? = null

    private fun stopWatchService(service: Intent = Intent(this, ChargeMonitorService::class.java)) {
        if (ChargeMonitorService.isStarting && !ChargeMonitorService.isRunning) {
            // Defer stop until onStartCommand calls startForeground(),
            // avoiding ForegroundServiceDidNotStartInTimeException.
            ChargeMonitorService.stopRequested = true
        } else {
            ChargeMonitorService.isStarting = false
            ChargeMonitorService.isRunning = false
            ChargeMonitorService.stopRequested = false
            stopService(service)
            cancelWatchNotification()
        }
    }

    override fun onDestroy() {
        backgroundScan.stop()
        ChargeMonitorService.onDisconnectRequested = null
        stopWatchService()
        tactileFeedback?.dispose()
        tactileFeedback = null
        try {
            stopService(Intent(this, SignInKeepAliveService::class.java))
        } catch (_: Throwable) {}
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "scooter/backgroundScan")
            .setStreamHandler(backgroundScan)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scooter/widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "update") {
                    val last = call.arguments as? Boolean
                    val label = when (last) {
                        true -> "Last seen locked"
                        false -> "Last seen unlocked"
                        null -> "Controls"
                    }
                    getSharedPreferences("widget", MODE_PRIVATE).edit().putString("last", label).apply()
                    val manager = AppWidgetManager.getInstance(this)
                    KeyWidget().onUpdate(this, manager, manager.getAppWidgetIds(ComponentName(this, KeyWidget::class.java)))
                    result.success(null)
                } else result.notImplemented()
            }
        oauthChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scooter/oauth").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startKeepAlive" -> {
                        try {
                            val svc = Intent(this, SignInKeepAliveService::class.java)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(svc)
                            } else {
                                startService(svc)
                            }
                        } catch (_: Throwable) {}
                        result.success(null)
                    }
                    "stopKeepAlive" -> {
                        try {
                            stopService(Intent(this, SignInKeepAliveService::class.java))
                        } catch (_: Throwable) {}
                        result.success(null)
                    }
                    "bringToFront" -> {
                        try {
                            startActivity(dashboard())
                        } catch (_: Throwable) {}
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        val charge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scooter/charge")
        chargeChannel = charge
        ChargeMonitorService.onDisconnectRequested = {
            runOnUiThread {
                try {
                    chargeChannel?.invokeMethod("onDisconnect", null)
                } catch (_: Throwable) {}
            }
        }
        charge.setMethodCallHandler { call, result ->
            val service = Intent(this, ChargeMonitorService::class.java)
            try {
                when (call.method) {
                    "start" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?>
                        val title = args?.get("title") as? String
                        val text = args?.get("text") as? String
                        if (title != null) service.putExtra(ChargeMonitorService.EXTRA_TITLE, title)
                        if (text != null) service.putExtra(ChargeMonitorService.EXTRA_TEXT, text)
                        ChargeMonitorService.stopRequested = false
                        ChargeMonitorService.isStarting = true
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(service)
                            } else {
                                startService(service)
                            }
                            result.success(true)
                        } catch (e: RuntimeException) {
                            ChargeMonitorService.isStarting = false
                            ChargeMonitorService.stopRequested = false
                            throw e
                        }
                    }
                    "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?>
                        val title = args?.get("title") as? String ?: ChargeMonitorService.DEFAULT_TITLE
                        val text = args?.get("text") as? String ?: ChargeMonitorService.DEFAULT_TEXT
                        updateWatchNotification(title, text)
                        result.success(null)
                    }
                    "stop" -> {
                        stopWatchService(service)
                        result.success(null)
                    }
                    "alert" -> {
                        showChargeAlert(call.arguments as Int)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: RuntimeException) {
                result.error("charge", "Scooter status notification unavailable", null)
            }
        }
        deliverOAuthIntent(intent)
        val feedback = TactileFeedback(this)
        tactileFeedback = feedback
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scooter/feedback")
            .setMethodCallHandler(feedback)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        deliverOAuthIntent(intent)
    }

    private fun deliverOAuthIntent(incoming: Intent?) {
        val data = incoming?.data ?: return
        if (data.scheme == "scooterkey" && data.host == "oauth") {
            oauthChannel?.invokeMethod("onCallback", data.toString())
            incoming.data = null
        }
    }
}

/**
 * Ephemeral foreground service active strictly during the 1-3 minute Xiaomi
 * browser sign-in flow so Android 14-17 does not freeze the process or invoke
 * InetDiag SOCK_DESTROY on the active Xiaomi long-polling TCP socket while
 * Chrome Custom Tabs has foreground focus.
 */
class SignInKeepAliveService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val autoStop = Runnable { stopSelf() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val channelId = "xiaomi_signin"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(NotificationManager::class.java)
            if (mgr?.getNotificationChannel(channelId) == null) {
                val ch = NotificationChannel(
                    channelId,
                    "Xiaomi Sign-In",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Keeps Xiaomi sign-in confirmation active while your browser is open"
                    setShowBadge(false)
                }
                mgr?.createNotificationChannel(ch)
            }
        }
        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
            .setSmallIcon(R.drawable.ic_key)
            .setContentTitle("ScooterKey")
            .setContentText("Waiting for Xiaomi sign-in confirmation…")
            .setContentIntent(shortcut())
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                4031,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(4031, notification)
        }
        handler.removeCallbacks(autoStop)
        handler.postDelayed(autoStop, 5 * 60 * 1000L)
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf(startId)
    }

    override fun onDestroy() {
        handler.removeCallbacks(autoStop)
        super.onDestroy()
    }
}

class KeyWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.key_widget)
        views.setOnClickPendingIntent(R.id.key_home, context.shortcut())
        views.setTextViewText(R.id.last, context.getSharedPreferences("widget", Context.MODE_PRIVATE).getString("last", "Controls"))
        for (id in ids) manager.updateAppWidget(id, views)
    }
}

class KeyTile : TileService() {
    @Suppress("DEPRECATION")
    override fun onClick() {
        super.onClick()
        unlockAndRun {
            if (Build.VERSION.SDK_INT >= 34) startActivityAndCollapse(shortcut())
            else startActivityAndCollapse(dashboard())
        }
    }
}
