package com.hillaride.hilla_ride

import android.Manifest
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Temporary ride-alert log for Build 219 physical testing.
 * Never store tokens, passwords, or phone numbers.
 */
object RideAlertDiagnostics {
    private const val FILE_NAME = "ride_alert_diagnostics.log"
    private const val MAX_CHARS = 48_000

    fun event(context: Context, name: String, detail: String = "") {
        val stamp = SimpleDateFormat("HH:mm:ss.SSS", Locale.US).format(Date())
        val clean = detail.replace(Regex("(?i)bearer\\s+[A-Za-z0-9._\\-]+"), "bearer [redacted]")
        val line = "$stamp $name ${clean.take(400)}".trim()
        synchronized(this) {
            try {
                val file = File(context.applicationContext.filesDir, FILE_NAME)
                file.appendText(line + "\n")
                val text = file.readText()
                if (text.length > MAX_CHARS) {
                    file.writeText(text.takeLast(MAX_CHARS / 2))
                }
            } catch (_: Exception) {
            }
        }
        android.util.Log.i("HillaRideAlert", line)
    }

    fun text(context: Context): String {
        val file = File(context.applicationContext.filesDir, FILE_NAME)
        val log = if (file.exists()) file.readText() else ""
        return buildString {
            appendLine("build=219")
            appendLine(deviceState(context))
            appendLine(channelState(context))
            appendLine("---")
            append(log)
        }
    }

    fun clear(context: Context) {
        File(context.applicationContext.filesDir, FILE_NAME).delete()
    }

    fun deviceState(context: Context): String {
        val app = context.applicationContext
        val notifications = if (Build.VERSION.SDK_INT >= 24) {
            notificationManager(app).areNotificationsEnabled()
        } else {
            true
        }
        val post = if (Build.VERSION.SDK_INT >= 33) {
            app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val overlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(app)
        } else {
            true
        }
        val keyguard = app.getSystemService(KeyguardManager::class.java)
        val audio = app.getSystemService(AudioManager::class.java)
        val locked = keyguard?.isKeyguardLocked == true
        return "notifications=$notifications postPermission=$post overlay=$overlay " +
            "locked=$locked alarmVolume=${audio?.getStreamVolume(AudioManager.STREAM_ALARM)} " +
            "notificationVolume=${audio?.getStreamVolume(AudioManager.STREAM_NOTIFICATION)}"
    }

    fun channelState(context: Context): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "channel=pre-oreo"
        val channel = notificationManager(context).getNotificationChannel(RideOfferOverlay.CHANNEL_ID)
            ?: return "channel=${RideOfferOverlay.CHANNEL_ID} missing"
        val sound = channel.sound?.toString()?.substringAfterLast('/') ?: "none"
        return "channel=${channel.id} importance=${channel.importance} sound=$sound " +
            "vibrate=${channel.shouldVibrate()} lockscreen=${channel.lockscreenVisibility}"
    }

    private fun notificationManager(context: Context): NotificationManager {
        return context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    }
}
