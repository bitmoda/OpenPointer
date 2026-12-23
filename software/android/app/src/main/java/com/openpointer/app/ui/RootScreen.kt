package com.openpointer.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.size
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.openpointer.app.AppModel
import com.openpointer.app.LaunchPhase
import kotlinx.coroutines.delay

@Composable
fun RootScreen(model: AppModel) {
    val lifecycleOwner = LocalLifecycleOwner.current
    val view = LocalView.current
    val configuration = LocalConfiguration.current
    var cover by remember { mutableStateOf(false) }
    var lastOrientation by remember { mutableStateOf(configuration.orientation) }
    model.revision

    BackHandler(enabled = model.showPointingCalibration) { model.finishPointingCalibration() }
    BackHandler(enabled = model.showCalibration) { model.showCalibration = false }
    BackHandler(enabled = model.showConnect) { model.showConnect = false }
    BackHandler(enabled = model.showSettings) { model.showSettings = false }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> model.startAfterLaunch()
                Lifecycle.Event.ON_RESUME -> {
                    model.startAfterLaunch()
                    model.refreshInput()
                }
                Lifecycle.Event.ON_STOP -> model.handleInterruption()
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    LaunchedEffect(model.keepScreenOn) {
        view.keepScreenOn = model.keepScreenOn
    }

    LaunchedEffect(configuration.orientation) {
        if (configuration.orientation != lastOrientation) {
            lastOrientation = configuration.orientation
            if (model.launchPhase == LaunchPhase.Remote && model.isConnected && !model.showSettings && !model.showConnect && !model.showCalibration && !model.showPointingCalibration) {
                cover = true
                delay(160)
                delay(220)
                cover = false
            }
            model.airMouse.refreshInterfaceOrientation()
        }
    }

    Box(Modifier.fillMaxSize().background(Theme.background())) {
        when (model.launchPhase) {
            LaunchPhase.Connecting -> ConnectingSplash(model.settings.savedComputer?.name)
            LaunchPhase.Unavailable -> {
                var scanning by remember { mutableStateOf(model.settings.savedComputers.isEmpty()) }
                if (scanning || model.settings.savedComputers.isEmpty()) {
                    PairScanScreen(model, showsClose = scanning && model.settings.savedComputers.isNotEmpty(), onClose = { scanning = false })
                } else {
                    MachinesScreen(
                        model,
                        showsClose = false,
                        onScan = {
                            model.connection.beginPairScan()
                            scanning = true
                        },
                        onClose = {},
                    )
                }
            }
            LaunchPhase.Remote -> {
                RemoteScreen(model)
                if (model.showConnect) {
                    var scanning by remember { mutableStateOf(model.settings.savedComputers.isEmpty()) }
                    BackHandler {
                        if (scanning && model.settings.savedComputers.isNotEmpty()) scanning = false else model.showConnect = false
                    }
                    if (scanning || model.settings.savedComputers.isEmpty()) {
                        PairScanScreen(
                            model,
                            showsClose = true,
                            onClose = {
                                if (scanning && model.settings.savedComputers.isNotEmpty()) scanning = false else model.showConnect = false
                            },
                            onPaired = { model.showConnect = false },
                        )
                    } else {
                        MachinesScreen(
                            model,
                            showsClose = true,
                            onScan = {
                                model.connection.beginPairScan()
                                scanning = true
                            },
                            onClose = { model.showConnect = false },
                        )
                    }
                }
                if (model.showSettings) {
                    var scanning by remember { mutableStateOf(false) }
                    BackHandler {
                        if (scanning) scanning = false else model.showSettings = false
                    }
                    if (scanning) {
                        PairScanScreen(
                            model,
                            showsClose = true,
                            onClose = { scanning = false },
                            onPaired = {
                                scanning = false
                                model.showSettings = false
                            },
                        )
                    } else {
                        SettingsScreen(
                            model = model,
                            onScan = {
                                model.connection.beginPairScan()
                                scanning = true
                            },
                            onCalibrate = {
                                model.showSettings = false
                                model.showCalibration = true
                            },
                            onDone = { model.showSettings = false },
                        )
                    }
                }
                if (model.showCalibration) {
                    BackHandler { model.showCalibration = false }
                    CalibrationScreen(model) { model.showCalibration = false }
                }
                if (model.showPointingCalibration) {
                    BackHandler { model.finishPointingCalibration() }
                    PointingCalibrationScreen(model)
                }
            }
        }

        val coverAlpha by animateFloatAsState(if (cover) 1f else 0f, label = "orient")
        if (coverAlpha > 0.01f) {
            Box(
                Modifier
                    .fillMaxSize()
                    .alpha(coverAlpha)
                    .background(Theme.background()),
                contentAlignment = Alignment.Center,
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(Icons.Filled.TouchApp, contentDescription = null, tint = Theme.secondary(), modifier = Modifier.size(22.dp))
                    Text(
                        if (model.airMouse.isClutching) "Pointing" else "Tap and hold to point",
                        style = ThemeFont.body(15),
                        color = Theme.secondary(),
                    )
                }
            }
        }
    }
}
