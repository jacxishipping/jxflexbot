package com.flexbot.android.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val colors = darkColorScheme(
    primary = Color(0xFFF5A623),
    onPrimary = Color(0xFF0A0E13),
    secondary = Color(0xFF63E6BE),
    background = Color(0xFF090D12),
    surface = Color(0xFF121A22),
    surfaceVariant = Color(0xFF19232D),
    onBackground = Color(0xFFF4F7FB),
    onSurface = Color(0xFFF4F7FB),
    error = Color(0xFFFF9E9E)
)

@Composable
fun FlexbotTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = colors, content = content)
}
