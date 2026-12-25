package com.openpointer.app.ui

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.exclude
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.KeyboardHide
import androidx.compose.material.icons.filled.Photo
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material.icons.outlined.BackHand
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.openpointer.app.AppModel
import com.openpointer.app.connection.ConnectionState
import com.openpointer.app.layout.RailID
import com.openpointer.app.layout.RailLayout
import com.openpointer.app.layout.RailRect
import com.openpointer.app.protocol.TextInsertMode
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@Composable
fun RemoteScreen(model: AppModel) {
    val density = LocalDensity.current.density
    val context = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    model.revision
    var speakSelecting by remember { mutableStateOf(false) }
    var speakHolding by remember { mutableStateOf(false) }
    var zoomHolding by remember { mutableStateOf(false) }
    var padClutch by remember { mutableStateOf(false) }
    var speakHasMode by remember { mutableStateOf(false) }
    var speakMode by remember { mutableStateOf(TextInsertMode.Type) }
    var showKeyboard by remember { mutableStateOf(false) }
    var showAppSwitcher by remember { mutableStateOf(false) }
    var switcherFade by remember { mutableFloatStateOf(0f) }
    var switcherTransitioning by remember { mutableStateOf(false) }
    var switcherTransitionID by remember { mutableIntStateOf(0) }
    var showPhotoMenu by remember { mutableStateOf(false) }
    var showHistoryMenu by remember { mutableStateOf(false) }
    var sendingPhoto by remember { mutableStateOf(false) }
    var railFrames by remember { mutableStateOf<Map<RailID, RailRect>>(emptyMap()) }
    var speakFollow by remember { mutableStateOf<SpeakFollow?>(null) }
    var speakLiftTarget by remember { mutableFloatStateOf(0f) }
    val speakLift = rememberSpeakLift(speakLiftTarget)
    var canvasWindow by remember { mutableStateOf(Offset.Zero) }
    var showControlLabels by remember { mutableStateOf(false) }
    var helpLabelOpacity by remember { mutableFloatStateOf(0f) }
    var helpLabelRevealID by remember { mutableIntStateOf(0) }
    var fingerSteering by remember { mutableStateOf(false) }
    var fingerGridShift by remember { mutableStateOf(Offset.Zero) }
    var fingerGridEpoch by remember { mutableIntStateOf(0) }
    var speakIdleSide by remember { mutableFloatStateOf(0f) }
    var previewContentBottom by remember { mutableFloatStateOf(0f) }
    var previewEditFrame by remember { mutableStateOf<RailRect?>(null) }
    var imeSeen by remember { mutableStateOf(false) }
    val keyboardFocus = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    var keyboardBuffer by remember { mutableStateOf("\u200B") }
    val helpLabelAlpha by animateFloatAsState(helpLabelOpacity, tween(200), label = "helpFade")

    val pickPhoto = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        sendingPhoto = true
        val bitmap = decodeBitmap(context, uri)
        if (bitmap != null) model.keyboard.sendPhoto(bitmap)
        sendingPhoto = false
    }
    val takePhoto = rememberLauncherForActivityResult(ActivityResultContracts.TakePicturePreview()) { bitmap ->
        if (bitmap == null) return@rememberLauncherForActivityResult
        sendingPhoto = true
        model.keyboard.sendPhoto(bitmap)
        sendingPhoto = false
    }

    Box(
        Modifier
            .fillMaxSize()
            .background(Theme.background()),
    ) {
    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.safeDrawing.exclude(WindowInsets.ime))
            .onGloballyPositioned { canvasWindow = it.positionInWindow() },
    ) {
        val landscape = maxWidth > maxHeight
        val canvasW = maxWidth.value
        val canvasH = maxHeight.value
        val densityNow = LocalDensity.current
        val imeBottom = WindowInsets.ime.getBottom(densityNow)
        val canvasBottom = canvasWindow.y + canvasH * density
        val overlapPx = max(0f, canvasBottom - (view.height - imeBottom))
        val imeDp = overlapPx / density
        val imeVisible = imeBottom > 0
        val keyboardHeight = if (imeDp > 1f) imeDp else if (showKeyboard) if (landscape) 210f else 320f else 0f
        LaunchedEffect(showKeyboard, imeVisible) {
            if (!showKeyboard) {
                imeSeen = false
            } else if (imeVisible) {
                imeSeen = true
            } else if (imeSeen) {
                showKeyboard = false
            }
        }
        BackHandler(enabled = showKeyboard) { showKeyboard = false }
        BackHandler(enabled = showAppSwitcher) { showAppSwitcher = false }
        BackHandler(enabled = showHistoryMenu) { showHistoryMenu = false }
        LaunchedEffect(canvasW, canvasH, landscape, model.settings.rightHanded) {
            railFrames = RailLayout.defaults(landscape, canvasW, canvasH, model.settings.rightHanded)
            model.airMouse.refreshInterfaceOrientation()
        }
        val remoteConnected = model.isConnected
        val speechPreviewEditable = model.voice.previewIsSent && !model.voice.isListening && !sendingPhoto
        val showsSpeechOverlay = model.voice.transcript.isNotEmpty() || sendingPhoto || speakHolding || model.voice.isHolding ||
            (speakHasMode && (model.voice.isListening || model.voice.statusText == "Transcribing…" || model.voice.statusText == "Sending…"))
        val hidesRecentApps = speechPreviewEditable || speakHolding || model.voice.isListening ||
            (speakHasMode && (model.voice.statusText == "Listening…" || model.voice.statusText == "Transcribing…" || model.voice.statusText == "Sending…"))
        val showsFocusCarousel = showAppSwitcher && remoteConnected && !hidesRecentApps
        val placed = displayedFrames(railFrames, canvasW, canvasH, landscape, keyboardHeight, showsFocusCarousel)
        val usingInsertOrReplace = speakHolding || speakFollow != null
        val hidesControlsForKeyboard = showKeyboard
        val hidesHelpButton = showsFocusCarousel || usingInsertOrReplace || hidesControlsForKeyboard || showHistoryMenu
        val showsHistoryButton = !hidesControlsForKeyboard && !showsFocusCarousel && !usingInsertOrReplace && !zoomHolding && !showHistoryMenu
        val showsRightClickButton = showsHistoryButton
        val showsCenteredHoldHint = remoteConnected && !sendingPhoto && !showsSpeechOverlay
        val showsSearchButton = showsCenteredHoldHint && !usingInsertOrReplace && !hidesControlsForKeyboard && !zoomHolding
        val shown = if (showControlLabels) {
            centerLandscapeBars(
                labelModeFrames(
                    placed,
                    canvasW,
                    canvasH,
                    landscape,
                    keyboardHeight,
                    speakIdleSide,
                    speakTitles(showsFocusCarousel, true, speechPreviewEditable),
                    densityNow.density,
                    densityNow.fontScale,
                    showsHistoryButton,
                    showsRightClickButton,
                    showsSearchButton,
                ),
                canvasW,
                canvasH,
                landscape,
                keyboardHeight,
                showsFocusCarousel,
            )
        } else {
            placed
        }
        val helpFrame = helpButtonFrame(canvasW, canvasH, landscape, shown)
        val speakTitleList = speakTitles(showsFocusCarousel, showControlLabels, speechPreviewEditable)
        val pairTitles = speakTitles(false, showControlLabels, speechPreviewEditable)
        val pairPlaced = if (showsFocusCarousel) {
            displayedFrames(railFrames, canvasW, canvasH, landscape, keyboardHeight, false)
        } else {
            placed
        }
        val pairFrames = if (showControlLabels) {
            centerLandscapeBars(
                labelModeFrames(
                    pairPlaced,
                    canvasW,
                    canvasH,
                    landscape,
                    keyboardHeight,
                    speakIdleSide,
                    pairTitles,
                    densityNow.density,
                    densityNow.fontScale,
                    showsHistoryButton,
                    showsRightClickButton,
                    showsSearchButton,
                ),
                canvasW,
                canvasH,
                landscape,
                keyboardHeight,
                false,
            )
        } else {
            pairPlaced
        }
        val searchSide = searchButtonSide(pairFrames, speakIdleSide, pairTitles)
        val searchAnchor = searchButtonFrame(pairFrames, canvasW, canvasH, landscape, searchSide, showControlLabels, pairTitles)
        val speakBar = pairFrames[RailID.Speak]
        val maxPairWidth = if (!landscape && speakBar != null && speakBar.width > speakBar.height && speakBar.width > 20f) {
            portraitPairLimit(speakBar, pairTitles, searchSide)
        } else {
            null
        }
        val paired = pairedSearchControls(
            canvasW,
            model.activeMachineName,
            model.settings.savedComputers.size > 1,
            searchAnchor,
            maxPairWidth,
            pairFrames,
            showControlLabels && !showsFocusCarousel,
            landscape,
            densityNow.density,
            densityNow.fontScale,
        )
        val searchFrame = if (showsSearchButton) paired.first else null
        val keyboardToggle = if (hidesControlsForKeyboard) keyboardToggleFrame(shown, canvasH, keyboardHeight) else null
        val screenCenter = screenCenter(canvasWindow, canvasW, canvasH, view.width, view.height, density)
        val showsHoldHint = showsHoldHint(
            showsCenteredHoldHint,
            showsSpeechOverlay,
            sendingPhoto,
            placed,
            canvasW,
            canvasH,
            landscape,
            keyboardHeight,
        )
        val hintPoint = holdHintPoint(
            screenCenter,
            placed,
            canvasW,
            canvasH,
            keyboardHeight,
            showsSpeechOverlay,
            previewContentBottom,
        )
        val switcherFrame = if (showsSearchButton) paired.second else null
        val historyFrame = if (showsHistoryButton) historyButtonFrame(shown, canvasW) else null
        val rightClickFrame = if (showsRightClickButton) rightClickButtonFrame(shown, canvasW, canvasH) else null
        val padCutouts = buildList {
            switcherFrame?.let(::add)
            if (!hidesHelpButton || showControlLabels) add(helpFrame)
            searchFrame?.let(::add)
            historyFrame?.let(::add)
            rightClickFrame?.let(::add)
            keyboardToggle?.let(::add)
            if (speechPreviewEditable) previewEditFrame?.let(::add)
        }
        val excluded = if (hidesControlsForKeyboard) padCutouts else shown.values.toList() + padCutouts

        FingerSteerGrid(fingerGridShift, fingerSteering)
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                TouchPadView(ctx).apply {
                    controller = model.touchMouse
                    haptics = model.haptics
                }
            },
            update = { view ->
                view.controller = model.touchMouse
                view.haptics = model.haptics
                view.zoomHolding = zoomHolding
                view.pointerLive = model.airMouse.isClutching
                view.ignoreTouches = speakHolding || speakFollow != null || zoomHolding
                view.excludedFrames = excluded
                view.onAirClutch = { engaged ->
                    padClutch = engaged
                    if (engaged) {
                        model.beginPointingHold()
                    } else if (zoomHolding) {
                        model.endPointingHold()
                        model.airMouse.setClutch(true)
                    } else {
                        model.airMouse.setMotionPaused(false)
                        model.endPointingHold()
                    }
                }
                view.onFingerSteering = { steering ->
                    model.airMouse.setMotionPaused(steering)
                    fingerGridEpoch += 1
                    val epoch = fingerGridEpoch
                    fingerSteering = steering
                    if (!steering) {
                        scope.launch {
                            delay(700)
                            if (epoch == fingerGridEpoch && !fingerSteering) fingerGridShift = Offset.Zero
                        }
                    }
                }
                view.onFingerShift = { dx, dy ->
                    fingerGridShift = Offset(fingerGridShift.x + dx * 0.58f, fingerGridShift.y + dy * 0.58f)
                }
            },
        )

        switcherFrame?.let { frame ->
            MachineSwitcher(
                model = model,
                frame = frame,
                density = density,
            )
        }

        if (showsHoldHint) {
            var hintSize by remember { mutableStateOf(IntSize.Zero) }
            Column(
                Modifier
                    .onGloballyPositioned { hintSize = it.size }
                    .offset {
                        IntOffset(
                            (hintPoint.x * density).roundToInt() - hintSize.width / 2,
                            (hintPoint.y * density).roundToInt() - hintSize.height / 2,
                        )
                    }
                    .alpha(if (showControlLabels) 0f else 1f),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Icon(Icons.Filled.TouchApp, contentDescription = null, tint = Theme.secondary(), modifier = Modifier.size(22.dp))
                Text(holdHintTitle(model), style = ThemeFont.body(15), color = Theme.secondary())
            }
        }

        val previewClear = previewSideClearance(placed, canvasW)
        val previewCenterX = screenCenter.x
        val previewHalf = min(previewCenterX - previewClear.first, canvasW - previewClear.second - previewCenterX)
        val previewWidth = max(72f, previewHalf * 2f)
        val previewTop = previewTopInset(canvasH, landscape, keyboardHeight)
        val previewBottom = previewBottomLimit(placed, canvasH, keyboardHeight)
        val previewMaxHeight = max(28f, previewBottom - previewTop)
        if (sendingPhoto || (showsSpeechOverlay && !speechPreviewEditable) || !remoteConnected) {
            Column(
                Modifier
                    .offset {
                        IntOffset(
                            ((previewCenterX - previewWidth / 2f) * density).roundToInt(),
                            (previewTop * density).roundToInt(),
                        )
                    }
                    .size(previewWidth.dp, previewMaxHeight.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                when {
                    sendingPhoto -> {
                        Icon(Icons.Filled.Photo, contentDescription = null, tint = Theme.secondary())
                        Text("Sending photo…", style = ThemeFont.body(15), color = Theme.secondary())
                    }
                    showsSpeechOverlay && !speechPreviewEditable -> SpeechPreview(
                        transcript = model.voice.transcript,
                        onTranscript = { model.voice.updateTranscript(it) },
                        isListening = model.voice.isListening || model.voice.isHolding,
                        mode = if (model.voice.previewIsSent) model.voice.previewMode else speakMode,
                        showsMode = speakHasMode || model.voice.previewIsSent,
                        isEditable = false,
                        maxHeight = previewTextHeight(placed, canvasW, canvasH, landscape, keyboardHeight, speakHasMode || model.voice.previewIsSent, false),
                        onSubmit = {},
                        modifier = Modifier.onGloballyPositioned { coords ->
                            previewContentBottom = (coords.positionInWindow().y + coords.size.height - canvasWindow.y) / density
                        },
                    )
                    !remoteConnected -> {
                        Text("Air Mouse", style = ThemeFont.display(26), color = Theme.text())
                        Text(idleHint(model.connection.state), style = ThemeFont.body(15), color = Theme.secondary())
                    }
                }
            }
        }
        if (speechPreviewEditable) {
            Column(
                Modifier
                    .offset {
                        IntOffset(
                            ((previewCenterX - previewWidth / 2f) * density).roundToInt(),
                            (previewTop * density).roundToInt(),
                        )
                    }
                    .size(previewWidth.dp, previewMaxHeight.dp)
                    .onGloballyPositioned { coords ->
                        val origin = coords.positionInWindow()
                        previewEditFrame = RailRect(
                            (origin.x - canvasWindow.x) / density,
                            (origin.y - canvasWindow.y) / density,
                            coords.size.width / density,
                            coords.size.height / density,
                        )
                        previewContentBottom = (origin.y + coords.size.height - canvasWindow.y) / density
                    },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                SpeechPreview(
                    transcript = model.voice.transcript,
                    onTranscript = { model.voice.updateTranscript(it) },
                    isListening = false,
                    mode = model.voice.previewMode,
                    showsMode = true,
                    isEditable = true,
                    maxHeight = previewTextHeight(placed, canvasW, canvasH, landscape, keyboardHeight, true, true),
                    onSubmit = {
                        if (model.voice.previewIsSent) {
                            if (model.voice.commitPreview()) {
                                speakHasMode = false
                                speakSelecting = false
                            }
                        } else {
                            model.keyboard.enter()
                        }
                    },
                )
                Spacer(Modifier.height(14.dp))
                Text(
                    "Clear",
                    style = ThemeFont.body(15),
                    color = Theme.text(),
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(Theme.surfaceRaised())
                        .border(0.8.dp, Theme.hairline(), RoundedCornerShape(50))
                        .clickable {
                            speakHasMode = false
                            speakSelecting = false
                            model.voice.dismissSentPreview()
                            previewEditFrame = null
                            previewContentBottom = 0f
                            model.haptics.tick()
                        }
                        .padding(horizontal = 18.dp, vertical = 8.dp),
                )
            }
        }

        shown[RailID.Speak]?.let { frame ->
            Box(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp, frame.height.dp)
                    .alpha(if (hidesControlsForKeyboard) 0f else 1f)
                    .background(Theme.background()),
            ) {
                Box(
                    Modifier
                        .fillMaxSize()
                        .alpha(if (showsFocusCarousel) 0f else 1f - switcherFade),
                ) {
                    if (!showsFocusCarousel) SpeakCluster(
                        voice = model.voice,
                        haptics = model.haptics,
                        vertical = landscape,
                        showsSend = speechPreviewEditable,
                        showsHelpGuide = showControlLabels && !showsFocusCarousel,
                        zoomMeterSide = if (!landscape) ZoomMeterSide.Above else if (model.settings.rightHanded) ZoomMeterSide.Leading else ZoomMeterSide.Trailing,
                        micOnLeading = landscape && frame.midX < canvasW / 2f,
                        appSwitcherEnabled = remoteConnected,
                        onZoom = { on, amount ->
                            zoomHolding = on
                            model.connection.sendZoom(on, amount)
                            if (on) {
                                model.airMouse.setMotionPaused(false)
                                model.airMouse.setClutch(true)
                            } else if (!padClutch) {
                                model.airMouse.setClutch(false)
                            }
                        },
                        onSend = {
                            if (model.voice.commitPreview()) {
                                speakHasMode = false
                                speakSelecting = false
                            }
                        },
                        onEnter = { model.keyboard.enter() },
                        onSpeakHold = {
                            speakHolding = it
                            if (it) speakHasMode = true
                        },
                        onSpeakMode = { speakMode = it },
                        onFollowBegan = {
                            speakFollow = it
                            speakLiftTarget = 1f
                        },
                        onFollowMoved = { finger -> speakFollow = speakFollow?.copy(fingerWindow = finger) },
                        onFollowEnded = { settled ->
                            speakLiftTarget = 0f
                            scope.launch {
                                delay(320)
                                speakFollow = null
                                settled()
                            }
                        },
                        onToggleAppSwitcher = {
                            if (!remoteConnected || switcherTransitioning) return@SpeakCluster
                            if (speakHolding || model.voice.isHolding || model.voice.isListening) return@SpeakCluster
                            switcherTransitionID += 1
                            val id = switcherTransitionID
                            switcherTransitioning = true
                            scope.launch {
                                try {
                                    switcherFade = 1f
                                    delay(110)
                                    if (switcherTransitionID != id) return@launch
                                    showHistoryMenu = false
                                    showAppSwitcher = !showAppSwitcher
                                    switcherFade = 0f
                                    delay(110)
                                } finally {
                                    if (switcherTransitionID == id) switcherTransitioning = false
                                }
                            }
                        },
                        onIdleSide = { if (it > 1f) speakIdleSide = it },
                    )
                }
                if (showsFocusCarousel || switcherTransitioning) {
                    Box(Modifier.fillMaxSize().alpha(if (showsFocusCarousel) 1f - switcherFade else 0f)) {
                        FocusCarousel(
                            targets = model.connection.focusTargets,
                            favorites = model.settings.focusFavorites,
                            vertical = landscape,
                            onSelect = {
                                model.connection.sendFocusTarget(it)
                                model.haptics.tap()
                                showAppSwitcher = false
                            },
                            onToggleFavorite = {
                                model.settings.toggleFocusFavorite(it)
                                model.haptics.ready()
                            },
                            onClose = { showAppSwitcher = false },
                        )
                    }
                }
            }
        }

        shown[RailID.Scroll]?.let { frame ->
            Box(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp, frame.height.dp)
                    .alpha(if (hidesControlsForKeyboard) 0f else 1f),
            ) {
                PadScrollBar(model)
            }
        }

        shown[RailID.Utilities]?.let { frame ->
            Column(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp, frame.height.dp)
                    .alpha(if (hidesControlsForKeyboard) 0f else 1f),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                UtilitySlot(Modifier.weight(1f), onClick = { model.showConnect = true }) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(statusColor(model.connection.state)))
                }
                DividerLine()
                UtilitySlot(Modifier.weight(1f), onClick = { model.showSettings = true }) {
                    Icon(Icons.Filled.Settings, contentDescription = "Settings", tint = Theme.text())
                }
                DividerLine()
                UtilitySlot(Modifier.weight(1f), onClick = {
                    showHistoryMenu = false
                    showKeyboard = !showKeyboard
                }) {
                    Icon(if (showKeyboard) Icons.Filled.KeyboardHide else Icons.Filled.Keyboard, contentDescription = "Keyboard", tint = Theme.text())
                }
                DividerLine()
                UtilitySlot(Modifier.weight(1f), onClick = { if (!sendingPhoto && model.isConnected) showPhotoMenu = true }) {
                    Icon(Icons.Filled.Photo, contentDescription = "Add Photo", tint = Theme.text())
                }
                DividerLine()
                UtilitySlot(Modifier.weight(1f), onClick = {
                    model.settings.setRightHanded(!model.settings.rightHanded)
                    model.haptics.change()
                    model.bump()
                }) {
                    Icon(Icons.Outlined.BackHand, contentDescription = "Hand", tint = Theme.text())
                }
            }
        }

        searchFrame?.let { frame ->
            Box(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp)
                    .clip(CircleShape)
                    .background(Theme.surfaceRaised())
                    .border(0.8.dp, Theme.hairline(), CircleShape)
                    .clickable(enabled = model.isConnected) {
                        model.keyboard.openSearch()
                        model.haptics.tick()
                    },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Search, contentDescription = "Search", tint = Theme.text(), modifier = Modifier.size(18.dp))
            }
        }

        historyFrame?.let { frame ->
            Box(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp)
                    .clip(CircleShape)
                    .background(Theme.surfaceRaised())
                    .border(0.8.dp, Theme.hairline(), CircleShape)
                    .clickable {
                        showHistoryMenu = true
                        model.haptics.tick()
                    },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.History, contentDescription = "History", tint = Theme.text(), modifier = Modifier.size(18.dp))
            }
        }

        rightClickFrame?.let { frame ->
            Box(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp)
                    .clip(CircleShape)
                    .background(Theme.surfaceRaised())
                    .border(0.8.dp, Theme.hairline(), CircleShape)
                    .clickable(enabled = model.isConnected) {
                        model.touchMouse.rightClick()
                        model.haptics.tick()
                    }
                    .semantics { contentDescription = "Right click" },
                contentAlignment = Alignment.Center,
            ) {
                RightClickMouseIcon(Theme.text(), Modifier.size(18.dp))
            }
        }

        if (!hidesHelpButton) {
            Box(
                Modifier
                    .offset { IntOffset((helpFrame.minX * density).roundToInt(), (helpFrame.minY * density).roundToInt()) }
                    .size(36.dp)
                    .pointerInput(Unit) {
                        awaitEachGesture {
                            awaitFirstDown()
                            showControlLabels = true
                            helpLabelRevealID += 1
                            val id = helpLabelRevealID
                            model.haptics.tick()
                            scope.launch {
                                delay(240)
                                if (helpLabelRevealID == id) helpLabelOpacity = 1f
                            }
                            do {
                                val event = awaitPointerEvent()
                            } while (event.changes.any { it.pressed })
                            helpLabelOpacity = 0f
                            showControlLabels = false
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .background(if (showControlLabels) Theme.text() else Theme.surfaceRaised())
                        .border(0.8.dp, Theme.hairline(), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("?", style = ThemeFont.body(15), color = if (showControlLabels) Theme.background() else Theme.text())
                }
            }
        }

        if (showControlLabels) {
            HelpOverlay(
                frames = shown,
                canvasW = canvasW,
                canvasH = canvasH,
                landscape = landscape,
                opacity = helpLabelAlpha,
                showsSearch = showsSearchButton,
                searchFrame = searchFrame,
                historyFrame = historyFrame,
                rightClickFrame = rightClickFrame,
                switcherFrame = switcherFrame,
                speakIdleSide = speakIdleSide,
                speakTitles = speakTitleList,
                searchSide = searchSide,
            )
        }

        speakFollow?.let { follow ->
            SpeakFollowCircle(follow, speakLift, canvasWindow, density)
        }

        keyboardToggle?.let { frame ->
            Box(
                Modifier
                    .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
                    .size(frame.width.dp, frame.height.dp)
                    .clickable { showKeyboard = false },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.KeyboardHide, contentDescription = "Hide Keyboard", tint = Theme.text())
            }
        }

        BasicTextField(
            value = keyboardBuffer,
            onValueChange = { next ->
                val typed = next.replace("\u200B", "")
                if (typed.isEmpty() && next.length < keyboardBuffer.length) {
                    model.keyboard.backspace()
                } else if (typed.isNotEmpty()) {
                    model.keyboard.typeCharacters(typed)
                }
                keyboardBuffer = "\u200B"
            },
            modifier = Modifier
                .size(1.dp)
                .alpha(0.01f)
                .focusRequester(keyboardFocus),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = {
                if (model.voice.previewIsSent) {
                    if (model.voice.commitPreview()) speakHasMode = false
                } else {
                    model.keyboard.enter()
                }
            }),
        )
        LaunchedEffect(showKeyboard) {
            if (showKeyboard) {
                showControlLabels = false
                showAppSwitcher = false
                showHistoryMenu = false
                keyboardFocus.requestFocus()
            } else {
                focusManager.clearFocus()
            }
        }
        LaunchedEffect(speechPreviewEditable) {
            if (!speechPreviewEditable && !showKeyboard) {
                focusManager.clearFocus()
                keyboardController?.hide()
            }
        }
        LaunchedEffect(hidesRecentApps, remoteConnected) {
            if (hidesRecentApps || !remoteConnected) showAppSwitcher = false
        }
    }

    if (showHistoryMenu) {
        PreviewHistoryMenu(
            items = model.history.items,
            onSelect = { item ->
                model.voice.openHistoryItem(item)
                speakHasMode = true
                showHistoryMenu = false
                model.bump()
            },
            onClose = { showHistoryMenu = false },
        )
    }

    if (showPhotoMenu) {
        AlertDialog(
            onDismissRequest = { showPhotoMenu = false },
            title = { Text("Add Photo") },
            text = { Text("Send a picture to the computer.") },
            confirmButton = {
                TextButton(onClick = {
                    showPhotoMenu = false
                    takePhoto.launch(null)
                }) { Text("Take Photo") }
            },
            dismissButton = {
                TextButton(onClick = {
                    showPhotoMenu = false
                    pickPhoto.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                }) { Text("Photo Library") }
            },
        )
    }
    }
}

@Composable
private fun UtilitySlot(modifier: Modifier, onClick: () -> Unit, content: @Composable () -> Unit) {
    Box(modifier.fillMaxWidth().clickable(onClick = onClick), contentAlignment = Alignment.Center) { content() }
}

@Composable
private fun DividerLine() {
    Box(Modifier.width(18.dp).height(1.dp).background(Theme.hairline()))
}

@Composable
private fun FingerSteerGrid(shift: Offset, visible: Boolean) {
    val alpha by animateFloatAsState(
        if (visible) 1f else 0f,
        tween(if (visible) 420 else 700, easing = FastOutSlowInEasing),
        label = "grid",
    )
    val text = Theme.text()
    val background = Theme.background()
    Canvas(Modifier.fillMaxSize().alpha(alpha)) {
        val spacing = 28f * density
        val radius = 1.2f * density
        var x = wrapped(spacing / 2f + shift.x * density, spacing) - spacing
        while (x < size.width + spacing) {
            var y = wrapped(spacing / 2f + shift.y * density, spacing) - spacing
            while (y < size.height + spacing) {
                drawCircle(text.copy(alpha = 0.18f), radius, Offset(x, y))
                y += spacing
            }
            x += spacing
        }
        drawRect(
            Brush.radialGradient(
                0f to Color.Transparent,
                0.32f to background.copy(alpha = 0.12f),
                0.62f to background.copy(alpha = 0.62f),
                1f to background.copy(alpha = 0.94f),
                center = Offset(size.width / 2f, size.height / 2f),
                radius = hypot(size.width, size.height) / 2f,
            ),
        )
    }
}

@Composable
private fun PadScrollBar(model: AppModel) {
    var originY by remember { mutableStateOf<Float?>(null) }
    var slide by remember { mutableFloatStateOf(0f) }
    var hapticBand by remember { mutableFloatStateOf(0f) }
    var scrollTravel by remember { mutableFloatStateOf(40f) }
    val slideShown by animateFloatAsState(slide, tween(if (originY == null) 200 else 0), label = "scroll")
    Box(
        Modifier
            .fillMaxSize()
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    originY = down.position.y
                    model.haptics.tick()
                    do {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull() ?: break
                        val height = size.height.toFloat()
                        val travel = max(height / 2f - 18f * density, 1f)
                        scrollTravel = travel
                        val next = ((change.position.y - (originY ?: change.position.y)) / travel).coerceIn(-1f, 1f)
                        slide = next
                        val band = (next * 5f).roundToInt().toFloat()
                        if (band != hapticBand) {
                            hapticBand = band
                            if (abs(next) > 0.06f) model.haptics.tick()
                        }
                        val speed = scrollSpeed(next)
                        if (speed != 0f) model.touchMouse.scroll(0f, speed)
                        change.consume()
                    } while (event.changes.any { it.pressed })
                    originY = null
                    hapticBand = 0f
                    slide = 0f
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Column(Modifier.fillMaxHeight().padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(Icons.Filled.KeyboardArrowUp, contentDescription = null, tint = Theme.secondary(), modifier = Modifier.size(14.dp))
            Spacer(Modifier.weight(1f))
            Icon(Icons.Filled.KeyboardArrowDown, contentDescription = null, tint = Theme.secondary(), modifier = Modifier.size(14.dp))
        }
        Box(
            Modifier
                .offset { IntOffset(0, (slideShown * scrollTravel).roundToInt()) }
                .size(width = 18.dp, height = 8.dp)
                .clip(RoundedCornerShape(50))
                .background(if (originY == null) Theme.surfaceRaised() else Theme.text().copy(alpha = 0.92f)),
        )
    }
}

@Composable
private fun RightClickMouseIcon(color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier) {
        val inset = 0.8f * density
        val body = Rect(inset, inset, size.width - inset, size.height - inset)
        val radius = body.width * 0.48f
        val path = Path().apply {
            addRoundRect(
                androidx.compose.ui.geometry.RoundRect(
                    rect = body,
                    cornerRadius = CornerRadius(radius, radius),
                ),
            )
        }
        val buttonBottom = body.top + body.height * 0.42f
        val midX = body.center.x
        clipPath(path) {
            drawRect(
                color = color,
                topLeft = Offset(midX, body.top),
                size = Size(body.right - midX, buttonBottom - body.top),
            )
        }
        drawPath(path, color = color, style = Stroke(width = 1.35f * density, cap = StrokeCap.Round))
        val split = 1.15f * density
        drawLine(color, Offset(midX, body.top + 1.1f * density), Offset(midX, buttonBottom), strokeWidth = split, cap = StrokeCap.Round)
        drawLine(color, Offset(body.left + 1.1f * density, buttonBottom), Offset(body.right - 1.1f * density, buttonBottom), strokeWidth = split, cap = StrokeCap.Round)
    }
}

@Composable
private fun HelpOverlay(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    opacity: Float,
    showsSearch: Boolean,
    searchFrame: RailRect?,
    historyFrame: RailRect?,
    rightClickFrame: RailRect?,
    switcherFrame: RailRect?,
    speakIdleSide: Float,
    speakTitles: List<String>,
    searchSide: Float,
) {
    val density = LocalDensity.current
    Box(Modifier.fillMaxSize().alpha(opacity)) {
        frames[RailID.Utilities]?.let { utilities ->
            val titles = listOf("Connect", "Settings", "Keyboard", "Photo", "Hand")
            val slot = (utilities.height - (titles.size - 1)) / titles.size
            val onLeft = utilities.midX < canvasW / 2f
            titles.forEachIndexed { index, title ->
                val y = utilities.minY + slot / 2f + index * (slot + 1f)
                HelpLabel(title, if (onLeft) utilities.maxX + 8f else utilities.minX - 8f, y, leading = !onLeft)
            }
        }
        frames[RailID.Scroll]?.let { scroll ->
            val onLeft = scroll.midX < canvasW / 2f
            HelpLabel("Scroll", if (onLeft) scroll.maxX + 8f else scroll.minX - 8f, scroll.midY, leading = !onLeft)
        }
        historyFrame?.let { history ->
            val onLeft = history.midX < canvasW / 2f
            HelpLabel("History", if (onLeft) history.maxX + 8f else history.minX - 8f, history.midY, leading = !onLeft)
        }
        rightClickFrame?.let { rightClick ->
            val onLeft = rightClick.midX < canvasW / 2f
            HelpLabel("Right click", if (onLeft) rightClick.maxX + 8f else rightClick.minX - 8f, rightClick.midY, leading = !onLeft)
        }
        if (showsSearch && switcherFrame != null) {
            if (landscape) {
                HelpLabel(
                    "Computer",
                    switcherFrame.maxX + 8f,
                    switcherFrame.midY,
                )
            } else {
                HelpLabel(
                    "Computer",
                    switcherFrame.midX,
                    switcherFrame.minY - 8f,
                    diagonal = true,
                )
            }
        }
        if (showsSearch && searchFrame != null) {
            if (landscape) {
                val labelWidth = controlLabelWidth("Search", 13f, density.density, density.fontScale)
                val roomOnRight = canvasW - searchFrame.maxX - 8f
                val onRight = roomOnRight >= labelWidth + 8f
                HelpLabel(
                    "Search",
                    if (onRight) searchFrame.maxX + 8f else searchFrame.minX - 8f,
                    searchFrame.midY,
                    leading = !onRight,
                )
            } else {
                HelpLabel(
                    "Search",
                    searchFrame.midX,
                    searchFrame.minY - 8f,
                    diagonal = true,
                )
            }
        }
        frames[RailID.Speak]?.let { speak ->
            val alongBottom = speak.width > speak.height
            if (speakTitles == listOf("Close")) {
                if (alongBottom) {
                    HelpLabel("Close", speak.minX + 4f + 18f, speak.midY - 18f - 4f, diagonal = true)
                } else {
                    val onLeft = speak.midX < canvasW / 2f
                    HelpLabel("Close", if (onLeft) speak.maxX + 8f else speak.minX - 8f, speak.minY + 4f + 18f, leading = !onLeft)
                }
            } else {
                speakTitles.forEachIndexed { index, title ->
                    val slot = slotLength(if (alongBottom) speak.width else speak.height, speakTitles.size)
                    val along = 4f + slot * (index + 0.5f) + 6f * index
                    if (alongBottom) {
                        val fitted = min(slot, speak.height - 8f)
                        val side = if (speakIdleSide > 1f) speakIdleSide else max(1f, fitted)
                        HelpLabel(title, speak.minX + along, speak.midY - side / 2f - 8f, diagonal = true)
                    } else {
                        val onLeft = speak.midX < canvasW / 2f
                        HelpLabel(title, if (onLeft) speak.maxX + 8f else speak.minX - 8f, speak.minY + along, leading = !onLeft)
                    }
                }
            }
        }
        val open = helpGuideRect(frames, canvasW, canvasH, landscape, showsSearch, searchSide, switcherFrame, searchFrame, historyFrame)
        Column(
            Modifier
                .offset { IntOffset((open.minX * density.density).roundToInt(), (open.minY * density.density).roundToInt()) }
                .size(open.width.dp, open.height.dp),
            verticalArrangement = if (landscape) Arrangement.SpaceBetween else Arrangement.Center,
        ) {
            HelpLine("Air mouse", "Tap and hold the touchpad, point the phone at the screen, and tilt your wrist.", landscape)
            HelpLine("Touchpad", "Tap and hold the touchpad and slide.", landscape)
            HelpLine("Click", "Tap the touchpad quickly.", landscape)
            HelpLine("Double click", "Double tap the touchpad.", landscape)
            HelpLine("Click and hold", "Double tap and keep holding. Slide to drag.", landscape)
        }
    }
}

@Composable
private fun HelpLine(title: String, detail: String, landscape: Boolean) {
    Column(Modifier.padding(bottom = if (landscape) 0.dp else 12.dp)) {
        Text(title, style = ThemeFont.body(if (landscape) 12 else 13), color = Theme.text())
        Text(detail, style = ThemeFont.body(if (landscape) 11 else 13), color = Theme.secondary())
    }
}

@Composable
private fun HelpLabel(
    title: String,
    x: Float,
    y: Float,
    leading: Boolean = false,
    diagonal: Boolean = false,
    above: Boolean = false,
) {
    val density = LocalDensity.current.density
    var textSize by remember(title, diagonal, above) { mutableStateOf(IntSize.Zero) }
    Text(
        title,
        style = ThemeFont.body(if (diagonal) 12 else 13),
        color = Theme.text(),
        modifier = Modifier
            .onGloballyPositioned { textSize = it.size }
            .offset {
                val ax = (x * density).roundToInt()
                val ay = (y * density).roundToInt()
                when {
                    diagonal -> IntOffset(ax, ay - textSize.height)
                    above -> IntOffset(ax - textSize.width / 2, ay - textSize.height)
                    leading -> IntOffset(ax - textSize.width, ay - textSize.height / 2)
                    else -> IntOffset(ax, ay - textSize.height / 2)
                }
            }
            .graphicsLayer {
                if (diagonal) {
                    rotationZ = -45f
                    transformOrigin = TransformOrigin(0f, 1f)
                }
            },
    )
}

private fun displayedFrames(
    railFrames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
    switcher: Boolean,
): Map<RailID, RailRect> {
    val frames = if (keyboardHeight > 1f) {
        insetLandscapeSpeakForMic(
            RailLayout.fitSpeak(RailLayout.raised(railFrames, keyboardHeight, canvasW, canvasH, landscape), canvasW),
            canvasW,
            landscape,
        )
    } else {
        val base = RailLayout.combinedControls(railFrames, canvasW, canvasH, landscape)
        insetLandscapeSpeakForMic(
            RailLayout.fitSpeak(RailLayout.aboveCarousel(base, canvasW, canvasH, reserveBand = false, pinToBottom = !landscape), canvasW),
            canvasW,
            landscape,
        )
    }
        val pinned = pinLandscapeLeftControlBar(frames, canvasW, canvasH, landscape)
        val raised = raisePortraitSideBars(pinned, landscape)
        val centered = centerLandscapeBars(raised, canvasW, canvasH, landscape, keyboardHeight, switcher)
        val cleared = reservePortraitMicSpace(centered, canvasH, landscape, keyboardHeight)
        return if (switcher) switcherFrames(cleared, canvasW, canvasH, keyboardHeight) else cleared
    }

/** Portrait mics sit below Insert and Replace, outside the speak rail. Keep that overhang above the canvas bottom. */
private fun reservePortraitMicSpace(
    frames: Map<RailID, RailRect>,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
): Map<RailID, RailRect> {
    if (landscape) return frames
    val speak = frames[RailID.Speak] ?: return frames
    val idle = RailLayout.cell - 8f
    val mic = 17f
    val gap = 10f
    val overhang = max(0f, speak.height / 2f + idle / 2f + gap + mic - speak.height)
    val floor = canvasH - max(keyboardHeight, 0f) - overhang - 8f
    val delta = speak.maxY - floor
    if (delta <= 0.5f) return frames
    return frames.mapValues { it.value.offset(0f, -delta) }
}

private fun raisePortraitSideBars(frames: Map<RailID, RailRect>, landscape: Boolean): Map<RailID, RailRect> {
    val speak = frames[RailID.Speak] ?: return frames
    if (landscape || speak.width <= speak.height || speak.height <= 1f) return frames
    val next = frames.toMutableMap()
    for (id in listOf(RailID.Utilities, RailID.Scroll)) {
        val bar = next[id] ?: continue
        var lift = 8f
        if (id == RailID.Scroll) {
            lift += scrollAccessorySide(bar) + 8f
        }
        var y = speak.minY - lift - bar.height
        if (y < 8f) y = 8f
        next[id] = bar.copy(y = y)
    }
    return next
}

private fun pinLandscapeLeftControlBar(frames: Map<RailID, RailRect>, canvasW: Float, canvasH: Float, landscape: Boolean): Map<RailID, RailRect> {
    val bar = frames[RailID.Utilities] ?: return frames
    if (!landscape || bar.midX >= canvasW / 2f) return frames
    val next = frames.toMutableMap()
    next[RailID.Utilities] = bar.copy(x = landscapeInsertBarOriginX(canvasW, canvasH))
    return next
}

private fun landscapeInsertBarOriginX(canvasW: Float, canvasH: Float): Float {
    val leftHanded = RailLayout.defaults(true, canvasW, canvasH, false)
    val base = RailLayout.combinedControls(leftHanded, canvasW, canvasH, true)
    val fitted = insetLandscapeSpeakForMic(
        RailLayout.fitSpeak(RailLayout.aboveCarousel(base, canvasW, canvasH, reserveBand = false, pinToBottom = false), canvasW),
        canvasW,
        true,
    )
    return fitted[RailID.Speak]?.minX ?: 0f
}

private fun insetLandscapeSpeakForMic(frames: Map<RailID, RailRect>, canvasW: Float, landscape: Boolean): Map<RailID, RailRect> {
    val speak = frames[RailID.Speak] ?: return frames
    if (!landscape || speak.height <= speak.width) return frames
    val overhang = 10f + 15f - 4f
    val margin = 4f
    val onRight = speak.midX > canvasW / 2f
    val shift = if (onRight) max(0f, speak.maxX + overhang + margin - canvasW) else if (speak.midX < canvasW / 2f) max(0f, margin - (speak.minX - overhang)) else 0f
    if (shift <= 0.5f) return frames
    val next = frames.toMutableMap()
    next[RailID.Speak] = speak.copy(x = speak.x + if (onRight) -shift else shift)
    frames[RailID.Scroll]?.let { scroll ->
        next[RailID.Scroll] = scroll.copy(x = scroll.x + if (onRight) -shift else shift)
    }
    return next
}

private fun centerLandscapeBars(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
    switcher: Boolean,
): Map<RailID, RailRect> {
    if (!landscape) return frames
    val visibleHeight = max(canvasH - max(keyboardHeight, 0f), 1f)
    val midY = visibleHeight / 2f
    val next = frames.toMutableMap()
    for (id in listOf(RailID.Utilities, RailID.Scroll, RailID.Speak)) {
        val bar = next[id] ?: continue
        if (bar.width <= 1f || bar.height <= 1f) continue
        if (id == RailID.Speak && switcher) continue
        val y = midY - bar.height / 2f + 10f
        val minY = 8f
        val maxY = visibleHeight - bar.height - 8f
        next[id] = bar.copy(y = if (maxY >= minY) y.coerceIn(minY, maxY) else max(0f, y))
    }
    return next
}

private fun switcherFrames(frames: Map<RailID, RailRect>, canvasW: Float, canvasH: Float, keyboardHeight: Float): Map<RailID, RailRect> {
    val speak = frames[RailID.Speak] ?: return frames
    val next = frames.toMutableMap()
    next[RailID.Speak] = if (speak.width > speak.height) {
        val leftBars = listOfNotNull(frames[RailID.Utilities], frames[RailID.Scroll]).filter { it.midX < canvasW / 2f }
        val left = leftBars.minByOrNull { it.minX }?.minX ?: speak.minX
        speak.copy(x = left, width = max(canvasW - left, speak.width))
    } else {
        speak.copy(y = 0f, height = max(speak.height, canvasH - max(keyboardHeight, 0f)))
    }
    return next
}

private fun helpButtonFrame(canvasW: Float, canvasH: Float, landscape: Boolean, frames: Map<RailID, RailRect>): RailRect {
    val size = 36f
    if (!landscape) return RailRect(max(4f, canvasW - size - 12f), 8f, size, size)
    val utilities = frames[RailID.Utilities]
    if (utilities != null) {
        val x = (utilities.midX - size / 2f).coerceIn(4f, max(4f, canvasW - size - 4f))
        val y = max(8f, utilities.minY - 8f - size)
        return RailRect(x, y, size, size)
    }
    return RailRect(4f, 8f, size, size)
}

private fun scrollAccessorySide(scroll: RailRect): Float {
    return max(34f, min(scroll.width, 42f))
}

private fun historyButtonFrame(frames: Map<RailID, RailRect>, canvasW: Float): RailRect? {
    val scroll = frames[RailID.Scroll] ?: return null
    if (scroll.width <= 20f || scroll.height <= 20f) return null
    val size = scrollAccessorySide(scroll)
    val gap = 8f
    val x = (scroll.midX - size / 2f).coerceIn(8f, max(8f, canvasW - size - 8f))
    var y = scroll.minY - gap - size
    if (y < 8f) y = 8f
    return RailRect(x, y, size, size)
}

private fun rightClickButtonFrame(frames: Map<RailID, RailRect>, canvasW: Float, canvasH: Float): RailRect? {
    val scroll = frames[RailID.Scroll] ?: return null
    if (scroll.width <= 20f || scroll.height <= 20f) return null
    val size = scrollAccessorySide(scroll)
    val gap = 8f
    val x = (scroll.midX - size / 2f).coerceIn(8f, max(8f, canvasW - size - 8f))
    var y = scroll.maxY + gap
    if (y + size > canvasH - 8f) y = canvasH - 8f - size
    return RailRect(x, y, size, size)
}

private fun searchButtonSide(frames: Map<RailID, RailRect>, speakIdleSide: Float, titles: List<String>): Float {
    if (speakIdleSide > 1f) return speakIdleSide
    val speak = frames[RailID.Speak] ?: return SpeakMetrics.portraitIdle
    if (speak.width <= 20f || speak.height <= 20f) return SpeakMetrics.portraitIdle
    val alongBottom = speak.width > speak.height
    val slot = slotLength(if (alongBottom) speak.width else speak.height, max(titles.size, 1))
    val fitted = min(slot, (if (alongBottom) speak.height else speak.width) - 8f)
    return max(1f, fitted)
}

private fun searchButtonFrame(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    side: Float,
    help: Boolean,
    titles: List<String>,
): RailRect {
    if (landscape) {
        val y = canvasH - 16f - side / 2f
        return RailRect(canvasW / 2f - side / 2f, y - side / 2f, side, side)
    }
    val speak = frames[RailID.Speak] ?: return RailRect(canvasW / 2f - side / 2f, canvasH / 2f - side / 2f, side, side)
    if (speak.width <= speak.height || speak.width <= 20f) {
        return RailRect(canvasW / 2f - side / 2f, canvasH / 2f - side / 2f, side, side)
    }
    val count = max(titles.size, 1)
    val zoomIndex = titles.indexOf("Zoom").let { if (it >= 0) it else min(2, count - 1) }
    val slot = slotLength(speak.width, count)
    val along = 4f + slot * (zoomIndex + 0.5f) + 6f * zoomIndex
    val zoomX = speak.minX + along
    val gap = if (help) 56f else 12f
    val y = speak.midY - side / 2f - gap - side / 2f
    return RailRect(zoomX - side / 2f, y - side / 2f, side, side)
}

private fun keyboardToggleFrame(frames: Map<RailID, RailRect>, canvasH: Float, keyboardHeight: Float): RailRect? {
    val utilities = frames[RailID.Utilities] ?: return null
    val count = 5f
    val slot = (utilities.height - (count - 1f)) / count
    if (keyboardHeight > 1f) {
        val height = min(max(slot, 36f), RailLayout.cell)
        val y = max(8f, canvasH - keyboardHeight - 8f - height)
        return RailRect(utilities.minX, y, utilities.width, height)
    }
    return RailRect(utilities.minX, utilities.minY + (slot + 1f) * 2f, utilities.width, slot)
}

private fun labelModeFrames(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
    speakIdleSide: Float,
    speakTitles: List<String>,
    density: Float,
    fontScale: Float,
    showsHistoryButton: Boolean,
    showsRightClickButton: Boolean,
    showsSearchButton: Boolean,
): Map<RailID, RailRect> {
    val next = frames.toMutableMap()
    if (landscape) {
        separateScrollbar(next, canvasW, speakTitles, density, fontScale)
        expandSpeakColumn(next, canvasH, keyboardHeight)
    } else {
        liftControlBar(next, canvasW, canvasH, speakIdleSide, speakTitles, density, fontScale)
        expandSpeakRow(next, canvasW, speakTitles)
        liftScrollStack(
            next,
            canvasW,
            canvasH,
            speakIdleSide,
            speakTitles,
            density,
            fontScale,
            showsHistoryButton,
            showsRightClickButton,
            showsSearchButton,
        )
    }
    return next
}

private fun liftControlBar(
    frames: MutableMap<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    speakIdleSide: Float,
    speakTitles: List<String>,
    density: Float,
    fontScale: Float,
) {
    var utilities = frames[RailID.Utilities] ?: return
    val speak = frames[RailID.Speak] ?: return
    if (speak.width <= speak.height) return
    val count = max(speakTitles.size, 1)
    val utilitySlot = (utilities.height - 4f) / 5f
    val lowestLabelBottom = utilities.maxY - utilitySlot / 2f + 11f
    val speakSlot = slotLength(speak.width, count)
    val side = if (speakIdleSide > 1f) speakIdleSide else max(1f, min(speakSlot, speak.height - 8f))
    val anchorY = speak.midY - side / 2f - 8f
    val longest = speakTitles.maxOfOrNull { controlLabelWidth(it, 12f, density, fontScale) } ?: 44f
    val rise = (longest + 16f) * 0.72f
    val shift = lowestLabelBottom - (anchorY - rise - 10f)
    if (shift > 1f) {
        val room = max(0f, utilities.minY - 8f)
        utilities = utilities.copy(y = utilities.y - min(shift, room))
    }
    val searchSide = searchButtonSide(frames, speakIdleSide, speakTitles)
    val pairTop = searchButtonFrame(frames, canvasW, canvasH, false, searchSide, true, speakTitles).minY
    val extra = utilities.maxY - (pairTop - 12f)
    if (extra > 1f) {
        val room = max(0f, utilities.minY - 8f)
        utilities = utilities.copy(y = utilities.y - min(extra, room))
    }
    frames[RailID.Utilities] = utilities
}

private fun liftScrollStack(
    frames: MutableMap<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    speakIdleSide: Float,
    speakTitles: List<String>,
    density: Float,
    fontScale: Float,
    showsHistoryButton: Boolean,
    showsRightClickButton: Boolean,
    showsSearchButton: Boolean,
) {
    var scroll = frames[RailID.Scroll] ?: return
    val speak = frames[RailID.Speak] ?: return
    if (speak.width <= speak.height) return
    val side = scrollAccessorySide(scroll)
    val gap = 8f
    val stackTop = if (showsHistoryButton) scroll.minY - gap - side else scroll.minY
    val lowestBottom = if (showsRightClickButton) scroll.maxY + gap + side else scroll.maxY
    val lowestMid = if (showsRightClickButton) scroll.maxY + gap + side / 2f else scroll.midY
    val lowestLabelBottom = lowestMid + 11f
    val count = max(speakTitles.size, 1)
    val speakSlot = slotLength(speak.width, count)
    val speakSide = if (speakIdleSide > 1f) speakIdleSide else max(1f, min(speakSlot, speak.height - 8f))
    val anchorY = speak.midY - speakSide / 2f - 8f
    val longest = speakTitles.maxOfOrNull { controlLabelWidth(it, 12f, density, fontScale) } ?: 44f
    val rise = (longest + 16f) * 0.72f
    var shift = lowestLabelBottom - (anchorY - rise - 10f)
    if (showsSearchButton) {
        val searchSide = searchButtonSide(frames, speakIdleSide, speakTitles)
        val pairTop = searchButtonFrame(frames, canvasW, canvasH, false, searchSide, true, speakTitles).minY
        shift = max(shift, lowestBottom - (pairTop - 12f))
    }
    if (shift <= 1f) return
    val help = helpButtonFrame(canvasW, canvasH, false, frames)
    val ceiling = if (scroll.midX > canvasW / 2f) help.maxY + 8f else 8f
    val room = max(0f, stackTop - ceiling)
    var y = scroll.y - min(shift, room)
    if (y < 8f) y = 8f
    frames[RailID.Scroll] = scroll.copy(y = y)
}

private fun separateScrollbar(
    frames: MutableMap<RailID, RailRect>,
    canvasW: Float,
    speakTitles: List<String>,
    density: Float,
    fontScale: Float,
) {
    val scroll = frames[RailID.Scroll] ?: return
    val speak = frames[RailID.Speak] ?: return
    if (speak.height < speak.width) return
    val longest = speakTitles.maxOfOrNull { controlLabelWidth(it, 13f, density, fontScale) } ?: 50f
    val clearance = longest + 20f
    if (scroll.midX <= speak.midX) {
        val shift = scroll.maxX - (speak.minX - clearance)
        if (shift > 1f) frames[RailID.Scroll] = scroll.copy(x = scroll.x - min(shift, max(0f, scroll.minX - 12f)))
    } else {
        val shift = (speak.maxX + clearance) - scroll.minX
        if (shift > 1f) frames[RailID.Scroll] = scroll.copy(x = scroll.x + min(shift, max(0f, canvasW - 8f - scroll.maxX)))
    }
}

private fun expandSpeakRow(frames: MutableMap<RailID, RailRect>, canvasW: Float, speakTitles: List<String>) {
    val speak = frames[RailID.Speak] ?: return
    if (speak.width <= speak.height) return
    val helpCount = max(speakTitles.size, 1)
    val normalCount = max(helpCount - 1, 1)
    val slot = slotLength(speak.width, normalCount)
    val needed = slot * helpCount + 8f + 6f * max(helpCount - 1, 0)
    if (needed <= speak.width + 0.5f) return
    var width = needed
    val minX = 4f
    val maxX = canvasW - 4f
    if (width > maxX - minX) width = maxX - minX
    val x = (speak.midX - width / 2f).coerceIn(minX, maxX - width)
    frames[RailID.Speak] = speak.copy(x = x, width = width)
}

private fun controlLabelWidth(title: String, sizeSp: Float, density: Float, fontScale: Float): Float {
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = sizeSp * density * fontScale
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    }
    return kotlin.math.ceil(paint.measureText(title) / density)
}

private fun expandSpeakColumn(frames: MutableMap<RailID, RailRect>, canvasH: Float, keyboardHeight: Float) {
    val speak = frames[RailID.Speak] ?: return
    if (speak.height < speak.width) return
    val extra = RailLayout.cell
    var y = speak.minY - extra / 2f
    var height = speak.height + extra
    if (y < 8f) {
        height -= 8f - y
        y = 8f
    }
    val floor = canvasH - max(keyboardHeight, 0f) - 8f
    if (y + height > floor) height = max(speak.height, floor - y)
    frames[RailID.Speak] = speak.copy(y = y, height = height)
}

private fun speakTitles(switcher: Boolean, help: Boolean, preview: Boolean): List<String> {
    if (switcher) return listOf("Close")
    val titles = mutableListOf("Insert", "Replace", "Zoom")
    if (help) titles += listOf("Send", "Enter") else titles += if (preview) "Send" else "Enter"
    titles += "Apps"
    return titles
}

private fun slotLength(span: Float, count: Int): Float {
    val inner = span - 8f
    return (inner - 6f * max(count - 1, 0)) / max(count, 1)
}

private fun holdHintTitle(model: AppModel): String {
    if (model.airMouse.isClutching) return "Pointing"
    return "Tap and hold to point"
}

@Composable
private fun MachineSwitcher(model: AppModel, frame: RailRect, density: Float) {
    val many = model.settings.savedComputers.size > 1
    Row(
        Modifier
            .offset { IntOffset((frame.minX * density).roundToInt(), (frame.minY * density).roundToInt()) }
            .size(frame.width.dp, frame.height.dp)
            .clip(RoundedCornerShape((frame.height / 2f).dp))
            .background(Theme.surfaceRaised())
            .border(0.8.dp, Theme.hairline(), RoundedCornerShape((frame.height / 2f).dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (many) {
            Box(
                Modifier
                    .size(frame.height.dp)
                    .clickable { model.selectAdjacentComputer(-1) },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                    contentDescription = "Previous computer",
                    tint = Theme.text(),
                    modifier = Modifier.size(18.dp),
                )
            }
        }
        Text(
            model.activeMachineName,
            style = ThemeFont.body(13),
            color = Theme.text(),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
            modifier = Modifier.weight(1f),
        )
        if (many) {
            Box(
                Modifier
                    .size(frame.height.dp)
                    .clickable { model.selectAdjacentComputer(1) },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = "Next computer",
                    tint = Theme.text(),
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

private fun portraitPairLimit(speak: RailRect, titles: List<String>, side: Float): Float {
    val count = max(titles.size, 1)
    val slot = slotLength(speak.width, count)
    val first = speak.minX + 4f + slot * 0.5f
    val last = speak.minX + 4f + slot * (count - 0.5f) + 6f * max(count - 1, 0)
    return (last + side / 2f) - (first - side / 2f)
}

private fun pairedSearchControls(
    canvasW: Float,
    name: String,
    many: Boolean,
    anchor: RailRect,
    maxPairWidth: Float?,
    frames: Map<RailID, RailRect> = emptyMap(),
    help: Boolean = false,
    landscape: Boolean = false,
    density: Float = 1f,
    fontScale: Float = 1f,
): Pair<RailRect, RailRect> {
    val height = anchor.height
    val arrows = if (many) height * 2f else 0f
    val ideal = max(height * 2f, name.length * 8f + arrows + 20f)
    val gap = 8f
    val margin = 12f
    val room = min(anchor.midX - margin, canvasW - margin - anchor.midX)
    var maxSwitcher = max(height * 2f, room * 2f - gap - anchor.width)
    if (maxPairWidth != null) {
        maxSwitcher = min(maxSwitcher, max(height * 2f, maxPairWidth - gap - anchor.width))
    }
    val width = min(ideal, maxSwitcher)
    val computerLabel = if (help && landscape) controlLabelWidth("Computer", 13f, density, fontScale) else 0f
    val between = if (computerLabel > 0f) gap + computerLabel + gap else gap
    val groupWidth = width + between + anchor.width
    val groupX = anchor.midX - groupWidth / 2f
    var switcher = RailRect(groupX, anchor.midY - height / 2f, width, height)
    var search = RailRect(switcher.maxX + between, anchor.minY, anchor.width, anchor.height)
    val utilities = frames[RailID.Utilities]
    if (help && !landscape && utilities != null && utilities.height > 20f) {
        val overlaps = switcher.maxY > utilities.minY && switcher.minY < utilities.maxY
        if (overlaps) {
            val onLeft = utilities.midX < canvasW / 2f
            val labelWidth = max(
                controlLabelWidth("Photo", 13f, density, fontScale),
                controlLabelWidth("Hand", 13f, density, fontScale),
            )
            val clearX = if (onLeft) utilities.maxX + 8f + labelWidth + 8f else utilities.minX - 8f - labelWidth - 8f
            val shift = when {
                onLeft && switcher.minX < clearX -> clearX - switcher.minX
                !onLeft && switcher.maxX > clearX -> clearX - switcher.maxX
                else -> 0f
            }
            if (kotlin.math.abs(shift) > 0.5f) {
                val searchRise = (controlLabelWidth("Search", 12f, density, fontScale) + 16f) * 0.72f
                val maxShift = max(0f, canvasW - 12f - searchRise - search.maxX)
                val minShift = min(0f, 12f - switcher.minX)
                val applied = min(max(shift, minShift), maxShift)
                switcher = switcher.copy(x = switcher.x + applied)
                search = search.copy(x = search.x + applied)
            }
        }
    }
    return search to switcher
}

private fun statusColor(state: ConnectionState): Color = when (state) {
    is ConnectionState.Connected -> Theme.connected
    ConnectionState.Connecting, ConnectionState.Authenticating, is ConnectionState.Reconnecting -> Theme.warning
    ConnectionState.Disconnected -> Color.Gray
}

private fun idleHint(state: ConnectionState): String = when (state) {
    ConnectionState.Disconnected -> "Tap the status to connect"
    is ConnectionState.Reconnecting -> "Waiting for the computer…"
    else -> "Establishing a link…"
}

private fun scrollSpeed(normalized: Float): Float {
    val dead = 0.05f
    val distance = abs(normalized)
    if (distance <= dead) return 0f
    val t = min(1f, (distance - dead) / (1f - dead))
    val curved = t * t * (0.22f + 0.78f * t * t)
    return (if (normalized > 0f) 1f else -1f) * curved * 55f
}

private fun wrapped(value: Float, spacing: Float): Float {
    val remainder = value % spacing
    return if (remainder >= 0f) remainder else remainder + spacing
}

private fun screenCenter(
    canvasWindow: Offset,
    canvasW: Float,
    canvasH: Float,
    viewW: Int,
    viewH: Int,
    density: Float,
): Offset {
    if (viewW < 2 || viewH < 2 || canvasW < 2f) return Offset(canvasW / 2f, canvasH / 2f)
    return Offset(
        (viewW / 2f - canvasWindow.x) / density,
        (viewH / 2f - canvasWindow.y) / density,
    )
}

private fun previewSideClearance(frames: Map<RailID, RailRect>, canvasW: Float): Pair<Float, Float> {
    var left = 28f
    var right = 28f
    for (frame in frames.values) {
        if (frame.width <= 1f || frame.height <= 1f) continue
        if (frame.height >= frame.width && frame.minX < canvasW * 0.28f) {
            left = max(left, frame.maxX + 8f)
        }
        if (frame.height >= frame.width && frame.maxX > canvasW * 0.72f) {
            right = max(right, canvasW - frame.minX + 8f)
        }
    }
    return left to right
}

private fun previewTopInset(canvasH: Float, landscape: Boolean, keyboardHeight: Float): Float {
    if (keyboardHeight > 1f) return if (landscape) 10f else 18f
    return if (landscape) 24f else max(56f, canvasH * 0.12f)
}

private fun previewBottomLimit(frames: Map<RailID, RailRect>, canvasH: Float, keyboardHeight: Float): Float {
    var bottom = canvasH - max(0f, keyboardHeight) - 16f
    for (frame in frames.values) {
        if (frame.width > frame.height) bottom = min(bottom, frame.minY - 14f)
    }
    return bottom
}

private fun previewShowsHint(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
    showsMode: Boolean,
    editable: Boolean,
): Boolean {
    if (!(keyboardHeight > 1f && landscape)) return true
    val available = previewBottomLimit(frames, canvasH, keyboardHeight) - previewTopInset(canvasH, landscape, keyboardHeight)
    val reserved = (if (showsMode) 28f else 0f) + (if (editable) 50f else 0f) + 36f
    return available - reserved >= 52f
}

private fun previewTextHeight(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
    showsMode: Boolean,
    editable: Boolean,
): Float {
    val above = if (showsMode) 28f else 0f
    val below = (if (editable) 50f else 0f) + if (previewShowsHint(frames, canvasW, canvasH, landscape, keyboardHeight, showsMode, editable)) 78f else 0f
    val top = previewTopInset(canvasH, landscape, keyboardHeight) + above + 28f
    return max(28f, previewBottomLimit(frames, canvasH, keyboardHeight) - top - below)
}

private fun showsHoldHint(
    showsCenteredHoldHint: Boolean,
    showsSpeechOverlay: Boolean,
    sendingPhoto: Boolean,
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    keyboardHeight: Float,
): Boolean {
    if (showsCenteredHoldHint) return true
    if (!showsSpeechOverlay || sendingPhoto) return false
    return previewShowsHint(frames, canvasW, canvasH, landscape, keyboardHeight, true, false)
}

private fun holdHintPoint(
    screen: Offset,
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    keyboardHeight: Float,
    showsSpeechOverlay: Boolean,
    previewContentBottom: Float,
): Offset {
    val bottom = previewBottomLimit(frames, canvasH, keyboardHeight)
    val hintHalf = 26f
    var y = screen.y
    if (y > bottom - hintHalf) {
        val top = 8f
        y = (top + max(bottom, top + 28f)) / 2f
    }
    if (!showsSpeechOverlay || previewContentBottom <= 1f) return Offset(screen.x, y)
    val lowest = bottom - hintHalf - 4f
    val pushed = previewContentBottom + 18f + hintHalf
    return Offset(screen.x, min(lowest, max(y, pushed)))
}

private fun helpGuideRect(
    frames: Map<RailID, RailRect>,
    canvasW: Float,
    canvasH: Float,
    landscape: Boolean,
    showsSearch: Boolean,
    searchSide: Float,
    switcherFrame: RailRect?,
    searchFrame: RailRect?,
    historyFrame: RailRect?,
): RailRect {
    if (!landscape) {
        var barTop = canvasH
        for (frame in frames.values) {
            if (frame.width > 1f && frame.height > 1f) barTop = min(barTop, frame.minY)
        }
        frames[RailID.Utilities]?.let { utilities ->
            if (utilities.height > 20f) barTop = min(barTop, utilities.minY - 16f)
        }
        historyFrame?.let { history ->
            barTop = min(barTop, history.minY - 8f)
        }
        if (showsSearch && switcherFrame != null) {
            val rise = (controlLabelWidth("Computer", 12f, 1f, 1f) + 16f) * 0.72f
            barTop = min(barTop, switcherFrame.minY - 8f - rise)
        }
        if (showsSearch && searchFrame != null) {
            val rise = (controlLabelWidth("Search", 12f, 1f, 1f) + 16f) * 0.72f
            barTop = min(barTop, searchFrame.minY - 8f - rise)
        }
        val help = helpButtonFrame(canvasW, canvasH, false, frames)
        val top = help.maxY + 8f
        val side = 20f
        return RailRect(side, top, max(140f, canvasW - side * 2f), max(96f, barTop - top))
    }
    var left = 32f
    var right = canvasW - 32f
    var top = 24f
    val searchClearance = 16f + searchSide + 28f
    var bottom = canvasH - if (showsSearch) searchClearance else 20f
    for (frame in frames.values) {
        if (frame.width <= 1f || frame.height <= 1f) continue
        if (frame.height >= frame.width) {
            if (frame.midX < canvasW / 2f) left = max(left, frame.maxX + 86f) else right = min(right, frame.minX - 86f)
        } else {
            bottom = min(bottom, frame.minY - 20f)
        }
    }
    if (right - left < 140f) {
        left = 32f
        right = canvasW - 32f
    }
    frames[RailID.Utilities]?.let { utilities ->
        if (utilities.height > 20f) {
            top = utilities.minY
            bottom = min(bottom, utilities.maxY)
        }
    }
    val help = helpButtonFrame(canvasW, canvasH, true, frames)
    if (help.maxX > left && help.minX < right) top = max(top, help.maxY + 8f)
    return RailRect(left, top, max(140f, right - left), max(96f, bottom - top))
}

private fun decodeBitmap(context: android.content.Context, uri: Uri): Bitmap? {
    return runCatching {
        if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri))
        } else {
            @Suppress("DEPRECATION")
            MediaStore.Images.Media.getBitmap(context.contentResolver, uri)
        }
    }.getOrNull()
}
