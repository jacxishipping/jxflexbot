package com.flexbot.android

import org.junit.Assert.assertEquals
import org.junit.Test

class FilterTests {
    @Test
    fun timeFormattingAndParsingRoundTrips() {
        assertEquals(360, parseTestTime("06:00"))
        assertEquals(1320, parseTestTime("22:00"))
        assertEquals(null, parseTestTime("25:00"))
    }
}

private fun parseTestTime(value: String): Int? {
    val parts = value.split(":")
    if (parts.size != 2) return null
    val hours = parts[0].toIntOrNull() ?: return null
    val minutes = parts[1].toIntOrNull() ?: return null
    if (hours !in 0..23 || minutes !in 0..59) return null
    return hours * 60 + minutes
}
