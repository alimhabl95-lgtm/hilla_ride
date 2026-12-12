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
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    private var alarmPlayer: MediaPlayer? = null

    override fun attachBaseContext(newBase: Context) {
        val locale = Locale.forLanguageTag("ar-IQ")
        Locale.setDefault(locale)
        val config = newBase.resources.configuration
        config.setLocale(locale)
        super.attachBaseContext(newBase.createConfigurationContext(config))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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

    private fun ensureAlertChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val sound = Settings.System.DEFAULT_NOTIFICATION_URI
        val audio = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        listOf(
            "driver_ride_requests_v19_default" to "Driver ride requests",
            "ride_chat_messages_v8_default" to "Ride chat messages",
        ).forEach { (id, name) ->
            val channel = NotificationChannel(
                id,
                name,
                NotificationManager.IMPORTANCE_HIGH,
            )
            channel.enableVibration(true)
            channel.setSound(sound, audio)
            manager.createNotificationChannel(channel)
        }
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
