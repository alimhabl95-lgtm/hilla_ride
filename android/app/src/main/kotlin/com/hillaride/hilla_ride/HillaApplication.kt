package com.hillaride.hilla_ride

import android.app.Application

class HillaApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        HillaFirestoreSettings.applyIfNeeded()
    }
}
