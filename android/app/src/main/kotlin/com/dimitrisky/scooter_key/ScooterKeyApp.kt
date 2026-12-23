package com.dimitrisky.scooter_key

import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Owns a cached [FlutterEngine] and engine-scoped platform channels so that
 * when the user enables "Keep running after swiping from Recents", BLE
 * scanning, telemetry polling, and custom notification updates continue cleanly
 * even after [MainActivity] is destroyed.
 */
class ScooterKeyApp : Application() {
    companion object {
        const val ENGINE_ID = "scooter_key_engine"
        private const val WATCH_PREFS = "watch_prefs"
        private const val KEY_SURVIVE_RECENTS = "survive_recents"

        @Volatile
        var instance: ScooterKeyApp? = null
            private set
    }

    internal lateinit var backgroundScan: BackgroundScan
        private set
    var oauthChannel: MethodChannel? = null
        private set
    var chargeChannel: MethodChannel? = null
        private set
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        instance = this
        ChargeMonitorService.surviveRecents =
            getSharedPreferences(WATCH_PREFS, MODE_PRIVATE)
                .getBoolean(KEY_SURVIVE_RECENTS, false)
        backgroundScan = BackgroundScan(applicationContext)
    }

    fun ensureEngine(): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        val existing = cache.get(ENGINE_ID)
        if (existing != null) return existing
        val engine = FlutterEngine(this)
        configureChannels(engine)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault()
        )
        cache.put(ENGINE_ID, engine)
        return engine
    }

    fun destroyEngine() {
        val cache = FlutterEngineCache.getInstance()
        val engine = cache.get(ENGINE_ID)
        cache.remove(ENGINE_ID)
        oauthChannel = null
        chargeChannel = null
        engine?.destroy()
    }

    fun stopWatchService(service: Intent = Intent(this, ChargeMonitorService::class.java)) {
        if (ChargeMonitorService.isStarting && !ChargeMonitorService.isRunning) {
            // Defer stop until onStartCommand calls startForeground(),
            // avoiding ForegroundServiceDidNotStartInTimeException.
            ChargeMonitorService.stopRequested = true
        } else {
            ChargeMonitorService.isStarting = false
            ChargeMonitorService.isRunning = false
            ChargeMonitorService.stopRequested = false
            ChargeMonitorService.latestPayload = null
            stopService(service)
            cancelWatchNotification()
        }
    }

    private fun configureChannels(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "scooter/backgroundScan")
            .setStreamHandler(backgroundScan)

        MethodChannel(messenger, "scooter/widget")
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
                    KeyWidget().onUpdate(
                        this,
                        manager,
                        manager.getAppWidgetIds(ComponentName(this, KeyWidget::class.java)),
                    )
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        oauthChannel = MethodChannel(messenger, "scooter/oauth").also { ch ->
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

        val charge = MethodChannel(messenger, "scooter/charge")
        chargeChannel = charge
        ChargeMonitorService.onDisconnectRequested = {
            mainHandler.post {
                try {
                    chargeChannel?.invokeMethod("onDisconnect", null)
                } catch (_: Throwable) {}
            }
        }
        charge.setMethodCallHandler { call, result ->
            val service = Intent(this, ChargeMonitorService::class.java)
            try {
                when (call.method) {
                    "setSurviveRecents" -> {
                        val enabled = call.arguments as? Boolean ?: false
                        ChargeMonitorService.surviveRecents = enabled
                        getSharedPreferences(WATCH_PREFS, MODE_PRIVATE)
                            .edit()
                            .putBoolean(KEY_SURVIVE_RECENTS, enabled)
                            .apply()
                        result.success(null)
                    }
                    "start" -> {
                        @Suppress("UNCHECKED_CAST")
                        val payload = WatchNotificationPayload.fromMap(call.arguments as? Map<String, Any?>)
                        payload.writeToIntent(service)
                        ChargeMonitorService.latestPayload = payload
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
                            ChargeMonitorService.latestPayload = null
                            throw e
                        }
                    }
                    "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        val payload = WatchNotificationPayload.fromMap(call.arguments as? Map<String, Any?>)
                        if (!ChargeMonitorService.stopRequested &&
                            (ChargeMonitorService.isRunning || ChargeMonitorService.isStarting)
                        ) {
                            ChargeMonitorService.latestPayload = payload
                        }
                        updateWatchNotification(payload)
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
    }
}
