package com.openpointer.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.openpointer.app.connection.ConnectionManager
import com.openpointer.app.connection.ConnectionState
import com.openpointer.app.input.AimMath
import com.openpointer.app.input.AirMouseController
import com.openpointer.app.input.KeyboardController
import com.openpointer.app.input.PointingCaptureResult
import com.openpointer.app.input.TouchMouseController
import com.openpointer.app.input.VoiceController
import com.openpointer.app.settings.PreviewHistoryStore
import com.openpointer.app.settings.SettingsStore
import kotlinx.coroutines.delay

enum class LaunchPhase { Connecting, Unavailable, Remote }

class AppModel(context: Context) {
    val settings = SettingsStore(context)
    val history = PreviewHistoryStore(context)
    val connection = ConnectionManager(context, settings)
    val airMouse = AirMouseController(context, settings, connection)
    val haptics = Haptics(context)
    val touchMouse = TouchMouseController(connection, haptics)
    val voice = VoiceController(context, connection, history)
    val keyboard = KeyboardController(connection)

    var showConnect by mutableStateOf(false)
    var showSettings by mutableStateOf(false)
    var showCalibration by mutableStateOf(false)
    var showPointingCalibration by mutableStateOf(false)
    var pointingCalibrationIds by mutableStateOf(listOf<String>())
    var launchPhase by mutableStateOf(if (settings.hasSavedComputer) LaunchPhase.Connecting else LaunchPhase.Unavailable)
    var revision by mutableStateOf(0)
        private set
    var keepScreenOn by mutableStateOf(false)
        private set

    private val main = Handler(Looper.getMainLooper())
    private var didStart = false
    private var launchTimeout: Runnable? = null
    private var pendingConnectCloseId: String? = null

    val isConnected: Boolean get() = connection.state is ConnectionState.Connected

    init {
        connection.onChange = { bump() }
        connection.onMachineSwitch = { airMouse.noteMachineSwitch() }
        settings.onChange = { bump() }
        history.onChange = { bump() }
        touchMouse.onThreeFingerTap = { recenterAirMouse() }
        updateIdleTimer()
    }

    fun bump() {
        revision += 1
        handleLaunchConnection(connection.state)
        updateIdleTimer()
    }

    fun startAfterLaunch() {
        if (didStart) {
            refreshInput()
            return
        }
        didStart = true
        refreshInput()
        if (settings.hasSavedComputer) {
            beginLaunchConnection()
        } else {
            launchPhase = LaunchPhase.Unavailable
        }
    }

    private fun beginLaunchConnection() {
        launchPhase = LaunchPhase.Connecting
        startLaunchTimeout()
        connection.connectToSavedComputers()
    }

    private fun startLaunchTimeout() {
        launchTimeout?.let(main::removeCallbacks)
        val work = Runnable {
            if (launchPhase != LaunchPhase.Connecting || isConnected) return@Runnable
            connection.disconnect()
            showScanner()
        }
        launchTimeout = work
        main.postDelayed(work, 16_000)
    }

    private fun handleLaunchConnection(state: ConnectionState) {
        when (state) {
            is ConnectionState.Connected -> {
                launchTimeout?.let(main::removeCallbacks)
                launchTimeout = null
                if (launchPhase != LaunchPhase.Remote) {
                    showConnect = false
                    launchPhase = LaunchPhase.Remote
                }
                val pending = pendingConnectCloseId
                if (pending != null && (connection.isConnected(pending) || connection.activeComputerId.equals(pending, ignoreCase = true))) {
                    showConnect = false
                    pendingConnectCloseId = null
                }
            }
            ConnectionState.Disconnected -> {
                if (!didStart || connection.isSeekingConnection) return
                pendingConnectCloseId = null
                showScanner()
            }
            else -> Unit
        }
    }

    private fun showScanner() {
        if (connection.isSeekingConnection) return
        launchTimeout?.let(main::removeCallbacks)
        launchTimeout = null
        showConnect = false
        showSettings = false
        showCalibration = false
        showPointingCalibration = false
        pendingConnectCloseId = null
        launchPhase = LaunchPhase.Unavailable
    }

    fun refreshInput() {
        endPointingHold()
        airMouse.start()
    }

    val activeMachineName: String
        get() {
            val connected = (connection.state as? ConnectionState.Connected)?.computerName
            if (!connected.isNullOrEmpty()) return connected
            return settings.savedComputer?.name ?: "Computer"
        }

    fun beginPointingHold() {
        airMouse.start()
        airMouse.setClutch(true)
    }

    fun endPointingHold() {
        airMouse.setClutch(false)
    }

    fun recenterAirMouse() {
        airMouse.recenter()
        haptics.tick()
    }

    fun calibrateAirMouse() {
        airMouse.calibrate()
        haptics.tick()
    }

    fun beginPointingCalibration(ids: List<String>? = null) {
        val targets = ids ?: settings.savedComputers.map { it.computerId }
        if (targets.isEmpty()) return
        pointingCalibrationIds = targets
        showConnect = false
        showSettings = false
        showCalibration = false
        showPointingCalibration = true
        connection.aimSwitchingEnabled = false
        airMouse.start()
        bump()
    }

    fun finishPointingCalibration() {
        showPointingCalibration = false
        connection.aimSwitchingEnabled = true
        bump()
    }

    suspend fun capturePointingCalibration(computerId: String): PointingCaptureResult {
        airMouse.start()
        var ready = false
        for (attempt in 0 until 20) {
            if (airMouse.currentAim() != null) {
                ready = true
                break
            }
            delay(50)
        }
        if (!ready) return PointingCaptureResult.NotReady
        val samples = mutableListOf<com.openpointer.app.input.Vec3>()
        repeat(16) {
            airMouse.currentAim()?.let(samples::add)
            delay(50)
        }
        val mean = AimMath.average(samples)
        if (samples.size < 10 || mean == null) return PointingCaptureResult.NotReady
        if (AimMath.spread(samples, mean) > 0.12) return PointingCaptureResult.Moved
        settings.setAim(com.openpointer.app.settings.AimPose.from(mean.x, mean.y, mean.z), computerId)
        haptics.tick()
        return PointingCaptureResult.Saved
    }

    fun selectComputer(computerId: String) {
        connection.switchToComputer(computerId)
        haptics.tick()
    }

    fun chooseComputerFromManager(computerId: String) {
        val alreadyConnected = connection.isConnected(computerId)
        selectComputer(computerId)
        pendingConnectCloseId = if (alreadyConnected) null else computerId
    }

    fun selectAdjacentComputer(step: Int) {
        val computers = settings.savedComputers
        if (computers.size < 2 || step == 0) return
        val current = computers.indexOfFirst { it.computerId == settings.activeComputerId }.let { if (it < 0) 0 else it }
        val next = Math.floorMod(current + step, computers.size)
        selectComputer(computers[next].computerId)
    }

    fun forgetComputer(computerId: String) {
        pendingConnectCloseId = null
        val wasActive = settings.activeComputerId == computerId
        settings.forgetComputer(computerId)
        if (settings.savedComputers.isEmpty()) {
            connection.disconnect()
            return
        }
        if (wasActive) settings.savedComputer?.let { connection.switchToComputer(it.computerId) }
        connection.refreshAfterSavedComputersChanged()
    }

    fun handleInterruption() {
        touchMouse.cancelPendingInput()
        touchMouse.endDrag()
        endPointingHold()
        voice.cancel()
        connection.sendZoom(false)
    }

    private fun updateIdleTimer() {
        keepScreenOn = isConnected
    }
}
