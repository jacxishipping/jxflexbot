package com.flexbot.android

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.flexbot.android.data.AccountSession
import com.flexbot.android.data.AmazonAuthApi
import com.flexbot.android.data.BlockFilters
import com.flexbot.android.data.CloudWorkerApi
import com.flexbot.android.data.CloudWorkerStatus
import com.flexbot.android.data.FlexApi
import com.flexbot.android.data.SecureStore
import com.flexbot.android.data.Warehouse
import kotlinx.coroutines.launch

class FlexbotViewModel(application: Application) : AndroidViewModel(application) {
    private val store = SecureStore(application)
    private val flexApi = FlexApi()
    private val workerApi = CloudWorkerApi()

    var session by mutableStateOf(store.loadSession())
        private set
    var warehouses by mutableStateOf<List<Warehouse>>(emptyList())
        private set
    var filters by mutableStateOf(BlockFilters())
        private set
    var workerUrl by mutableStateOf(store.workerUrl().orEmpty())
        private set
    var workerStatus by mutableStateOf<CloudWorkerStatus?>(null)
        private set
    var workerToken by mutableStateOf(store.workerToken().orEmpty())
        private set
    var isSigningIn by mutableStateOf(false)
        private set
    var isBusy by mutableStateOf(false)
        private set
    var errorMessage by mutableStateOf<String?>(null)
        private set
    var feedback by mutableStateOf<String?>(null)
        private set

    val isConnected: Boolean get() = session != null
    val isWorkerPaired: Boolean get() = workerStatus?.paired == true

    init {
        if (session != null) {
            refreshWarehouses()
        }
        if (workerUrl.isNotBlank() && workerToken.isNotBlank()) {
            refreshWorker()
        }
    }

    fun completeAmazonSignIn(registrationToken: String, cookieHeader: String) {
        if (isBusy) return
        isBusy = true
        errorMessage = null
        viewModelScope.launch {
            try {
                val signedIn = AmazonAuthApi.completeSignIn(registrationToken, cookieHeader)
                store.saveSession(signedIn)
                session = signedIn
                warehouses = flexApi.fetchWarehouses(signedIn)
                filters = filters.copy(warehouseIDs = warehouses.map(Warehouse::id))
                feedback = "Amazon Flex connected."
                isSigningIn = false
            } catch (error: Throwable) {
                errorMessage = friendly(error)
                isSigningIn = true
            } finally {
                isBusy = false
            }
        }
    }

    fun disconnectAmazon() {
        store.clearSession()
        session = null
        warehouses = emptyList()
        feedback = "Amazon Flex disconnected."
    }

    fun showAmazonSignIn() {
        errorMessage = null
        isSigningIn = true
    }

    fun cancelAmazonSignIn() {
        isSigningIn = false
    }

    fun reportSignInError(message: String) {
        errorMessage = message
    }

    fun updateWorkerUrl(value: String) {
        workerUrl = value
    }

    fun updateFilters(minPay: Double, duration: Int, start: Int, end: Int) {
        filters = filters.copy(
            minPay = minPay.coerceAtLeast(0.0),
            minDurationMinutes = duration.coerceIn(60, 480),
            startMinutes = start.coerceIn(0, 1439),
            endMinutes = end.coerceIn(0, 1439)
        )
    }

    fun pairWorker() {
        val activeSession = session ?: run {
            fail("Connect Amazon Flex before pairing a worker.")
            return
        }
        val normalizedUrl = workerUrl.trim().trimEnd('/')
        if (!normalizedUrl.startsWith("https://")) {
            fail("Use the worker's public HTTPS address.")
            return
        }
        if (warehouses.isEmpty()) {
            fail("No Amazon Flex warehouses are available.")
            return
        }
        runWorkerTask {
            val token = workerApi.newPairingToken()
            workerStatus = workerApi.pair(normalizedUrl, token, activeSession, filters, warehouses)
            workerUrl = normalizedUrl
            workerToken = token
            store.saveWorker(normalizedUrl, token)
            feedback = "Worker paired. Use the pairing token in the Web console."
        }
    }

    fun pauseWorker() = runWorkerTask {
        workerStatus = workerApi.pause(requireWorkerUrl(), requireWorkerToken())
        feedback = "Worker paused."
    }

    fun resumeWorker() = runWorkerTask {
        workerStatus = workerApi.resume(requireWorkerUrl(), requireWorkerToken())
        feedback = "Worker resumed."
    }

    fun refreshWorker() = runWorkerTask {
        workerStatus = workerApi.status(requireWorkerUrl(), requireWorkerToken())
        feedback = "Worker status refreshed."
    }

    fun disconnectWorker() = runWorkerTask {
        workerApi.disconnect(requireWorkerUrl(), requireWorkerToken())
        workerStatus = null
        workerToken = ""
        store.clearWorker()
        feedback = "Worker disconnected and cleared."
    }

    private fun refreshWarehouses() {
        val activeSession = session ?: return
        viewModelScope.launch {
            try {
                warehouses = flexApi.fetchWarehouses(activeSession)
                filters = filters.copy(
                    warehouseIDs = if (filters.warehouseIDs.isEmpty()) warehouses.map(Warehouse::id) else filters.warehouseIDs
                )
            } catch (error: Throwable) {
                errorMessage = friendly(error)
            }
        }
    }

    private fun runWorkerTask(operation: suspend () -> Unit) {
        if (isBusy) return
        isBusy = true
        errorMessage = null
        viewModelScope.launch {
            try {
                operation()
            } catch (error: Throwable) {
                errorMessage = friendly(error)
            } finally {
                isBusy = false
            }
        }
    }

    private fun requireWorkerUrl(): String {
        return workerUrl.takeIf(String::isNotBlank) ?: error("Connect a worker first.")
    }

    private fun requireWorkerToken(): String {
        return workerToken.takeIf(String::isNotBlank) ?: error("The worker pairing token is missing.")
    }

    private fun fail(message: String) {
        errorMessage = message
    }

    private fun friendly(error: Throwable): String =
        error.message?.takeIf(String::isNotBlank) ?: "Something went wrong. Try again."
}
