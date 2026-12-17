package com.hillaride.hilla_ride

import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

/**
 * Keeps Flutter's notification handling and adds an overlay when permitted.
 */
class HillaFirebaseMessagingService : FlutterFirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val type = message.data["type"].orEmpty()
        val rideId = message.data["rideId"].orEmpty()
        try {
            RideAlertDiagnostics.event(
                this,
                "fcm_received",
                "type=$type rideId=$rideId keys=${message.data.keys.sorted().joinToString(",")}",
            )
            RideAlertDiagnostics.event(this, "handler_invoked", "HillaFirebaseMessagingService")
            RideAlertDiagnostics.event(this, "device_state", RideAlertDiagnostics.deviceState(this))
            if (type == "ride_cancelled" || type == "ride_cancelled_driver") {
                RideOfferOverlay.dismiss(this, rideId)
            }
            if (type == "ride_matched" && rideId.isNotEmpty()) {
                RideOfferOverlay.show(this, message.data)
            }
        } catch (error: Exception) {
            RideAlertDiagnostics.event(this, "native_exception", error.toString())
        }
        super.onMessageReceived(message)
    }
}
