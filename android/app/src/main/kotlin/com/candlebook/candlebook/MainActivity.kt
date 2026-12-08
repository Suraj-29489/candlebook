package com.candlebook.candlebook

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var networkMonitor: NetworkMonitor? = null
    private var backgroundChannel: MethodChannel? = null
    private var pendingOpenRoute: String? = null
    private var pendingPermResult: MethodChannel.Result? = null

    companion object {
        private const val REQ_POST_NOTIFICATIONS = 9401
        private const val CHANNEL_NETWORK = "com.candlebook.candlebook/network"
        private const val CHANNEL_NETWORK_EVENTS = "com.candlebook.candlebook/network_events"
        private const val CHANNEL_BACKGROUND = "com.candlebook.candlebook/background"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractNotificationRoute(intent)
        NotificationScheduler.rescheduleAll(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = intent.getStringExtra(NotificationScheduler.EXTRA_OPEN_ROUTE)
        if (!route.isNullOrEmpty()) {
            pendingOpenRoute = route
            backgroundChannel?.invokeMethod("onOpenRoute", route)
        }
    }

    private fun extractNotificationRoute(intent: Intent?) {
        val route = intent?.getStringExtra(NotificationScheduler.EXTRA_OPEN_ROUTE)
        if (!route.isNullOrEmpty()) {
            pendingOpenRoute = route
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        networkMonitor?.dispose()
        val monitor = NetworkMonitor(applicationContext)
        networkMonitor = monitor

        MethodChannel(messenger, CHANNEL_NETWORK).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkOnline" -> monitor.checkOnlineWithFallback { online ->
                    result.success(online)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, CHANNEL_NETWORK_EVENTS).setStreamHandler(monitor)

        val bg = MethodChannel(messenger, CHANNEL_BACKGROUND)
        backgroundChannel = bg
        bg.setMethodCallHandler { call, result ->
            when (call.method) {
                "configure" -> {
                    val userId = call.argument<String>("userId")
                    val dbPath = call.argument<String>("dbPath")
                    val notifEnabled = call.argument<Boolean>("notificationsEnabled")
                    val bgSyncEnabled = call.argument<Boolean>("backgroundSyncEnabled")
                    BackgroundSyncHelper.saveConfig(
                        applicationContext,
                        userId,
                        dbPath,
                        notifEnabled,
                        bgSyncEnabled
                    )
                    NotificationScheduler.rescheduleAll(applicationContext)
                    result.success(true)
                }
                "getInitialRoute" -> {
                    val route = pendingOpenRoute
                    pendingOpenRoute = null
                    result.success(route)
                }
                "requestNotificationPermission" -> {
                    if (NotificationScheduler.hasNotificationPermission(this)) {
                        NotificationScheduler.rescheduleAll(applicationContext)
                        result.success(true)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pendingPermResult?.success(false)
                        pendingPermResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_POST_NOTIFICATIONS
                        )
                    } else {
                        result.success(true)
                    }
                }
                "scheduleNotifications" -> {
                    NotificationScheduler.rescheduleAll(applicationContext)
                    result.success(true)
                }
                "triggerImmediateSync" -> {
                    NotificationScheduler.triggerImmediateBackgroundSync(applicationContext)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                NotificationScheduler.rescheduleAll(applicationContext)
            }
            pendingPermResult?.success(granted)
            pendingPermResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        networkMonitor?.dispose()
        networkMonitor = null
        backgroundChannel = null
        super.onDestroy()
    }
}
