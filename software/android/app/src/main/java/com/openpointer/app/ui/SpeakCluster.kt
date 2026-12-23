package com.openpointer.app.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardReturn
import androidx.compose.material.icons.filled.Apps
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.ZoomIn
import androidx.compose.material3.Icon
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.res.painterResource
import com.openpointer.app.R
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.openpointer.app.Haptics
import com.openpointer.app.input.VoiceController
import com.openpointer.app.layout.RailLayout
import com.openpointer.app.protocol.TextInsertMode
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

enum class ZoomMeterSide { Above, Leading, Trailing }

data class SpeakFollow(
    val symbolReplace: Boolean,
    val fingerWindow: Offset,
    val slotCenterWindow: Offset,
    val idleSide: Float,
)

object SpeakMetrics {
    val portraitIdle = RailLayout.cell - 8f
    const val heldScale = 3f
    val heldSide = portraitIdle * heldScale
    const val heldIcon = 18f * heldScale
}

private enum class BarButton { Insert, Replace, Zoom, Action }

@Composable
fun SpeakCluster(
    voice: VoiceController,
    haptics: Haptics,
    vertical: Boolean,
    showsSend: Boolean,
    showsHelpGuide: Boolean,
    zoomMeterSide: ZoomMeterSide,
    micOnLeading: Boolean,
    appSwitcherEnabled: Boolean,
    onZoom: (Boolean, Double) -> Unit,
    onSend: () -> Unit,
    onEnter: () -> Unit,
    onSpeakHold: (Boolean) -> Unit,
    onSpeakMode: (TextInsertMode) -> Unit,
    onFollowBegan: (SpeakFollow) -> Unit,
    onFollowMoved: (Offset) -> Unit,
    onFollowEnded: (onSettled: () -> Unit) -> Unit,
    onToggleAppSwitcher: () -> Unit,
    onIdleSide: (Float) -> Unit,
) {
    var held by remember { mutableStateOf<BarButton?>(null) }
    var enterHighlight by remember { mutableFloatStateOf(0f) }
    var enterFading by remember { mutableStateOf(false) }
    val enterShown by animateFloatAsState(
        enterHighlight,
        animationSpec = if (enterFading) tween(280) else snap(),
        label = "enter",
    )
    var actionPressSends by remember { mutableStateOf(false) }
    var actionArmed by remember { mutableStateOf(false) }
    var zoomTravel by remember { mutableFloatStateOf(0f) }
    var zoomBeganAt by remember { mutableStateOf(0L) }
    var zoomLastWindowY by remember { mutableStateOf<Float?>(null) }
    var zoomLastLocalY by remember { mutableStateOf<Float?>(null) }
    var zooming by remember { mutableStateOf(false) }
    var zoomAmount by remember { mutableFloatStateOf(0f) }
    var zoomLevel by remember { mutableFloatStateOf(0f) }
    var zoomSent by remember { mutableStateOf(false) }
    val slotCenters = remember { mutableMapOf<BarButton, Offset>() }
    val actionShowsSend = showsSend && !showsHelpGuide
    val buttons = listOf(BarButton.Insert, BarButton.Replace, BarButton.Zoom, BarButton.Action)

    val content: @Composable (BarButton) -> Unit = { button ->
        if (button == BarButton.Action && showsHelpGuide) {
            HelpSendButton(onSend = {
                haptics.tick()
                onSend()
            })
        }
        HoldButton(
            button = button,
            held = held == button,
            speaking = held == button && (button == BarButton.Insert || button == BarButton.Replace),
            actionShowsSend = actionShowsSend,
            enterHighlight = enterShown,
            zooming = zooming && button == BarButton.Zoom,
            zoomLevel = zoomLevel,
            zoomMeterSide = zoomMeterSide,
            vertical = vertical,
            micOnLeading = micOnLeading,
            onIdleSide = onIdleSide,
            onSlot = { slotCenters[button] = it },
            onBegan = { window, local, idle ->
                if (held != null) return@HoldButton
                held = button
                zoomTravel = 0f
                zoomBeganAt = 0L
                zoomLastWindowY = null
                zoomLastLocalY = null
                zooming = false
                zoomAmount = 0f
                zoomLevel = 0f
                zoomSent = false
                when (button) {
                    BarButton.Insert, BarButton.Replace -> {
                        haptics.tap()
                        onSpeakMode(if (button == BarButton.Replace) TextInsertMode.Replace else TextInsertMode.Type)
                        onSpeakHold(true)
                        voice.beginHold(append = button == BarButton.Insert)
                        val slot = slotCenters[button] ?: window
                        onFollowBegan(
                            SpeakFollow(
                                symbolReplace = button == BarButton.Replace,
                                fingerWindow = window,
                                slotCenterWindow = slot,
                                idleSide = idle,
                            ),
                        )
                    }
                    BarButton.Zoom -> {
                        zooming = true
                        zoomLevel = 0f
                        zoomBeganAt = System.currentTimeMillis()
                        zoomLastWindowY = window.y
                        haptics.ready()
                        val amount = 0.0
                        zoomSent = true
                        zoomAmount = 0f
                        onZoom(true, amount)
                    }
                    BarButton.Action -> {
                        actionPressSends = actionShowsSend
                        actionArmed = true
                        enterFading = false
                        enterHighlight = 1f
                        haptics.tick()
                    }
                }
            },
            onMoved = { window, local ->
                if (held != button) return@HoldButton
                if (button == BarButton.Insert || button == BarButton.Replace) {
                    onFollowMoved(window)
                    return@HoldButton
                }
                if (button != BarButton.Zoom || zoomBeganAt == 0L) return@HoldButton
                val previousWindow = zoomLastWindowY ?: window.y
                val previousLocal = zoomLastLocalY ?: local.y
                val windowDelta = window.y - previousWindow
                val localDelta = local.y - previousLocal
                zoomLastWindowY = window.y
                zoomLastLocalY = local.y
                val settling = System.currentTimeMillis() - zoomBeganAt < 160
                val disagreed = abs(windowDelta - localDelta) > 8f
                if (settling || disagreed) return@HoldButton
                val step = if (abs(windowDelta) < abs(localDelta)) windowDelta else localDelta
                val limited = step.coerceIn(-28f, 28f)
                zoomTravel += -limited
                val up = 48f + max(0f, zoomTravel - 36f)
                val amount = ((up - 48f) / 90f).coerceIn(0f, 1f)
                zoomLevel = amount
                if (!zoomSent || abs(amount - zoomAmount) >= 0.01f) {
                    zoomSent = true
                    zoomAmount = amount
                    onZoom(true, amount.toDouble())
                }
            },
            onEnded = {
                if (held != button) return@HoldButton
                val wasZooming = zooming
                zoomTravel = 0f
                zoomBeganAt = 0L
                zooming = false
                zoomAmount = 0f
                zoomLevel = 0f
                zoomSent = false
                if (wasZooming) {
                    held = null
                    onZoom(false, 0.0)
                    return@HoldButton
                }
                when (button) {
                    BarButton.Insert -> {
                        onSpeakHold(false)
                        voice.endHold(TextInsertMode.Type)
                        onFollowEnded { held = null }
                    }
                    BarButton.Replace -> {
                        onSpeakHold(false)
                        voice.endHold(TextInsertMode.Replace)
                        onFollowEnded { held = null }
                    }
                    BarButton.Zoom -> held = null
                    BarButton.Action -> {
                        held = null
                        if (!actionArmed) return@HoldButton
                        actionArmed = false
                        if (actionPressSends) {
                            enterFading = false
                            enterHighlight = 0f
                            onSend()
                        } else {
                            enterFading = true
                            enterHighlight = 0f
                            onEnter()
                        }
                    }
                }
            },
        )
    }

    if (vertical) {
        Column(
            Modifier.fillMaxSize().padding(4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            buttons.forEach { Box(Modifier.weight(1f).fillMaxSize()) { content(it) } }
            Box(Modifier.weight(1f).fillMaxSize()) { AppSwitcherButton(appSwitcherEnabled, onToggleAppSwitcher) }
        }
    } else {
        Row(
            Modifier.fillMaxSize().padding(4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            buttons.forEach { Box(Modifier.weight(1f).fillMaxSize()) { content(it) } }
            Box(Modifier.weight(1f).fillMaxSize()) { AppSwitcherButton(appSwitcherEnabled, onToggleAppSwitcher) }
        }
    }
}

@Composable
private fun HoldButton(
    button: BarButton,
    held: Boolean,
    speaking: Boolean,
    actionShowsSend: Boolean,
    enterHighlight: Float,
    zooming: Boolean,
    zoomLevel: Float,
    zoomMeterSide: ZoomMeterSide,
    vertical: Boolean,
    micOnLeading: Boolean,
    onIdleSide: (Float) -> Unit,
    onSlot: (Offset) -> Unit,
    onBegan: (Offset, Offset, Float) -> Unit,
    onMoved: (Offset, Offset) -> Unit,
    onEnded: () -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val idle = min(maxWidth.value, maxHeight.value).coerceAtLeast(1f)
        if (button == BarButton.Action) onIdleSide(idle)
        val fill = when {
            button == BarButton.Action && actionShowsSend && !held -> Theme.accent
            held && button != BarButton.Action -> if (button == BarButton.Zoom) Theme.accent.copy(alpha = 0.92f) else Theme.mic.copy(alpha = 0.92f)
            held && button == BarButton.Action -> Theme.accent.copy(alpha = 0.92f)
            button == BarButton.Action -> Theme.text()
            else -> Theme.surfaceRaised()
        }
        val stroke = when {
            button == BarButton.Action && (actionShowsSend || enterHighlight > 0.45f) -> Theme.accent
            held && button != BarButton.Action -> if (button == BarButton.Zoom) Theme.accent else Theme.mic
            else -> Theme.hairline()
        }
        val glyph = when {
            button == BarButton.Action && (actionShowsSend || held || enterHighlight > 0.45f) -> Color.Black
            button == BarButton.Action -> Theme.background()
            held && button == BarButton.Zoom -> Color.Black
            held -> Color.White
            else -> Theme.text()
        }
        Box(
            Modifier
                .size(idle.dp)
                .onGloballyPositioned { coords ->
                    val pos = coords.positionInWindow()
                    onSlot(Offset(pos.x + coords.size.width / 2f, pos.y + coords.size.height / 2f))
                }
                .clip(CircleShape)
                .background(if (speaking) Color.Transparent else fill)
                .border(if (button == BarButton.Action && actionShowsSend) 1.4.dp else 0.8.dp, if (speaking) Color.Transparent else stroke, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (!speaking) {
                when (button) {
                    BarButton.Action -> Icon(
                        if (actionShowsSend) Icons.Filled.ArrowUpward else Icons.AutoMirrored.Filled.KeyboardReturn,
                        contentDescription = if (actionShowsSend) "Send" else "Enter",
                        tint = glyph,
                        modifier = Modifier.size(18.dp),
                    )
                    BarButton.Zoom -> Icon(Icons.Filled.ZoomIn, contentDescription = "Zoom", tint = glyph, modifier = Modifier.size(18.dp))
                    else -> SpeakGlyph(struck = button == BarButton.Replace, color = glyph, size = 18f)
                }
            }
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { context -> SpeakHoldView(context) },
                update = { view ->
                    view.onBegan = { window, local -> onBegan(window, local, idle) }
                    view.onMoved = onMoved
                    view.onEnded = onEnded
                },
            )
        }
        if (zooming) {
            ZoomMeter(zoomLevel, zoomMeterSide)
        }
        if (button == BarButton.Insert || button == BarButton.Replace) {
            val mic = 13f
            val gap = 10f
            val micOffset = if (!vertical) {
                Modifier.offset(y = (idle / 2f + gap + mic / 2f).dp)
            } else {
                val dx = idle / 2f + gap + mic / 2f
                Modifier.offset(x = (if (micOnLeading) -dx else dx).dp)
            }
            Image(
                painter = painterResource(R.drawable.ic_mic),
                contentDescription = null,
                colorFilter = ColorFilter.tint(if (speaking) Theme.mic else Theme.secondary()),
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .width(15.dp)
                    .height(17.dp)
                    .then(micOffset),
            )
        }
    }
}

@Composable
private fun HelpSendButton(onSend: () -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val side = min(maxWidth.value, maxHeight.value).coerceAtLeast(1f)
        Box(
            Modifier
                .size(side.dp)
                .clip(CircleShape)
                .background(Theme.accent.copy(alpha = 0.92f))
                .border(1.4.dp, Theme.accent, CircleShape)
                .clickable(onClick = onSend),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.ArrowUpward, contentDescription = "Send", tint = Color.Black, modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
private fun AppSwitcherButton(enabled: Boolean, onClick: () -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize().alpha(if (enabled) 1f else 0.5f), contentAlignment = Alignment.Center) {
        val side = min(maxWidth.value, maxHeight.value).coerceAtLeast(1f)
        Box(
            Modifier
                .size(side.dp)
                .clip(CircleShape)
                .background(Theme.surfaceRaised())
                .border(0.8.dp, Theme.hairline(), CircleShape)
                .clickable(enabled = enabled, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.Apps, contentDescription = "Recent Apps", tint = Theme.text(), modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun SpeakGlyph(struck: Boolean, color: Color, size: Float) {
    val scale = size / 18f
    Box(contentAlignment = Alignment.Center) {
        Image(
            painter = painterResource(R.drawable.ic_textformat),
            contentDescription = null,
            colorFilter = ColorFilter.tint(color),
            contentScale = ContentScale.Fit,
            modifier = Modifier
                .width((26f * scale).dp)
                .height(size.dp),
        )
        if (struck) {
            Box(
                Modifier
                    .size(width = (size * 1.42f).dp, height = max(1.6f, size * 0.1f).dp)
                    .clip(RoundedCornerShape(50))
                    .background(color),
            )
        }
    }
}

@Composable
private fun ZoomMeter(amount: Float, side: ZoomMeterSide) {
    val offset = when (side) {
        ZoomMeterSide.Above -> Modifier.offset(y = (-(SpeakMetrics.portraitIdle / 2f + 56f)).dp)
        ZoomMeterSide.Leading -> Modifier.offset(x = (-(SpeakMetrics.portraitIdle / 2f + 12f)).dp)
        ZoomMeterSide.Trailing -> Modifier.offset(x = (SpeakMetrics.portraitIdle / 2f + 12f).dp)
    }
    Box(
        offset
            .size(width = 4.dp, height = 96.dp)
            .clip(RoundedCornerShape(50))
            .background(Theme.meterTrack())
            .border(0.8.dp, Theme.hairline(), RoundedCornerShape(50)),
        contentAlignment = Alignment.BottomCenter,
    ) {
        if (amount > 0.01f) {
            Box(
                Modifier
                    .size(width = 4.dp, height = max(4f, 96f * amount).dp)
                    .clip(RoundedCornerShape(50))
                    .background(Theme.accent),
            )
        }
    }
}

@Composable
fun SpeakFollowCircle(
    follow: SpeakFollow,
    lift: Float,
    canvasOrigin: Offset,
    density: Float,
) {
    val progress = lift.coerceIn(0f, 1f)
    val lifted = SpeakMetrics.heldSide * density
    val idle = follow.idleSide * density
    val side = idle + (lifted - idle) * progress
    val scale = side / lifted
    val slot = follow.slotCenterWindow - canvasOrigin
    val finger = follow.fingerWindow - canvasOrigin
    val center = Offset(
        slot.x + (finger.x - slot.x) * progress,
        slot.y + (finger.y - slot.y) * progress,
    )
    Box(
        Modifier
            .offset { IntOffset((center.x - lifted / 2f).roundToInt(), (center.y - lifted / 2f).roundToInt()) }
            .size(SpeakMetrics.heldSide.dp)
            .scale(max(scale, 0.01f))
            .clip(CircleShape)
            .background(Theme.mic.copy(alpha = 0.92f))
            .border(1.4.dp, Theme.mic, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        SpeakGlyph(struck = follow.symbolReplace, color = Color.White, size = SpeakMetrics.heldIcon)
    }
}

@Composable
fun rememberSpeakLift(target: Float): Float {
    val animated by animateFloatAsState(target, spring(dampingRatio = 0.86f, stiffness = 400f), label = "speakLift")
    return animated
}
