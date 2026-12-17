package com.hillaride.hilla_ride

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Accept and reject from the overlay without waiting for Flutter to resume.
 * The Cloud Function transaction remains the only acceptance.
 */
object RideOfferActions {
    data class Result(
        val ok: Boolean,
        val unavailable: Boolean,
        val message: String,
    )

    fun call(context: Context, name: String, rideId: String, onResult: (Result) -> Unit) {
        val app = context.applicationContext
        if (!rideId.matches(Regex("^[A-Za-z0-9_\\-]{1,128}$"))) {
            onResult(Result(false, false, "تعذر تنفيذ الطلب"))
            return
        }
        if (!name.matches(Regex("^[A-Za-z]{1,40}$"))) {
            onResult(Result(false, false, "تعذر تنفيذ الطلب"))
            return
        }
        RideAlertDiagnostics.event(app, "action_tapped", "$name rideId=$rideId")
        val auth = FirebaseAuth.getInstance()
        val existing = auth.currentUser
        if (existing != null) {
            send(app, existing.getIdToken(false), name, rideId, onResult)
            return
        }
        val main = Handler(Looper.getMainLooper())
        var finished = false
        val holder = arrayOfNulls<FirebaseAuth.AuthStateListener>(1)
        val listener = FirebaseAuth.AuthStateListener { updated ->
            val user = updated.currentUser ?: return@AuthStateListener
            if (finished) return@AuthStateListener
            finished = true
            holder[0]?.let { auth.removeAuthStateListener(it) }
            send(app, user.getIdToken(false), name, rideId, onResult)
        }
        holder[0] = listener
        auth.addAuthStateListener(listener)
        main.postDelayed({
            if (finished) return@postDelayed
            finished = true
            auth.removeAuthStateListener(listener)
            val user = auth.currentUser
            if (user == null) {
                RideAlertDiagnostics.event(app, "action_auth_missing", name)
                onResult(Result(false, false, "يلزم تسجيل الدخول لإكمال الطلب"))
            } else {
                send(app, user.getIdToken(false), name, rideId, onResult)
            }
        }, 4000)
    }

    private fun send(
        app: Context,
        tokenTask: com.google.android.gms.tasks.Task<com.google.firebase.auth.GetTokenResult>,
        name: String,
        rideId: String,
        onResult: (Result) -> Unit,
    ) {
        tokenTask.addOnSuccessListener { tokenResult ->
            val token = tokenResult.token
            if (token.isNullOrBlank()) {
                RideAlertDiagnostics.event(app, "action_auth_missing", name)
                onResult(Result(false, false, "يلزم تسجيل الدخول لإكمال الطلب"))
                return@addOnSuccessListener
            }
            Thread {
                val result = post(app, name, rideId, token)
                Handler(Looper.getMainLooper()).post { onResult(result) }
            }.start()
        }.addOnFailureListener { error ->
            RideAlertDiagnostics.event(app, "action_auth_error", error.javaClass.simpleName)
            onResult(Result(false, false, "يلزم تسجيل الدخول لإكمال الطلب"))
        }
    }

    private fun post(app: Context, name: String, rideId: String, token: String): Result {
        val projectId = FirebaseApp.getInstance().options.projectId ?: ""
        if (projectId.isBlank() || projectId.contains(".")) {
            return Result(false, false, "تعذر تنفيذ الطلب")
        }
        val url = URL("https://us-central1-$projectId.cloudfunctions.net/$name")
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 20_000
            readTimeout = 20_000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("Authorization", "Bearer $token")
        }
        return try {
            val body = """{"data":{"rideId":"$rideId"}}"""
            connection.outputStream.use { it.write(body.toByteArray()) }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val raw = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            val parsed = parse(status, raw)
            RideAlertDiagnostics.event(
                app,
                "action_response",
                "$name rideId=$rideId http=$status ok=${parsed.ok} unavailable=${parsed.unavailable} message=${parsed.message}",
            )
            parsed
        } catch (error: Exception) {
            RideAlertDiagnostics.event(app, "action_exception", error.javaClass.simpleName)
            Result(false, false, "تعذر الاتصال. تحقق من الشبكة وحاول مرة أخرى")
        } finally {
            connection.disconnect()
        }
    }

    private fun parse(status: Int, raw: String): Result {
        val json = try {
            if (raw.isBlank()) JSONObject() else JSONObject(raw)
        } catch (_: Exception) {
            JSONObject()
        }
        if (status in 200..299 && !json.has("error")) {
            return Result(true, false, "")
        }
        val error = json.optJSONObject("error")
        val message = error?.optString("message").orEmpty().ifBlank { json.optString("message") }
        val code = message.lowercase()
        val unavailable = listOf(
            "ride_unavailable",
            "ride_not_found",
            "ride_taken",
            "not-found",
            "not_found",
        ).any { code.contains(it) }
        val arabic = when {
            unavailable -> "لم يعد هذا الطلب متاحاً"
            code.contains("driver_busy") -> "لديك رحلة نشطة بالفعل"
            code.contains("wallet") -> "المحفظة لا تسمح بقبول الرحلة"
            code.contains("unauthenticated") || code.contains("sign in") -> "يلزم تسجيل الدخول لإكمال الطلب"
            code.contains("cancellation_restricted") -> "لا يمكن قبول الرحلة حالياً"
            message.isBlank() -> "تعذر تنفيذ الطلب"
            else -> "تعذر تنفيذ الطلب"
        }
        return Result(false, unavailable, arabic)
    }
}
