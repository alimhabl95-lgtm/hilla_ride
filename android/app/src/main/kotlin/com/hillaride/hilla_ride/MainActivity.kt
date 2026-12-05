package com.hillaride.hilla_ride

import android.content.Context
import android.media.MediaPlayer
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
        try {
            Settings.Secure.putInt(
                contentResolver,
                "show_ime_with_hard_keyboard",
                1,
            )
        } catch (_: Exception) {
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
