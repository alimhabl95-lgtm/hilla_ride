package com.hillaride.hilla_ride

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat

/**
 * Holds the process in the foreground while a driver is online.
 * Does not read or write a location. GPS still comes from the device.
 */
class DriverPresenceService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return try {
            startInForeground()
            isRunning = true
            acquireLocks()
            START_NOT_STICKY
        } catch (error: Exception) {
            Log.w(TAG, "Presence service could not enter the foreground", error)
            isRunning = false
            stopSelf()
            START_NOT_STICKY
        }
    }

    override fun onDestroy() {
        isRunning = false
        releaseLocks()
        super.onDestroy()
    }

    private fun startInForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        ensureChannel()
        val launch = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = if (launch == null) {
            null
        } else {
            PendingIntent.getActivity(
                this,
                0,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Hello Tuk-Tuk")
            .setContentText("مشاركة موقع التوك توك أثناء الرحلة")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pending)
            .build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "مشاركة الموقع",
            NotificationManager.IMPORTANCE_LOW,
        )
        channel.setSound(null, null)
        channel.enableVibration(false)
        channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        manager.createNotificationChannel(channel)
    }

    private fun acquireLocks() {
        releaseLocks()
        try {
            val power = getSystemService(POWER_SERVICE) as? PowerManager
            if (power != null) {
                wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKELOCK_TAG).apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (error: Exception) {
            Log.w(TAG, "Partial wake lock was not acquired", error)
        }
        try {
            val wifi = applicationContext.getSystemService(WIFI_SERVICE) as? WifiManager
            if (wifi != null) {
                @Suppress("DEPRECATION")
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wifi.createWifiLock(mode, WIFILOCK_TAG).apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (error: Exception) {
            Log.w(TAG, "Wi-Fi lock was not acquired", error)
        }
    }

    private fun releaseLocks() {
        val cpu = wakeLock
        wakeLock = null
        if (cpu != null && cpu.isHeld) cpu.release()
        val radio = wifiLock
        wifiLock = null
        if (radio != null && radio.isHeld) radio.release()
    }

    companion object {
        @Volatile
        var isRunning: Boolean = false
            private set

        private const val TAG = "DriverPresence"
        private const val CHANNEL_ID = "driver_presence_location"
        private const val NOTIFICATION_ID = 75416
        private const val WAKELOCK_TAG = "HelloTukTuk:DriverPresence"
        private const val WIFILOCK_TAG = "HelloTukTuk:DriverPresenceWifi"

        fun start(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager != null && !manager.areNotificationsEnabled()) {
                Log.w(TAG, "Notifications are disabled, so presence cannot stay in the foreground")
                return
            }
            val intent = Intent(context, DriverPresenceService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, DriverPresenceService::class.java))
        }
    }
}
