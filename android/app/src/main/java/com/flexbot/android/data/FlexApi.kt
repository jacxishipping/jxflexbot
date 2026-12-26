package com.flexbot.android.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

class FlexApi {
    private val client = OkHttpClient()
    private val jsonMediaType = "application/json".toMediaType()

    suspend fun fetchWarehouses(session: AccountSession): List<Warehouse> = withContext(Dispatchers.IO) {
        val eligible = request("eligibleServiceAreas", "GET", session)
        val ids = JSONObject(eligible).getJSONArray("serviceAreaIds")
        val names = runCatching {
            JSONObject(request("getOfferFiltersOptions", "GET", session))
                .getJSONArray("serviceAreaPoolList")
        }.getOrElse { JSONArray() }
        val nameById = buildMap {
            for (index in 0 until names.length()) {
                val item = names.getJSONObject(index)
                put(item.getString("serviceAreaId"), item.optString("serviceAreaName"))
            }
        }
        buildList {
            for (index in 0 until ids.length()) {
                val id = ids.getString(index)
                add(Warehouse(id, nameById[id].orEmpty().ifBlank { "Warehouse ${id.take(6)}" }))
            }
        }.distinctBy(Warehouse::id)
    }

    private fun request(path: String, method: String, session: AccountSession, body: String? = null): String {
        val builder = Request.Builder()
            .url("https://flex-capacity-na.amazon.com/$path")
            .header("Accept", "application/json")
            .header("Content-Type", "application/json")
            .header("x-amz-access-token", session.accessToken)
            .header(
                "Authorization",
                "RABBIT3-HMAC-SHA256 SignedHeaders=x-amz-access-token;x-amz-date, " +
                    "Signature=b778357e794133e55c5c4d02a424dceeda48c20c88b607f1135c3a7e24c5b57d"
            )
            .header("X-Amz-Date", amzDate())
            .header("x-flex-instance-id", session.instanceId)
            .header("User-Agent", "Dalvik/2.1.0 (Linux; U; Android 10; Pixel 2 Build/OPM1.171019.021)")
        if (session.cookieHeader.isNotBlank()) builder.header("Cookie", session.cookieHeader)
        if (method == "POST") builder.post((body ?: "{}").toRequestBody(jsonMediaType)) else builder.get()

        client.newCall(builder.build()).execute().use { response ->
            val result = response.body?.string().orEmpty()
            if (response.code == 401 || response.code == 403) error("Amazon session expired.")
            if (response.code == 429) error("Amazon is rate limiting requests.")
            if (!response.isSuccessful) error("Amazon Flex request failed (HTTP ${response.code}).")
            return result
        }
    }

    private fun amzDate(): String = DateTimeFormatter
        .ofPattern("yyyyMMdd'T'HHmmss'Z'")
        .withZone(ZoneOffset.UTC)
        .format(Instant.now())
}
