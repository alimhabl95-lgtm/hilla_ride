package com.hillaride.hilla_ride

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    private var alarmPlayer: MediaPlayer? = null
    private var pendingRideAction: Map<String, String>? = null

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return FlutterEngineCache.getInstance().get(ENGINE_ID)
    }

    override fun shouldDestroyEngineWithHost(): Boolean {
        return !DriverPresenceService.isRunning
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (!DriverPresenceService.isRunning) {
            FlutterEngineCache.getInstance().remove(ENGINE_ID)
        }
    }

    override fun attachBaseContext(newBase: Context) {
        val locale = Locale.forLanguageTag("ar-IQ")
        Locale.setDefault(locale)
        val config = newBase.resources.configuration
        config.setLocale(locale)
        super.attachBaseContext(newBase.createConfigurationContext(config))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FlutterEngineCache.getInstance().put(ENGINE_ID, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hilla_ride/share")
            .setMethodCallHandler { call, result ->
                val text = call.arguments as? String
                if (call.method != "shareText") {
                    result.notImplemented()
                } else if (text.isNullOrBlank()) {
                    result.error("invalid_text", null, null)
                } else {
                    try {
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        startActivity(Intent.createChooser(intent, null))
                        result.success(null)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.error("share_unavailable", null, null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hilla_ride/ride_overlay")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canDrawOverlays" -> result.success(RideOfferOverlay.canDraw(this))
                    "openOverlaySettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                android.net.Uri.parse("package:$packageName"),
                            )
                            startActivity(intent)
                        }
                        result.success(null)
                    }
                    "show" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?>
                        val data = args?.mapValues { it.value?.toString().orEmpty() } ?: emptyMap()
                        RideOfferOverlay.show(this, data)
                        result.success(RideOfferOverlay.canDraw(this))
                    }
                    "hide" -> {
                        RideOfferOverlay.hide(this)
                        result.success(null)
                    }
                    "consumeAction" -> {
                        val pending = pendingRideAction
                        pendingRideAction = null
                        result.success(pending)
                    }
                    "diagnosticsReport" -> result.success(RideAlertDiagnostics.text(this))
                    "clearDiagnostics" -> {
                        RideAlertDiagnostics.clear(this)
                        result.success(null)
                    }
                    "playTestTone" -> {
                        RideOfferOverlay.playDiagnosticTone(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hilla_ride/presence")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val args = call.arguments as? Map<*, *>
                        val driverId = args?.get("driverId") as? String
                        try {
                            DriverPresenceService.start(this, driverId.orEmpty())
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("presence_start_failed", error.message, null)
                        }
                    }
                    "stop" -> {
                        DriverPresenceService.stop(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hilla_ride/ride_alert")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playLoudAlarm" -> {
                        stopLoudAlarm()
                        result.success(null)
                    }
                    "stopLoudAlarm" -> {
                        stopLoudAlarm()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureRideAction(intent)
        ensureAlertChannels()
        try {
            Settings.Secure.putInt(
                contentResolver,
                "show_ime_with_hard_keyboard",
                1,
            )
        } catch (_: Exception) {
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureRideAction(intent)
        flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
            MethodChannel(messenger, "hilla_ride/ride_overlay_events")
                .invokeMethod("ready", null)
        }
    }

    private fun captureRideAction(intent: Intent?) {
        val rideId = intent?.getStringExtra("rideId").orEmpty()
        val action = intent?.getStringExtra("overlayAction").orEmpty()
        if (rideId.isNotEmpty() && action.isNotEmpty()) {
            pendingRideAction = mapOf("rideId" to rideId, "action" to action)
        }
    }

    private fun ensureAlertChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val defaultSound = Settings.System.DEFAULT_NOTIFICATION_URI
        val defaultAudio = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        RideOfferOverlay.ensureChannel(this)
        listOf(
            "ride_chat_messages_v8_default" to "Ride chat messages",
        ).forEach { (id, name) ->
            val channel = NotificationChannel(
                id,
                name,
                NotificationManager.IMPORTANCE_HIGH,
            )
            channel.enableVibration(true)
            channel.setSound(defaultSound, defaultAudio)
            manager.createNotificationChannel(channel)
        }
    }

    companion object {
        private const val ENGINE_ID = "driver_presence_engine"
    }

    private fun stopLoudAlarm() {
        val player = alarmPlayer ?: return
        alarmPlayer = null
        try {
            if (player.isPlaying) player.stop()
        } catch (_: Exception) {
        }
        player.release()
    }
}
