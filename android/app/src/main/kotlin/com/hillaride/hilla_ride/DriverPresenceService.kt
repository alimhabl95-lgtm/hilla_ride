package com.hillaride.hilla_ride

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * Native Android presence. A location foreground service collects GPS and
 * writes heartbeats even when the Flutter isolate is paused.
 */
class DriverPresenceService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var publisher: DriverPresencePublisher? = null
    private var lastLocation: Location? = null
    private var lastGpsWriteAt = 0L
    private val handler = Handler(Looper.getMainLooper())
    private val fused by lazy { LocationServices.getFusedLocationProviderClient(this) }
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    private val locationCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            val location = result.lastLocation ?: return
            onFreshLocation(location)
        }
    }

    private val heartbeatTick = object : Runnable {
        override fun run() {
            publisher?.publishHeartbeat()
            maybeStationaryGps()
            handler.postDelayed(this, HEARTBEAT_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return try {
            startInForeground()
            val driverId = intent?.getStringExtra(EXTRA_DRIVER_ID)
                ?: prefs().getString(PREF_DRIVER_ID, null)
            if (driverId.isNullOrBlank()) {
                Log.w(TAG, "Presence service started without a driver id")
                stopSelf()
                return START_NOT_STICKY
            }
            prefs().edit().putString(PREF_DRIVER_ID, driverId).apply()
            publisher = DriverPresencePublisher(driverId)
            isRunning = true
            acquireLocks()
            startNativeLocation()
            startHeartbeat()
            watchNetwork()
            START_STICKY
        } catch (error: Exception) {
            Log.w(TAG, "Presence service could not enter the foreground", error)
            isRunning = false
            stopSelf()
            START_NOT_STICKY
        }
    }

    override fun onDestroy() {
        isRunning = false
        handler.removeCallbacksAndMessages(null)
        try {
            fused.removeLocationUpdates(locationCallback)
        } catch (_: Exception) {
        }
        unwatchNetwork()
        releaseLocks()
        publisher = null
        super.onDestroy()
    }

    private fun startNativeLocation() {
        if (!hasLocationPermission()) {
            Log.w(TAG, "Location permission is missing")
            stopSelf()
            return
        }
        val manager = getSystemService(LocationManager::class.java)
        val enabled = if (manager == null) {
            false
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            manager.isLocationEnabled
        } else {
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
        if (!enabled) {
            Log.w(TAG, "Location services are disabled")
            stopSelf()
            return
        }
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 5_000L)
            .setMinUpdateIntervalMillis(3_000L)
            .setMinUpdateDistanceMeters(0f)
            .setWaitForAccurateLocation(false)
            .build()
        fused.requestLocationUpdates(request, locationCallback, Looper.getMainLooper())
        fused.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, null)
            .addOnSuccessListener { location ->
                if (location != null) onFreshLocation(location, force = true)
            }
    }

    private fun onFreshLocation(location: Location, force: Boolean = false) {
        if (!DriverPresencePublisher.isFresh(location)) return
        lastLocation = Location(location)
        val elapsed = System.currentTimeMillis() - lastGpsWriteAt
        val shouldForce = force || lastGpsWriteAt == 0L || elapsed >= STATIONARY_GPS_MS
        publisher?.publishLocation(location, force = shouldForce)
        if (shouldForce) lastGpsWriteAt = System.currentTimeMillis()
    }

    private fun maybeStationaryGps() {
        val latest = lastLocation
        if (latest != null && DriverPresencePublisher.isFresh(latest) &&
            System.currentTimeMillis() - lastGpsWriteAt >= STATIONARY_GPS_MS
        ) {
            publisher?.publishLocation(latest, force = true)
            lastGpsWriteAt = System.currentTimeMillis()
            return
        }
        fused.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, null)
            .addOnSuccessListener { location ->
                if (location != null) onFreshLocation(location, force = true)
            }
    }

    private fun startHeartbeat() {
        handler.removeCallbacks(heartbeatTick)
        publisher?.publishHeartbeat()
        handler.postDelayed(heartbeatTick, HEARTBEAT_MS)
    }

    private fun watchNetwork() {
        unwatchNetwork()
        val manager = getSystemService(ConnectivityManager::class.java) ?: return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                handler.post {
                    publisher?.retryPending()
                    fused.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, null)
                        .addOnSuccessListener { location ->
                            if (location != null) onFreshLocation(location, force = true)
                        }
                }
            }
        }
        networkCallback = callback
        try {
            manager.registerDefaultNetworkCallback(callback)
        } catch (error: Exception) {
            Log.w(TAG, "Network recovery callback was not registered", error)
        }
    }

    private fun unwatchNetwork() {
        val callback = networkCallback ?: return
        networkCallback = null
        try {
            getSystemService(ConnectivityManager::class.java)?.unregisterNetworkCallback(callback)
        } catch (_: Exception) {
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION)
        val coarse = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION)
        return fine == PackageManager.PERMISSION_GRANTED || coarse == PackageManager.PERMISSION_GRANTED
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
            .setContentText("أنت متصل ومستعد لاستقبال المشاوير")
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

    private fun prefs() = getSharedPreferences(PREFS, MODE_PRIVATE)

    companion object {
        @Volatile
        var isRunning: Boolean = false
            private set

        private const val TAG = "DriverPresence"
        private const val CHANNEL_ID = "driver_presence_location"
        private const val NOTIFICATION_ID = 75416
        private const val WAKELOCK_TAG = "HelloTukTuk:DriverPresence"
        private const val WIFILOCK_TAG = "HelloTukTuk:DriverPresenceWifi"
        private const val PREFS = "driver_presence"
        private const val PREF_DRIVER_ID = "driverId"
        private const val EXTRA_DRIVER_ID = "driverId"
        private const val HEARTBEAT_MS = 75_000L
        private const val STATIONARY_GPS_MS = 90_000L

        fun start(context: Context, driverId: String) {
            if (driverId.isBlank()) {
                throw IllegalArgumentException("missing_driver")
            }
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager != null && !manager.areNotificationsEnabled()) {
                throw IllegalStateException("notifications_disabled")
            }
            context.getSharedPreferences(PREFS, MODE_PRIVATE)
                .edit()
                .putString(PREF_DRIVER_ID, driverId)
                .apply()
            val intent = Intent(context, DriverPresenceService::class.java)
                .putExtra(EXTRA_DRIVER_ID, driverId)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.getSharedPreferences(PREFS, MODE_PRIVATE)
                .edit()
                .remove(PREF_DRIVER_ID)
                .apply()
            context.stopService(Intent(context, DriverPresenceService::class.java))
        }
    }
}
