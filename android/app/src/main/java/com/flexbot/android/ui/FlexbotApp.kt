package com.flexbot.android.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.flexbot.android.FlexbotViewModel

@Composable
fun FlexbotApp(model: FlexbotViewModel) {
    if (model.isSigningIn) {
        AmazonSignInScreen(
            onComplete = model::completeAmazonSignIn,
            onError = model::reportSignInError,
            onClose = model::cancelAmazonSignIn
        )
        return
    }

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 18.dp, vertical = 28.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        item {
            Text(
                "Flexbot",
                style = MaterialTheme.typography.headlineLarge,
                fontWeight = FontWeight.Bold
            )
            Text(
                "Amazon Flex authentication and cloud-worker control",
                color = MaterialTheme.colorScheme.onSurface.copy(alpha = .68f)
            )
        }

        if (model.errorMessage != null) item { Notice(model.errorMessage!!, isError = true) }
        if (model.feedback != null) item { Notice(model.feedback!!) }

        item {
            AccountCard(model)
        }
        item {
            FilterCard(model)
        }
        item {
            WorkerCard(model)
        }
    }
}

@Composable
private fun AccountCard(model: FlexbotViewModel) {
    Panel("Amazon Flex", if (model.isConnected) "Connected" else "Not connected") {
        if (model.isConnected) {
            Text("Secure session stored on this device.")
            Text("${model.warehouses.size} warehouses available.")
            Spacer(Modifier.height(12.dp))
            OutlinedButton(onClick = model::disconnectAmazon) {
                Text("Disconnect Amazon Flex")
            }
        } else {
            Text("Sign in on Amazon's own page. Flexbot stores the resulting session, not your Amazon password.")
            Spacer(Modifier.height(12.dp))
            Button(
                onClick = model::showAmazonSignIn,
                enabled = !model.isBusy,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text("Connect Amazon Flex")
            }
        }
    }
}

@Composable
private fun FilterCard(model: FlexbotViewModel) {
    var minPay by remember(model.filters) { mutableStateOf(model.filters.minPay.toString()) }
    var duration by remember(model.filters) { mutableStateOf(model.filters.minDurationMinutes.toString()) }
    var start by remember(model.filters) { mutableStateOf(formatTime(model.filters.startMinutes)) }
    var end by remember(model.filters) { mutableStateOf(formatTime(model.filters.endMinutes)) }

    Panel("Hunting filters", "${model.filters.minPay}+ · ${model.filters.minDurationMinutes} min") {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedTextField(
                value = minPay,
                onValueChange = { minPay = it },
                label = { Text("Minimum pay") },
                modifier = Modifier.weight(1f)
            )
            OutlinedTextField(
                value = duration,
                onValueChange = { duration = it },
                label = { Text("Minutes") },
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedTextField(
                value = start,
                onValueChange = { start = it },
                label = { Text("Start 06:00") },
                modifier = Modifier.weight(1f)
            )
            OutlinedTextField(
                value = end,
                onValueChange = { end = it },
                label = { Text("End 22:00") },
                modifier = Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(12.dp))
        Button(
            onClick = {
                model.updateFilters(
                    minPay.toDoubleOrNull() ?: model.filters.minPay,
                    duration.toIntOrNull() ?: model.filters.minDurationMinutes,
                    parseTime(start) ?: model.filters.startMinutes,
                    parseTime(end) ?: model.filters.endMinutes
                )
            },
            modifier = Modifier.fillMaxWidth()
        ) { Text("Save filters") }
    }
}

@Composable
private fun WorkerCard(model: FlexbotViewModel) {
    val context = LocalContext.current
    Panel("Cloud worker", model.workerStatus?.state?.replace('_', ' ') ?: "Not paired") {
        OutlinedTextField(
            value = model.workerUrl,
            onValueChange = model::updateWorkerUrl,
            label = { Text("https://worker.example.com") },
            modifier = Modifier.fillMaxWidth(),
            singleLine = true
        )
        Spacer(Modifier.height(12.dp))

        if (model.workerToken.isNotBlank()) {
            Text("Web dashboard pairing token", fontWeight = FontWeight.Bold)
            Text(model.workerToken, style = MaterialTheme.typography.bodySmall)
            Spacer(Modifier.height(8.dp))
            OutlinedButton(onClick = { copyText(context, model.workerToken) }) {
                Text("Copy token")
            }
            HorizontalDivider(Modifier.padding(vertical = 14.dp))
        }

        if (model.isWorkerPaired) {
            Text(
                "Scans ${model.workerStatus?.scansToday ?: 0} · " +
                    "Offers ${model.workerStatus?.offersSeenToday ?: 0} · " +
                    "Secured ${model.workerStatus?.securedToday ?: 0}"
            )
            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = if (model.workerStatus?.isPaused == true) model::resumeWorker else model::pauseWorker) {
                    Text(if (model.workerStatus?.isPaused == true) "Resume" else "Pause")
                }
                OutlinedButton(onClick = model::refreshWorker) { Text("Refresh") }
                OutlinedButton(onClick = model::disconnectWorker) { Text("Disconnect") }
            }
        } else {
            Button(
                onClick = model::pairWorker,
                enabled = model.isConnected && !model.isBusy,
                modifier = Modifier.fillMaxWidth()
            ) { Text("Connect worker") }
        }
    }
}

@Composable
private fun Panel(title: String, status: String, content: @Composable () -> Unit) {
    Card(
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(Modifier.padding(20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Spacer(Modifier.weight(1f))
                Text(status, color = MaterialTheme.colorScheme.primary)
            }
            Spacer(Modifier.height(12.dp))
            content()
        }
    }
}

@Composable
private fun Notice(message: String, isError: Boolean = false) {
    Card(
        colors = CardDefaults.cardColors(
            containerColor = if (isError) MaterialTheme.colorScheme.error.copy(alpha = .14f)
            else MaterialTheme.colorScheme.secondary.copy(alpha = .12f)
        ),
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(message, modifier = Modifier.padding(14.dp))
    }
}

private fun formatTime(minutes: Int): String =
    "%02d:%02d".format(minutes / 60, minutes % 60)

private fun parseTime(value: String): Int? {
    val parts = value.split(":")
    if (parts.size != 2) return null
    val hours = parts[0].toIntOrNull() ?: return null
    val minutes = parts[1].toIntOrNull() ?: return null
    if (hours !in 0..23 || minutes !in 0..59) return null
    return hours * 60 + minutes
}

private fun copyText(context: Context, value: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(ClipData.newPlainText("Flexbot worker token", value))
}
