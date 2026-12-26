package com.flexbot.android.data

import android.content.Context
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

class SecureStore(context: Context) {
    private val masterKey = MasterKey.Builder(context)
        .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
        .build()
    private val preferences = EncryptedSharedPreferences.create(
        context,
        "flexbot.secure",
        masterKey,
        EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
        EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
    )
    private val json = Json { ignoreUnknownKeys = true }

    fun loadSession(): AccountSession? =
        preferences.getString("amazon.session", null)?.let {
            runCatching { json.decodeFromString<AccountSession>(it) }.getOrNull()
        }

    fun saveSession(session: AccountSession) {
        preferences.edit().putString("amazon.session", json.encodeToString(session)).apply()
    }

    fun clearSession() {
        preferences.edit().remove("amazon.session").apply()
    }

    fun workerUrl(): String? = preferences.getString("worker.url", null)

    fun saveWorker(url: String, token: String) {
        preferences.edit()
            .putString("worker.url", url)
            .putString("worker.token", token)
            .apply()
    }

    fun workerToken(): String? = preferences.getString("worker.token", null)

    fun clearWorker() {
        preferences.edit().remove("worker.url").remove("worker.token").apply()
    }
}
