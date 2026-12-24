package com.dimitrisky.scooter_key

import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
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
    @Volatile
    var activityVisible = false
    @Volatile
    private var iconSwitchProtectedUntil = 0L
    @Volatile
    private var shouldReopenOnIconSwitch = false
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

    internal fun consumeIconSwitchProtection(): Boolean {
        val active = SystemClock.elapsedRealtime() <= iconSwitchProtectedUntil
        if (active) iconSwitchProtectedUntil = 0L
        return active
    }

    internal fun reopenAfterIconSwitch() {
        val reopen = shouldReopenOnIconSwitch
        shouldReopenOnIconSwitch = false
        if (!reopen) return
        mainHandler.post {
            try {
                startActivity(dashboard().addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION))
            } catch (_: Throwable) {}
        }
    }

    private fun rearIconAlias() = ComponentName(this, "$packageName.MainActivity")
    private fun frontIconAlias() = ComponentName(this, "$packageName.FrontWheelActivity")

    private fun verifyAliasDeclared(component: ComponentName) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getActivityInfo(
                component,
                PackageManager.ComponentInfoFlags.of(
                    PackageManager.MATCH_DISABLED_COMPONENTS.toLong()
                ),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getActivityInfo(component, PackageManager.MATCH_DISABLED_COMPONENTS)
        }
    }

    fun isFrontAppIconEnabled(): Boolean =
        packageManager.getComponentEnabledSetting(frontIconAlias()) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED

    fun setFrontAppIconEnabled(front: Boolean): Boolean {
        val rearAlias = rearIconAlias()
        val frontAlias = frontIconAlias()
        verifyAliasDeclared(rearAlias)
        verifyAliasDeclared(frontAlias)

        val frontState = packageManager.getComponentEnabledSetting(frontAlias)
        val rearState = packageManager.getComponentEnabledSetting(rearAlias)
        val frontEnabled = frontState == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        val rearEnabled =
            rearState == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT ||
                rearState == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        if ((front && frontEnabled && !rearEnabled) ||
            (!front && !frontEnabled && rearEnabled)
        ) {
            return front
        }

        val enableTarget = if (front) frontAlias else rearAlias
        val disableTarget = if (front) rearAlias else frontAlias
        shouldReopenOnIconSwitch = activityVisible
        iconSwitchProtectedUntil = SystemClock.elapsedRealtime() + 2_500L

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.setComponentEnabledSettings(
                listOf(
                    PackageManager.ComponentEnabledSetting(
                        enableTarget,
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                        PackageManager.DONT_KILL_APP,
                    ),
                    PackageManager.ComponentEnabledSetting(
                        disableTarget,
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP,
                    ),
                )
            )
        } else {
            // Enable the new entry point before disabling the old one so zero
            // launcher entry points are never exposed.
            packageManager.setComponentEnabledSetting(
                enableTarget,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            packageManager.setComponentEnabledSetting(
                disableTarget,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
        return isFrontAppIconEnabled()
    }

    private fun configureChannels(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "scooter/backgroundScan")
            .setStreamHandler(backgroundScan)

        MethodChannel(messenger, "scooter/icon")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "get" -> result.success(isFrontAppIconEnabled())
                        "set" -> {
                            val front = call.arguments as? Boolean
                            if (front == null) {
                                result.error("invalid_args", "Expected boolean icon flag.", null)
                            } else {
                                result.success(setFrontAppIconEnabled(front))
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("icon_failed", e.message ?: "Could not change the app icon.", null)
                }
            }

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
