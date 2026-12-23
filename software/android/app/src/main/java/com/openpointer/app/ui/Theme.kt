package com.openpointer.app.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

object Theme {
    val accent = Color(0xFF62A8F0)
    val connected = Color(0xFF57DB94)
    val warning = Color(0xFFFFC247)
    val mic = Color(0xFFFF616B)

    @Composable fun background() = if (isSystemInDarkTheme()) Color.Black else Color(0xFFF7F8FB)
    @Composable fun text() = if (isSystemInDarkTheme()) Color.White else Color(0xFF111111)
    @Composable fun secondary() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.55f) else Color(0xFF5C6570)
    @Composable fun surfaceRaised() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.14f) else Color.Black.copy(alpha = 0.08f)
    @Composable fun hairline() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.12f)
    @Composable fun highlight() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.20f) else Color.Black.copy(alpha = 0.14f)
    @Composable fun row() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.08f) else Color.Black.copy(alpha = 0.06f)
    @Composable fun wash() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.06f) else Color.Black.copy(alpha = 0.04f)
    @Composable fun meterTrack() = if (isSystemInDarkTheme()) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.10f)
    @Composable fun shadow() = if (isSystemInDarkTheme()) Color.Black.copy(alpha = 0.55f) else Color.Black.copy(alpha = 0.16f)
    /// Opaque enough for camera overlays, where a faint wash leaves the text unreadable.
    @Composable fun scanPlate() = if (isSystemInDarkTheme()) Color.Black.copy(alpha = 0.78f) else Color.White.copy(alpha = 0.92f)
}

object ThemeFont {
    val rounded = FontFamily.SansSerif
    fun display(size: Int) = androidx.compose.ui.text.TextStyle(
        fontFamily = rounded,
        fontWeight = FontWeight.SemiBold,
        fontSize = size.sp,
    )
    fun body(size: Int) = androidx.compose.ui.text.TextStyle(
        fontFamily = rounded,
        fontWeight = FontWeight.Medium,
        fontSize = size.sp,
    )
}
