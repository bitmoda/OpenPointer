package com.openpointer.app.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

@Composable
fun ConnectingSplash(computerName: String?) {
    val detail = if (!computerName.isNullOrEmpty()) "Looking for $computerName" else "Looking for your computer"
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Theme.background())
            .padding(28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(Modifier.weight(1f))
        ConnectingSpinner()
        Spacer(Modifier.height(18.dp))
        Text("Connecting", style = ThemeFont.display(28), color = Theme.text())
        Spacer(Modifier.height(18.dp))
        Text(
            detail,
            style = ThemeFont.body(16),
            color = Theme.secondary(),
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.weight(1f))
    }
}

/**
 * iOS large ProgressView: 37 pt frame, 35 pt spinner, eight 5 pt capsules
 * from 5 pt to 17.5 pt, fading clockwise over one second.
 */
@Composable
private fun ConnectingSpinner() {
    val phase by rememberInfiniteTransition(label = "connecting").animateFloat(
        initialValue = 0f,
        targetValue = 8f,
        animationSpec = infiniteRepeatable(tween(1000, easing = LinearEasing), RepeatMode.Restart),
        label = "connectingPhase",
    )
    val color = SpinnerFill
    Canvas(Modifier.size(37.dp)) {
        val ticks = 8
        val active = phase.toInt() % ticks
        val tickWidth = 5.dp.toPx()
        val inner = 5.dp.toPx()
        val outer = 17.5.dp.toPx()
        val tickHeight = outer - inner
        for (i in 0 until ticks) {
            val age = (i - active + ticks) % ticks
            rotate(degrees = i * (360f / ticks), pivot = center) {
                drawRoundRect(
                    color = color.copy(alpha = spokeAlpha(age)),
                    topLeft = Offset(center.x - tickWidth / 2f, center.y - outer),
                    size = Size(tickWidth, tickHeight),
                    cornerRadius = CornerRadius(tickWidth / 2f, tickWidth / 2f),
                )
            }
        }
    }
}

/** Fill of the iOS large ProgressView after `.tint(Theme.accent)` on black. */
private val SpinnerFill = Color(0xFF598FC6)

/** Tick opacities measured from the iOS connecting splash, relative to the brightest spoke. */
private fun spokeAlpha(age: Int): Float {
    val native = floatArrayOf(69f, 69f, 69f, 69f, 88f, 125f, 161f, 198f)
    return native[age] / 198f
}
