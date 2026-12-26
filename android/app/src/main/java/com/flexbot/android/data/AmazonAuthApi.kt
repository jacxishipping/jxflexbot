package com.flexbot.android.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import java.time.Instant
import java.util.Locale

object AmazonAuthApi {
    private const val REGISTER_URL = "https://api.amazon.com/auth/register"
    private const val TOKEN_URL = "https://api.amazon.com/auth/token"
    private const val SIGN_IN_URL =
        "https://www.amazon.com/ap/signin?ie=UTF8&clientContext=134-9172090-0857541" +
            "&openid.pape.max_auth_age=0&use_global_authentication=false&accountStatusPolicy=P1" +
            "&openid.identity=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0%2Fidentifier_select" +
            "&use_audio_captcha=false&language=en_US&pageId=amzn_device_na" +
            "&arb=97b4a0fe-13b8-45fd-b405-ae94b0fec45b" +
            "&openid.return_to=https%3A%2F%2Fwww.amazon.com%2Fap%2Fmaplanding" +
            "&openid.assoc_handle=amzn_device_na&openid.oa2.response_type=token" +
            "&openid.mode=checkid_setup&openid.ns.pape=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0" +
            "&openid.ns.oa2=http%3A%2F%2Fwww.amazon.com%2Fap%2Fext%2Foauth%2F2" +
            "&openid.oa2.scope=device_auth_access" +
            "&openid.claimed_id=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0%2Fidentifier_select" +
            "&disableLoginPrepopulate=0&openid.oa2.client_id=device%3A32663430323338643639356262653236326265346136356131376439616135392341314d50534c4643374c3541464b" +
            "&openid.ns=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0"

    private val client = OkHttpClient()
    private val jsonMediaType = "application/json".toMediaType()

    fun signInUrl(): String = SIGN_IN_URL

    suspend fun completeSignIn(registrationToken: String, cookieHeader: String): AccountSession =
        withContext(Dispatchers.IO) {
            val deviceSerial = randomHex(16)
            val payload = JSONObject().apply {
                put("auth_data", JSONObject().put("access_token", registrationToken))
                put(
                    "cookies",
                    JSONObject()
                        .put("domain", ".amazon.com")
                        .put("website_cookies", JSONArray())
                )
                put(
                    "device_metadata",
                    JSONObject()
                        .put("android_id", randomHex(8))
                        .put("device_os_family", "android")
                        .put("device_serial", deviceSerial)
                        .put("device_type", "A1MPSLFC7L5AFK")
                        .put("mac_address", randomHex(32).uppercase(Locale.US))
                        .put("manufacturer", "LeMobile")
                        .put("model", "Le X522")
                        .put("os_version", "30")
                        .put("product", "Le X522")
                )
                put(
                    "registration_data",
                    JSONObject()
                        .put("app_name", "com.amazon.rabbit")
                        .put("app_version", "303338310")
                        .put("device_model", "Le X522")
                        .put("device_serial", deviceSerial)
                        .put("device_type", "A1MPSLFC7L5AFK")
                        .put("domain", "Device")
                        .put("os_version", "LeEco/Le2_NA/le_s2_na:6.0.1/IFXNAOP5801910272S/61:user/release-keys")
                        .put("software_version", "130050002")
                )
                put("requested_extensions", JSONArray().put("device_info").put("customer_info"))
                put(
                    "requested_token_type",
                    JSONArray()
                        .put("bearer")
                        .put("mac_dms")
                        .put("store_authentication_cookie")
                        .put("website_cookies")
                )
                put("user_context_map", JSONObject().put("frc", ""))
            }
            val request = Request.Builder()
                .url(REGISTER_URL)
                .post(payload.toString().toRequestBody(jsonMediaType))
                .header("Content-Type", "application/json")
                .header("x-amzn-identity-auth-domain", "api.amazon.com")
                .header("Accept", "*/*")
                .build()

            client.newCall(request).execute().use { response ->
                val body = response.body?.string().orEmpty()
                if (!response.isSuccessful) error(amazonError(body) ?: "Amazon sign-in failed (HTTP ${response.code}).")
                val result = JSONObject(body)
                    .optJSONObject("response")
                    ?.optJSONObject("success")
                    ?.optJSONObject("tokens")
                    ?.optJSONObject("bearer")
                    ?: error("Amazon returned an unexpected sign-in response.")
                AccountSession(
                    refreshToken = result.optString("refresh_token"),
                    accessToken = result.optString("access_token"),
                    cookieHeader = cookieHeader,
                    instanceId = deviceSerial,
                    connectedAt = Instant.now().toString()
                ).also {
                    require(it.refreshToken.isNotBlank() && it.accessToken.isNotBlank()) {
                        "Amazon did not return a usable Flex session."
                    }
                }
            }
        }

    suspend fun refresh(session: AccountSession): AccountSession = withContext(Dispatchers.IO) {
        val payload = JSONObject()
            .put("app_name", "com.amazon.rabbit")
            .put("app_version", "303338310")
            .put("source_token_type", "refresh_token")
            .put("source_token", session.refreshToken)
            .put("requested_token_type", "access_token")
        val request = Request.Builder()
            .url(TOKEN_URL)
            .post(payload.toString().toRequestBody(jsonMediaType))
            .header("Content-Type", "application/json")
            .header("x-amzn-identity-auth-domain", "api.amazon.com")
            .build()
        client.newCall(request).execute().use { response ->
            val body = response.body?.string().orEmpty()
            if (!response.isSuccessful) error("Amazon session expired. Reconnect your account.")
            val accessToken = JSONObject(body).optString("access_token")
            require(accessToken.isNotBlank()) { "Amazon returned an invalid refreshed session." }
            session.copy(accessToken = accessToken)
        }
    }

    private fun amazonError(body: String): String? =
        runCatching { JSONObject(body).optString("message").takeIf(String::isNotBlank) }.getOrNull()

    private fun randomHex(bytes: Int): String {
        val value = ByteArray(bytes)
        SecureRandom().nextBytes(value)
        return value.joinToString("") { "%02x".format(it) }
    }
}
