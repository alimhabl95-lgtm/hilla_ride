package com.hillaride.hilla_ride

import android.location.Location
import android.util.Log
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore

/**
 * Writes genuine GPS and independent heartbeats. A stale coordinate is never
 * given a new locationUpdatedAt.
 */
class DriverPresencePublisher(private val driverId: String) {
    init {
        HillaFirestoreSettings.applyIfNeeded()
    }

    private val db = FirebaseFirestore.getInstance()
    @Volatile var pendingHeartbeat = false
    @Volatile var pendingLocation: Location? = null
    private var lastWriteAt = 0L
    private var lastLat = Double.NaN
    private var lastLng = Double.NaN

    fun canPublish(): Boolean {
        val uid = FirebaseAuth.getInstance().currentUser?.uid
        return !uid.isNullOrBlank() && uid == driverId
    }

    fun publishHeartbeat() {
        if (!canPublish()) {
            pendingHeartbeat = true
            return
        }
        db.collection("drivers").document(driverId)
            .update(
                mapOf(
                    "lastSeenAt" to FieldValue.serverTimestamp(),
                    "presenceVersion" to 2,
                ),
            )
            .addOnSuccessListener { pendingHeartbeat = false }
            .addOnFailureListener { error ->
                pendingHeartbeat = true
                Log.w(TAG, "Heartbeat write failed", error)
            }
    }

    fun publishLocation(location: Location, force: Boolean) {
        if (!isFresh(location)) return
        if (!force && !shouldWrite(location)) return
        pendingLocation = Location(location)
        if (!canPublish()) return
        val heading = if (location.hasBearing()) location.bearing.toDouble() else 0.0
        val payload = hashMapOf<String, Any>(
            "latitude" to location.latitude,
            "longitude" to location.longitude,
            "heading" to heading,
            "geohash" to geohash(location.latitude, location.longitude),
            "locationUpdatedAt" to FieldValue.serverTimestamp(),
            "lastSeenAt" to FieldValue.serverTimestamp(),
        )
        if (location.hasAccuracy()) payload["accuracyM"] = location.accuracy.toDouble()
        db.collection("drivers").document(driverId)
            .update(payload)
            .addOnSuccessListener {
                lastWriteAt = System.currentTimeMillis()
                lastLat = location.latitude
                lastLng = location.longitude
                pendingLocation = null
            }
            .addOnFailureListener { error ->
                Log.w(TAG, "GPS write failed", error)
            }
    }

    fun retryPending() {
        if (pendingHeartbeat) publishHeartbeat()
        val location = pendingLocation
        if (location != null && isFresh(location)) {
            publishLocation(location, force = true)
        } else {
            // Drop a stale pending point. A new measurement must be requested
            // by the location service; an old coordinate is never rewritten.
            pendingLocation = null
        }
    }

    private fun shouldWrite(location: Location): Boolean {
        if (lastWriteAt == 0L || lastLat.isNaN()) return true
        val elapsed = System.currentTimeMillis() - lastWriteAt
        val moved = FloatArray(1)
        Location.distanceBetween(lastLat, lastLng, location.latitude, location.longitude, moved)
        if (elapsed < 3000 && moved[0] < 10f) return false
        if (moved[0] >= 10f) return true
        val moving = location.hasSpeed() && location.speed >= 1f
        return moving && elapsed >= 3000
    }

    companion object {
        private const val TAG = "DriverPresence"
        const val FRESH_MS = 15_000L

        fun isFresh(location: Location, now: Long = System.currentTimeMillis()): Boolean {
            val measured = if (location.elapsedRealtimeNanos > 0L) {
                android.os.SystemClock.elapsedRealtime() - location.elapsedRealtimeNanos / 1_000_000L
            } else {
                now - location.time
            }
            return measured in 0..FRESH_MS
        }

        fun geohash(latitude: Double, longitude: Double, precision: Int = 6): String {
            val base32 = "0123456789bcdefghjkmnpqrstuvwxyz"
            var latMin = -90.0
            var latMax = 90.0
            var lngMin = -180.0
            var lngMax = 180.0
            val buffer = StringBuilder()
            var bit = 0
            var ch = 0
            var isLng = true
            while (buffer.length < precision) {
                if (isLng) {
                    val mid = (lngMin + lngMax) / 2
                    if (longitude >= mid) {
                        ch = (ch shl 1) + 1
                        lngMin = mid
                    } else {
                        ch = ch shl 1
                        lngMax = mid
                    }
                } else {
                    val mid = (latMin + latMax) / 2
                    if (latitude >= mid) {
                        ch = (ch shl 1) + 1
                        latMin = mid
                    } else {
                        ch = ch shl 1
                        latMax = mid
                    }
                }
                isLng = !isLng
                bit += 1
                if (bit == 5) {
                    buffer.append(base32[ch])
                    bit = 0
                    ch = 0
                }
            }
            return buffer.toString()
        }
    }
}
