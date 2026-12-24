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
internal fun Context.dashboard() = Intent(this, LauncherActivity::class.java).apply {
    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
}

internal fun Context.shortcut() = PendingIntent.getActivity(
    this, 0, dashboard(), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
)

class LauncherActivity : FlutterActivity() {
    private var feedbackChannel: MethodChannel? = null
    private var tactileFeedback: TactileFeedback? = null
    private var appInitiatedFinish = false

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        return (application as ScooterKeyApp).ensureEngine()
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // Engine-scoped channels are registered once in ScooterKeyApp so BLE
        // scanning and notifications keep working if LauncherActivity is swiped
        // from Recents while surviveRecents is enabled. TactileFeedback is
        // Activity-scoped and rebinds whenever LauncherActivity attaches.
        val feedback = TactileFeedback(this)
        tactileFeedback = feedback
        feedbackChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scooter/feedback").also {
            it.setMethodCallHandler(feedback)
        }
        deliverOAuthIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        (application as? ScooterKeyApp)?.activityVisible = true
    }

    override fun onPause() {
        (application as? ScooterKeyApp)?.activityVisible = false
        super.onPause()
    }

    override fun finish() {
        appInitiatedFinish = true
        super.finish()
    }

    override fun onDestroy() {
        feedbackChannel?.setMethodCallHandler(null)
        feedbackChannel = null
        tactileFeedback?.dispose()
        tactileFeedback = null
        val app = application as? ScooterKeyApp
        val iconSwitchFinishing =
            isFinishing && !appInitiatedFinish && app?.consumeIconSwitchProtection() == true
        val keepAlive = ChargeMonitorService.surviveRecents &&
            (ChargeMonitorService.isRunning || ChargeMonitorService.isStarting) &&
            !ChargeMonitorService.stopRequested
        val shouldDestroyEngine = !keepAlive && !iconSwitchFinishing && isFinishing
        if (shouldDestroyEngine) {
            app?.backgroundScan?.stop()
            app?.stopWatchService()
        }
        if (!iconSwitchFinishing) {
            try {
                stopService(Intent(this, SignInKeepAliveService::class.java))
            } catch (_: Throwable) {}
        }
        super.onDestroy()
        if (iconSwitchFinishing) {
            app?.reopenAfterIconSwitch()
        } else if (shouldDestroyEngine) {
            app?.destroyEngine()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        deliverOAuthIntent(intent)
    }

    private fun deliverOAuthIntent(incoming: Intent?) {
        val data = incoming?.data ?: return
        if (data.scheme == "scooterkey" && data.host == "oauth") {
            (application as? ScooterKeyApp)?.oauthChannel?.invokeMethod("onCallback", data.toString())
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
