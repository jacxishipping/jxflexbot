package com.flexbot.android.data

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

@Serializable
data class AccountSession(
    val refreshToken: String,
    val accessToken: String,
    val cookieHeader: String = "",
    val instanceId: String,
    val connectedAt: String = Instant.now().toString()
)

@Serializable
data class BlockFilters(
    val minPay: Double = 70.0,
    val minDurationMinutes: Int = 180,
    val startMinutes: Int = 360,
    val endMinutes: Int = 1320,
    val warehouseIDs: List<String> = emptyList()
)

@Serializable
data class Warehouse(
    val id: String,
    val name: String,
    val isSample: Boolean = false
)

@Serializable
data class CloudTelegramConfig(
    val botToken: String,
    val chatID: String
)

@Serializable
data class CloudWorkerPairRequest(
    val token: String,
    val session: AccountSession,
    val filters: BlockFilters,
    val warehouses: List<Warehouse>,
    val telegram: CloudTelegramConfig? = null,
    val telegramOffset: Int = 0,
    val timezoneOffsetMinutes: Int,
    val intervalSeconds: Int = 2
)

@Serializable
data class CloudWorkerStatus(
    val paired: Boolean = false,
    val state: String = "idle",
    val message: String? = null,
    val isPaused: Boolean = false,
    val isScanning: Boolean = false,
    val heartbeatAt: String? = null,
    val lastScanAt: String? = null,
    val scansToday: Int = 0,
    val offersSeenToday: Int = 0,
    val matchesToday: Int = 0,
    val securedToday: Int = 0,
    val intervalSeconds: Int = 2,
    val hasSession: Boolean = false
)

fun currentTimezoneOffsetMinutes(): Int =
    ZoneId.systemDefault().rules.getOffset(Instant.now()).totalSeconds / 60
