package com.hillaride.hilla_ride

import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

/**
 * Keeps Flutter's notification handling and adds an overlay when permitted.
 */
class HillaFirebaseMessagingService : FlutterFirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        if (message.data["type"] == "ride_matched") {
            RideOfferOverlay.show(this, message.data)
        }
        super.onMessageReceived(message)
    }
}
