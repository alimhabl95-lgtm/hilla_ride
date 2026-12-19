package com.hillaride.hilla_ride

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.app.NotificationCompat
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import java.util.ArrayDeque
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * One card per offer. The two-second tone is played once per ride from the
 * packaged wav. The notification is only the visible alert, so replacing its
 * text cannot cancel the tone or the vibration.
 */
object RideOfferOverlay {
    const val CHANNEL_ID = "driver_ride_requests_v221_alert"
    private const val FALLBACK_CHANNEL_ID = "driver_ride_requests_v221_tone"

    private val main = Handler(Looper.getMainLooper())
    private val offers = linkedMapOf<String, Offer>()
    private val countdowns = mutableMapOf<String, TextView>()
    private val sounded = mutableSetOf<String>()
    private val toneFinished = mutableSetOf<String>()
    private val soundQueue = ArrayDeque<String>()
    private var player: MediaPlayer? = null
    private var playingRideId: String? = null
    private var windowView: ScrollView? = null
    private var tickerPosted = false

    private data class Offer(
        val rideId: String,
        val fare: String,
        val pickup: String,
        val destination: String,
        val tripKm: String,
        val pickupDistance: String,
        val pickupKm: Double?,
        val expiresAtMs: Long,
        val busy: Boolean = false,
        val error: String = "",
    )

    fun canDraw(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(context)
        } else {
            true
        }
    }

    fun show(context: Context, data: Map<String, String>, alert: Boolean = true) {
        val app = context.applicationContext
        val rideId = data["rideId"].orEmpty()
        if (rideId.isEmpty()) return
        main.post {
            try {
                val previous = offers[rideId]
                var offer = offerFrom(data)
                if (previous != null) {
                    offer = offer.copy(
                        fare = offer.fare.ifBlank { previous.fare },
                        pickup = offer.pickup.ifBlank { previous.pickup },
                        destination = offer.destination.ifBlank { previous.destination },
                        tripKm = offer.tripKm.ifBlank { previous.tripKm },
                        pickupDistance = offer.pickupDistance.ifBlank { previous.pickupDistance },
                        pickupKm = offer.pickupKm ?: previous.pickupKm,
                        expiresAtMs = if (offer.expiresAtMs > 0L) offer.expiresAtMs else previous.expiresAtMs,
                        busy = previous.busy,
                        error = previous.error,
                    )
                }
                offers[rideId] = offer
                if (alert && !sounded.contains(rideId)) {
                    alert(app, offer)
                } else if (toneFinished.contains(rideId)) {
                    postNotification(app, offer)
                }
                render(app)
                enrich(app, rideId)
            } catch (error: Exception) {
                RideAlertDiagnostics.event(app, "native_exception", error.toString())
            }
        }
    }

    fun playDiagnosticTone(context: Context) {
        val app = context.applicationContext
        main.post {
            RideAlertDiagnostics.event(app, "diagnostic_tone", RideAlertDiagnostics.deviceState(app))
            soundQueue.add("diagnostic-${System.currentTimeMillis()}")
            if (player == null) playNext(app)
        }
    }

    fun dismiss(context: Context, rideId: String) {
        val app = context.applicationContext
        main.post {
            if (rideId.isEmpty()) {
                for (id in offers.keys.toList()) {
                    notificationManager(app).cancel(notificationId(id))
                    sounded.remove(id)
                }
                offers.clear()
            } else {
                offers.remove(rideId)
                sounded.remove(rideId)
                notificationManager(app).cancel(notificationId(rideId))
            }
            render(app)
        }
    }

    fun hide(context: Context) {
        dismiss(context, "")
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = notificationManager(context)
        // Drop older silent channels. A channel with no sound and no vibration
        // was treated as silent on some phones, so the tray entry never appeared.
        for (stale in listOf(
            "driver_ride_requests_v219_alert",
            "driver_ride_requests_v219_tone",
            "driver_ride_requests_v218_tone",
        )) {
            manager.deleteNotificationChannel(stale)
        }
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "تنبيهات طلبات الرحلات",
                NotificationManager.IMPORTANCE_HIGH,
            )
            // Tone stays on MediaPlayer so length stays exactly two seconds.
            channel.setSound(null, null)
            channel.enableVibration(true)
            channel.vibrationPattern = longArrayOf(0, 500, 200, 500, 200, 500)
            channel.enableLights(true)
            channel.lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            channel.setShowBadge(true)
            manager.createNotificationChannel(channel)
            RideAlertDiagnostics.event(context, "channel_created", RideAlertDiagnostics.channelState(context))
        } else {
            RideAlertDiagnostics.event(context, "channel_selected", RideAlertDiagnostics.channelState(context))
        }
    }

    private fun alert(app: Context, offer: Offer) {
        ensureChannel(app)
        sounded.add(offer.rideId)
        postNotification(app, offer)
        RideAlertDiagnostics.event(
            app,
            "notification_posted",
            "rideId=${offer.rideId} notificationId=${notificationId(offer.rideId)} ${RideAlertDiagnostics.deviceState(app)}",
        )
        soundQueue.add(offer.rideId)
        if (player == null) playNext(app)
    }

    private fun playNext(app: Context) {
        if (player != null) return
        val rideId = soundQueue.poll() ?: return
        playingRideId = rideId
        try {
            val audio = app.getSystemService(AudioManager::class.java)
            val alarmVolume = audio?.getStreamVolume(AudioManager.STREAM_ALARM) ?: 0
            val usage = if (alarmVolume > 0) {
                AudioAttributes.USAGE_ALARM
            } else {
                AudioAttributes.USAGE_NOTIFICATION
            }
            val created = MediaPlayer()
            player = created
            created.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(usage)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            created.setWakeMode(app, PowerManager.PARTIAL_WAKE_LOCK)
            created.setDataSource(
                app,
                Uri.parse("android.resource://${app.packageName}/${R.raw.ride_request}"),
            )
            created.setOnPreparedListener { ready ->
                val duration = ready.duration
                RideAlertDiagnostics.event(
                    app,
                    "playback_started",
                    "rideId=$rideId durationMs=$duration usage=$usage",
                )
                if (duration > 0 && (duration < 1500 || duration > 3000)) {
                    RideAlertDiagnostics.event(app, "playback_duration_unexpected", "durationMs=$duration")
                }
                vibrate(app, rideId)
                ready.start()
            }
            created.setOnCompletionListener {
                main.post { finishPlayback(app, rideId, "playback_completed") }
            }
            created.setOnErrorListener { _, what, extra ->
                RideAlertDiagnostics.event(app, "playback_error", "rideId=$rideId what=$what extra=$extra")
                main.post { finishPlayback(app, rideId, "playback_failed") }
                true
            }
            created.prepareAsync()
        } catch (error: Exception) {
            RideAlertDiagnostics.event(app, "playback_exception", "${error.javaClass.simpleName} rideId=$rideId")
            finishPlayback(app, rideId, "playback_failed")
        }
    }

    private fun finishPlayback(app: Context, rideId: String, event: String) {
        if (playingRideId != rideId && player == null) return
        playingRideId = null
        val current = player
        player = null
        try {
            current?.release()
        } catch (_: Exception) {
        }
        RideAlertDiagnostics.event(app, event, "rideId=$rideId")
        toneFinished.add(rideId)
        if (event == "playback_failed") {
            offers[rideId]?.let { postFallback(app, it) }
        } else {
            offers[rideId]?.let { postNotification(app, it) }
        }
        playNext(app)
    }

    private fun vibrate(app: Context, rideId: String) {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= 31) {
                app.getSystemService(VibratorManager::class.java).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                app.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val pattern = longArrayOf(0, 500, 200, 500, 200, 500)
            if (Build.VERSION.SDK_INT >= 26) {
                vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(pattern, -1)
            }
            RideAlertDiagnostics.event(app, "vibration_started", rideId)
        } catch (error: Exception) {
            RideAlertDiagnostics.event(app, "vibration_exception", error.javaClass.simpleName)
        }
    }

    private fun offerFrom(data: Map<String, String>): Offer {
        val expires = data["offerExpiresAt"]?.toLongOrNull() ?: 0L
        val rawFare = data["fare"].orEmpty()
        val fareNumber = rawFare.toIntOrNull()
        val fare = when {
            fareNumber != null && fareNumber > 0 -> "$fareNumber د.ع"
            rawFare.isNotBlank() -> rawFare
            else -> data["title"].orEmpty()
        }
        return Offer(
            rideId = data["rideId"].orEmpty(),
            fare = fare,
            pickup = data["pickup"].orEmpty(),
            destination = data["destination"].orEmpty(),
            tripKm = data["tripKm"].orEmpty(),
            pickupDistance = data["pickupDistance"].orEmpty(),
            pickupKm = data["pickupKm"]?.toDoubleOrNull(),
            expiresAtMs = expires,
        )
    }

    private fun enrich(app: Context, rideId: String) {
        HillaFirestoreSettings.applyIfNeeded()
        FirebaseFirestore.getInstance().collection("rides").document(rideId)
            .get()
            .addOnSuccessListener { snap ->
                if (!snap.exists()) return@addOnSuccessListener
                val fareValue = (snap.get("fareAmountIqd") as? Number)?.toInt()
                val pickup = snap.getString("pickupLabelAr")?.ifBlank { null }
                    ?: snap.getString("pickupLabel")
                val destination = snap.getString("destinationLabelAr")?.ifBlank { null }
                    ?: snap.getString("destinationLabel")
                val km = snap.get("distanceKm") as? Number
                val pickupLat = (snap.get("pickupLat") as? Number)?.toDouble()
                val pickupLng = (snap.get("pickupLng") as? Number)?.toDouble()
                val matchedAt = snap.getTimestamp("matchedAt")?.toDate()?.time ?: 0L
                val expires = if (matchedAt > 0L) matchedAt + 120_000L else 0L
                val uid = FirebaseAuth.getInstance().currentUser?.uid
                if (uid.isNullOrEmpty() || pickupLat == null || pickupLng == null) {
                    publishEnrichment(app, rideId, fareValue, pickup, destination, km, null, expires)
                    return@addOnSuccessListener
                }
                HillaFirestoreSettings.applyIfNeeded()
                FirebaseFirestore.getInstance().collection("drivers").document(uid)
                    .get()
                    .addOnSuccessListener { driver ->
                        val driverLat = (driver.get("latitude") as? Number)?.toDouble()
                        val driverLng = (driver.get("longitude") as? Number)?.toDouble()
                        val pickupKm = if (driverLat != null && driverLng != null) {
                            haversineKm(driverLat, driverLng, pickupLat, pickupLng)
                        } else {
                            null
                        }
                        publishEnrichment(
                            app, rideId, fareValue, pickup, destination, km, pickupKm, expires,
                        )
                    }
                    .addOnFailureListener {
                        publishEnrichment(app, rideId, fareValue, pickup, destination, km, null, expires)
                    }
            }
            .addOnFailureListener { error ->
                RideAlertDiagnostics.event(app, "enrich_failed", error.javaClass.simpleName)
            }
    }

    private fun publishEnrichment(
        app: Context,
        rideId: String,
        fareValue: Int?,
        pickup: String?,
        destination: String?,
        km: Number?,
        pickupKm: Double?,
        expiresAtMs: Long,
    ) {
        main.post {
            val current = offers[rideId] ?: return@post
            val updated = current.copy(
                fare = if (fareValue != null && fareValue > 0) "$fareValue د.ع" else current.fare,
                pickup = pickup?.takeIf { it.isNotBlank() } ?: current.pickup,
                destination = destination?.takeIf { it.isNotBlank() } ?: current.destination,
                tripKm = if (km != null && km.toDouble() > 0) {
                    String.format("%.1f كم", km.toDouble())
                } else {
                    current.tripKm
                },
                pickupDistance = when {
                    pickupKm == null -> current.pickupDistance
                    pickupKm >= 1.0 -> String.format("%.1f كم", pickupKm)
                    else -> "${(pickupKm * 1000).roundToInt()} م"
                },
                pickupKm = pickupKm ?: current.pickupKm,
                expiresAtMs = if (expiresAtMs > 0L) expiresAtMs else current.expiresAtMs,
            )
            offers[rideId] = updated
            if (toneFinished.contains(rideId)) postNotification(app, updated)
            render(app)
        }
    }

    private fun render(app: Context) {
        dropExpired(app)
        val window = app.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val existing = windowView
        if (offers.isEmpty() || !canDraw(app)) {
            if (existing != null) {
                windowView = null
                try {
                    window.removeView(existing)
                } catch (_: Exception) {
                }
            }
            tickerPosted = false
            if (!canDraw(app) && offers.isNotEmpty()) {
                RideAlertDiagnostics.event(app, "overlay_permission_missing", "offers=${offers.size}")
            }
            return
        }
        countdowns.clear()
        val scroll = ScrollView(app)
        val column = LinearLayout(app).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(24, 48, 24, 24)
        }
        val sorted = offers.values.sortedWith(
            compareBy<Offer> { it.pickupKm ?: Double.MAX_VALUE }
                .thenBy { it.expiresAtMs.takeIf { ms -> ms > 0L } ?: Long.MAX_VALUE },
        )
        for (offer in sorted) {
            column.addView(card(app, offer))
        }
        scroll.addView(column)
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED,
            PixelFormat.TRANSLUCENT,
        )
        params.gravity = Gravity.TOP
        try {
            if (existing != null) window.removeView(existing)
            window.addView(scroll, params)
            windowView = scroll
            RideAlertDiagnostics.event(app, "overlay_created", "offers=${offers.size}")
            scheduleTick(app)
        } catch (error: Exception) {
            windowView = null
            RideAlertDiagnostics.event(app, "overlay_exception", error.toString())
            for (offer in offers.values) postNotification(app, offer)
        }
    }

    private fun card(app: Context, offer: Offer): LinearLayout {
        val root = LinearLayout(app).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadius = 36f
            }
            val gap = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            gap.bottomMargin = 24
            layoutParams = gap
        }
        root.addView(TextView(app).apply {
            text = "طلب رحلة جديد"
            textSize = 18f
            setTextColor(Color.WHITE)
            setPadding(36, 28, 36, 28)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#111827"))
                cornerRadii = floatArrayOf(36f, 36f, 36f, 36f, 0f, 0f, 0f, 0f)
            }
        })
        val body = LinearLayout(app).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(36, 24, 36, 28)
        }
        body.addView(line(app, offer.fare.ifBlank { "طلب مشوار جديد" }, 28f, "#16A34A"))
        if (offer.pickup.isNotBlank()) body.addView(line(app, "الانطلاق: ${offer.pickup}", 15f, "#111827"))
        if (offer.destination.isNotBlank()) body.addView(line(app, "الوجهة: ${offer.destination}", 15f, "#111827"))
        if (offer.pickupDistance.isNotBlank()) {
            body.addView(line(app, "المسافة إلى الانطلاق: ${offer.pickupDistance}", 14f, "#374151"))
        }
        if (offer.tripKm.isNotBlank()) body.addView(line(app, "مسافة الرحلة: ${offer.tripKm}", 14f, "#374151"))
        val remaining = remainingSeconds(offer)
        if (remaining != null) {
            val countdown = line(app, "الوقت المتبقي: $remaining ث", 14f, "#374151")
            countdowns[offer.rideId] = countdown
            body.addView(countdown)
        }
        if (offer.error.isNotBlank()) {
            body.addView(line(app, offer.error, 15f, "#DC2626"))
        }
        if (offer.busy) {
            val waiting = actionButton(app, "جارٍ التأكيد...", Color.parseColor("#6B7280")) {}
            waiting.isEnabled = false
            waiting.layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            body.addView(waiting)
        } else {
            val actions = LinearLayout(app).apply { orientation = LinearLayout.HORIZONTAL }
            actions.addView(actionButton(app, "رفض", Color.parseColor("#DC2626")) {
                beginAction(app, offer.rideId, "rejectRide")
            })
            actions.addView(actionButton(app, "قبول الرحلة", Color.parseColor("#16A34A")) {
                beginAction(app, offer.rideId, "acceptRide")
            })
            body.addView(actions)
        }
        root.addView(body)
        return root
    }

    private fun beginAction(app: Context, rideId: String, name: String) {
        val current = offers[rideId] ?: return
        if (current.busy) return
        offers[rideId] = current.copy(busy = true, error = "")
        render(app)
        RideOfferActions.call(app, name, rideId) { result ->
            if (offers[rideId] == null && !result.ok) return@call
            if (result.ok && name == "acceptRide") {
                for (id in offers.keys.toList()) {
                    notificationManager(app).cancel(notificationId(id))
                }
                offers.clear()
                render(app)
                openApp(app, rideId, "accepted")
                return@call
            }
            if (result.ok && name == "rejectRide") {
                offers.remove(rideId)
                notificationManager(app).cancel(notificationId(rideId))
                render(app)
                return@call
            }
            if (result.unavailable) {
                offers.remove(rideId)
                notificationManager(app).cancel(notificationId(rideId))
                render(app)
                Toast.makeText(app, result.message, Toast.LENGTH_LONG).show()
                return@call
            }
            val latest = offers[rideId] ?: return@call
            offers[rideId] = latest.copy(
                busy = false,
                error = result.message.ifBlank { "تعذر تنفيذ الطلب" },
            )
            render(app)
        }
    }

    private fun line(app: Context, text: String, size: Float, color: String): TextView {
        return TextView(app).apply {
            this.text = text
            textSize = size
            setTextColor(Color.parseColor(color))
            setPadding(0, 6, 0, 6)
        }
    }

    private fun remainingSeconds(offer: Offer): Int? {
        if (offer.expiresAtMs <= 0L) return null
        val left = ((offer.expiresAtMs - System.currentTimeMillis()) / 1000L).toInt()
        return left.coerceAtLeast(0)
    }

    private fun dropExpired(app: Context) {
        val now = System.currentTimeMillis()
        val expired = offers.filterValues { it.expiresAtMs > 0L && it.expiresAtMs <= now }.keys.toList()
        expired.forEach {
            offers.remove(it)
            notificationManager(app).cancel(notificationId(it))
            RideAlertDiagnostics.event(app, "offer_expired", it)
        }
    }

    private fun scheduleTick(app: Context) {
        if (tickerPosted) return
        tickerPosted = true
        main.postDelayed({
            tickerPosted = false
            val before = offers.keys.toSet()
            dropExpired(app)
            if (offers.keys != before) {
                render(app)
                return@postDelayed
            }
            for ((id, view) in countdowns) {
                val offer = offers[id] ?: continue
                val left = remainingSeconds(offer) ?: continue
                view.text = "الوقت المتبقي: $left ث"
            }
            if (offers.isNotEmpty()) scheduleTick(app)
        }, 1000L)
    }

    private fun actionButton(
        context: Context,
        label: String,
        color: Int,
        onClick: () -> Unit,
    ): Button {
        return Button(context).apply {
            text = label
            setTextColor(Color.WHITE)
            setBackgroundColor(color)
            setOnClickListener { onClick() }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = 12
            }
        }
    }

    private fun openApp(context: Context, rideId: String, action: String) {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("rideId", rideId)
            putExtra("overlayAction", action)
        }
        context.startActivity(intent)
    }

    private fun postNotification(context: Context, offer: Offer) {
        ensureChannel(context)
        val manager = notificationManager(context)
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) {
            RideAlertDiagnostics.event(context, "notifications_disabled", offer.rideId)
        }
        val open = pendingActivity(context, offer.rideId, "open")
        val body = notificationText(offer)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("طلب رحلة جديد")
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setTicker("طلب رحلة جديد")
            .setContentIntent(open)
            .build()
        manager.notify(notificationId(offer.rideId), notification)
    }

    private fun postFallback(context: Context, offer: Offer) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = notificationManager(context)
            if (manager.getNotificationChannel(FALLBACK_CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    FALLBACK_CHANNEL_ID,
                    "نغمة طلب الرحلة",
                    NotificationManager.IMPORTANCE_HIGH,
                )
                val audio = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                channel.setSound(Uri.parse("android.resource://${context.packageName}/raw/ride_request"), audio)
                channel.enableVibration(true)
                channel.vibrationPattern = longArrayOf(0, 500, 200, 500, 200, 500)
                channel.lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                manager.createNotificationChannel(channel)
            }
        }
        val open = pendingActivity(context, offer.rideId, "open")
        val body = notificationText(offer)
        val notification = NotificationCompat.Builder(context, FALLBACK_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("طلب رحلة جديد")
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setContentIntent(open)
            .build()
        notificationManager(context).notify(notificationId(offer.rideId), notification)
        RideAlertDiagnostics.event(context, "fallback_notification", offer.rideId)
    }

    private fun notificationText(offer: Offer): String {
        return listOf(
            offer.fare,
            offer.pickup.takeIf { it.isNotBlank() }?.let { "من $it" },
            offer.destination.takeIf { it.isNotBlank() }?.let { "إلى $it" },
            offer.pickupDistance.takeIf { it.isNotBlank() }?.let { "يبعد $it" },
            remainingSeconds(offer)?.let { "$it ث" },
        ).filterNotNull().joinToString(" · ").ifBlank { "طلب مشوار جديد" }
    }

    private fun pendingActivity(context: Context, rideId: String, action: String): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("rideId", rideId)
            putExtra("overlayAction", action)
        }
        return PendingIntent.getActivity(
            context,
            notificationId(rideId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun notificationManager(context: Context): NotificationManager {
        return context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    }

    private fun notificationId(rideId: String): Int {
        val hash = rideId.hashCode() and 0x7fffffff
        return 50_000 + (hash % 10_000)
    }

    private fun haversineKm(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
        val earth = 6371.0
        val dLat = Math.toRadians(lat2 - lat1)
        val dLng = Math.toRadians(lng2 - lng1)
        val a = sin(dLat / 2).pow(2.0) +
            cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) * sin(dLng / 2).pow(2.0)
        return 2 * earth * asin(sqrt(a))
    }
}
