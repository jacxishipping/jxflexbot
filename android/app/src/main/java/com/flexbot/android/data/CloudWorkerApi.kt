package com.flexbot.android.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.security.SecureRandom

class CloudWorkerApi {
    private val client = OkHttpClient()
    private val mediaType = "application/json".toMediaType()
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    suspend fun pair(
        baseUrl: String,
        token: String,
        session: AccountSession,
        filters: BlockFilters,
        warehouses: List<Warehouse>
    ): CloudWorkerStatus = request(
        baseUrl,
        "POST",
        "v1/pair",
        token.takeIf { false },
        CloudWorkerPairRequest(
            token = token,
            session = session,
            filters = filters,
            warehouses = warehouses,
            timezoneOffsetMinutes = currentTimezoneOffsetMinutes()
        )
    )

    suspend fun status(baseUrl: String, token: String): CloudWorkerStatus =
        request<CloudWorkerStatus?>(baseUrl, "GET", "v1/status", token, null)

    suspend fun pause(baseUrl: String, token: String): CloudWorkerStatus =
        request<CloudWorkerStatus?>(baseUrl, "POST", "v1/pause", token, null)

    suspend fun resume(baseUrl: String, token: String): CloudWorkerStatus =
        request<CloudWorkerStatus?>(baseUrl, "POST", "v1/resume", token, null)

    suspend fun disconnect(baseUrl: String, token: String): CloudWorkerStatus =
        request<CloudWorkerStatus?>(baseUrl, "DELETE", "v1/pair", token, null)

    fun newPairingToken(): String {
        val bytes = ByteArray(24)
        SecureRandom().nextBytes(bytes)
        return bytes.joinToString("") { "%02x".format(it) }
    }

    private suspend inline fun <reified Body : Any?> request(
        baseUrl: String,
        method: String,
        path: String,
        bearerToken: String?,
        body: Body
    ): CloudWorkerStatus = withContext(Dispatchers.IO) {
        val normalized = baseUrl.trim().trimEnd('/')
        require(normalized.startsWith("https://")) { "The worker URL must use HTTPS." }
        val builder = Request.Builder().url("$normalized/$path").header("Accept", "application/json")
        if (bearerToken != null) builder.header("Authorization", "Bearer $bearerToken")
        when (method) {
            "POST", "PUT" -> {
                val encoded = if (body == null) "{}" else json.encodeToString(body)
                builder.method(method, encoded.toRequestBody(mediaType))
                builder.header("Content-Type", "application/json")
            }
            else -> builder.method(method, null)
        }
        client.newCall(builder.build()).execute().use { response ->
            val content = response.body?.string().orEmpty()
            val envelope = runCatching { JSONObject(content) }.getOrDefault(JSONObject())
            if (!response.isSuccessful || !envelope.optBoolean("ok")) {
                error(envelope.optString("error").ifBlank { "Worker request failed (HTTP ${response.code})." })
            }
            json.decodeFromString<WorkerEnvelope>(content).status
                ?: error("The worker returned no status.")
        }
    }
}

@Serializable
private data class WorkerEnvelope(
    val ok: Boolean,
    val status: CloudWorkerStatus? = null,
    val error: String? = null
)
