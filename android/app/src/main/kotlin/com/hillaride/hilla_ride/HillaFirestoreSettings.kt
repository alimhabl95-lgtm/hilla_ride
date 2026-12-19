package com.hillaride.hilla_ride

import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreSettings
import com.google.firebase.firestore.PersistentCacheSettings

/**
 * Applies Firestore cache settings once, before the first Firestore operation.
 * Later callers reuse that assignment and do not write settings again.
 */
object HillaFirestoreSettings {
    private val lock = Any()

    @Volatile
    private var applied = false

    @JvmStatic
    fun alreadyApplied(): Boolean = applied

    @JvmStatic
    fun applyIfNeeded() {
        synchronized(lock) {
            if (applied) return
            val settings = FirebaseFirestoreSettings.Builder()
                .setLocalCacheSettings(
                    PersistentCacheSettings.newBuilder()
                        .setSizeBytes(20L * 1024L * 1024L)
                        .build(),
                )
                .build()
            FirebaseFirestore.getInstance().firestoreSettings = settings
            applied = true
        }
    }
}
