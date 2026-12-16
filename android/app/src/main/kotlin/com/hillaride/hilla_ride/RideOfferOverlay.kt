package com.hillaride.hilla_ride

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.provider.Settings
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.media.AudioAttributes
import android.net.Uri
import androidx.core.app.NotificationCompat

/**
 * Shows a ride offer over other apps only when the user granted overlay
 * permission. Otherwise the high-priority notification remains the fallback.
 */
object RideOfferOverlay {
    private var view: LinearLayout? = null

    fun canDraw(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(context)
        } else {
            true
        }
    }

    fun show(context: Context, data: Map<String, String>) {
        val app = context.applicationContext
        if (!canDraw(app)) {
            showFallbackNotification(app, data)
            return
        }
        val rideId = data["rideId"].orEmpty()
        if (rideId.isEmpty()) return
        val window = app.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        hide(app)

        val root = LinearLayout(app).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(36, 32, 36, 32)
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadius = 36f
            }
        }
        root.addView(TextView(app).apply {
            text = "طلب رحلة جديد"
            textSize = 18f
            setTextColor(Color.parseColor("#111827"))
        })
        root.addView(TextView(app).apply {
            text = data["fare"].orEmpty().ifBlank { data["title"].orEmpty() }
            textSize = 28f
            setTextColor(Color.parseColor("#166534"))
        })
        root.addView(TextView(app).apply {
            text = data["body"].orEmpty()
            textSize = 14f
            setTextColor(Color.parseColor("#374151"))
        })
        val actions = LinearLayout(app).apply { orientation = LinearLayout.HORIZONTAL }
        actions.addView(actionButton(app, "رفض", Color.parseColor("#DC2626")) {
            hide(app)
            openApp(app, rideId, "reject")
        })
        actions.addView(actionButton(app, "قبول الرحلة", Color.parseColor("#16A34A")) {
            hide(app)
            openApp(app, rideId, "accept")
        })
        root.addView(actions)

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
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        )
        params.gravity = Gravity.TOP
        try {
            window.addView(root, params)
            view = root
        } catch (_: Exception) {
            showFallbackNotification(app, data)
        }
    }

    fun hide(context: Context) {
        val current = view ?: return
        view = null
        try {
            val window = context.applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            window.removeView(current)
        } catch (_: Exception) {
        }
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
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("rideId", rideId)
            putExtra("overlayAction", action)
        }
        context.startActivity(intent)
    }

    private fun showFallbackNotification(context: Context, data: Map<String, String>) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "driver_ride_requests_v115_tone"
        val sound = Uri.parse("android.resource://${context.packageName}/raw/ride_request")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Driver ride requests",
                NotificationManager.IMPORTANCE_HIGH,
            )
            val audio = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            channel.setSound(sound, audio)
            channel.enableVibration(true)
            manager.createNotificationChannel(channel)
        }
        val rideId = data["rideId"].orEmpty()
        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("rideId", rideId)
            putExtra("overlayAction", "open")
        }
        val pending = PendingIntent.getActivity(
            context,
            74001,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(data["title"] ?: "طلب رحلة جديد")
            .setContentText(data["body"] ?: "طلب مشوار جديد")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setSound(sound)
            .setVibrate(longArrayOf(0, 400, 200, 400))
            .setContentIntent(pending)
            .setAutoCancel(true)
            .build()
        manager.notify(74001, notification)
    }
}
