package com.openpointer.app.connection

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.openpointer.app.protocol.Command
import com.openpointer.app.protocol.FocusTarget
import com.openpointer.app.protocol.ModifierName
import com.openpointer.app.protocol.MouseButtonName
import com.openpointer.app.protocol.PairingTicket
import com.openpointer.app.protocol.ProtocolCodec
import com.openpointer.app.protocol.TextInsertMode
import com.openpointer.app.settings.SavedComputer
import com.openpointer.app.settings.SettingsStore
import kotlin.math.min
import kotlin.math.pow

class ConnectionManager(
    private val context: Context,
    private val settings: SettingsStore,
) : WebSocketLinkDelegate, BluetoothLinkDelegate {
    var state: ConnectionState = ConnectionState.Disconnected
        private set
    var focusTargets: List<FocusTarget> = emptyList()
        private set
    var computerPlatform: String = ""
        private set
    var lastError: String? = null
        private set
    var connectedComputerIds: Set<String> = emptySet()
        private set
    var activeComputerId: String = ""
        private set
    var pairConnectCompleted: Boolean = false
        private set
    var aimSwitchingEnabled = true
    var onChange: (() -> Unit)? = null
    var onMachineSwitch: (() -> Unit)? = null

    val isSeekingConnection: Boolean get() = wantsConnection || background.values.any { it.connected }

    private val main = Handler(Looper.getMainLooper())
    private val client = WebSocketLink().also { it.delegate = this }
    private val bluetooth = BluetoothLink(context).also { it.delegate = this }
    private var wantsConnection = false
    private var reconnectAttempt = 0
    private var pendingTarget: Triple<String, Int, String>? = null
    private var pendingComputerId = ""
    private var pendingPlatform = ""
    private var hostQueue = listOf<String>()
    private var hostCursor = 0
    private var probeCursor = 0
    private var provedReachable = false
    private var socketOpened = false
    private var wifiPathAvailable = false
    private var probingWifi = false
    private var bluetoothLive = false
    private var bluetoothActive = false
    private var pendingFocusChoice: Pair<String, Long>? = null
    private val background = mutableMapOf<String, BackgroundSession>()
    private var routedBackground: BackgroundSession? = null
    private var parkedComputerId = ""
    private var primaryConnected = false
    private var primaryName = ""
    private var primaryPlatform = ""
    private var primaryFocus: List<FocusTarget> = emptyList()
    private var pendingPair = false
    private val rescanComputerIds = mutableSetOf<String>()
    private val deviceName: String =
        Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
            ?: android.os.Build.MODEL

    private var wifiWatch: Runnable? = null
    private var authWatch: Runnable? = null
    private var probeWatch: Runnable? = null
    private var reconnectTask: Runnable? = null
    private var wifiProbeLoop: Runnable? = null

    init {
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        wifiPathAvailable = wifiAvailable(connectivity)
        val request = NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build()
        connectivity.registerNetworkCallback(request, object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                main.post { wifiPathChanged(true) }
            }
            override fun onLost(network: Network) {
                main.post { wifiPathChanged(wifiAvailable(connectivity)) }
            }
        })
    }

    fun beginPairScan() {
        pairConnectCompleted = false
        notifyChange()
    }

    fun connect(ticket: PairingTicket) {
        pendingPair = true
        pairConnectCompleted = false
        val computerId = ticket.computerId.trim()
        if (computerId.isNotEmpty()) {
            rescanComputerIds.removeAll { it.equals(computerId, ignoreCase = true) }
            background[computerId]?.allowReconnect()
        }
        connect(ticket.hosts, ticket.port, ticket.code, ticket.computerId, ticket.platform)
    }

    fun clearError() {
        lastError = null
        notifyChange()
    }

    fun connectToSavedComputer() {
        connectToSavedComputers()
    }

    fun connectToSavedComputers() {
        val computer = settings.savedComputer ?: return
        connectTo(computer)
    }

    fun connectTo(computer: SavedComputer) {
        pendingPair = false
        val hosts = computer.hosts.toMutableList()
        if (computer.host.isNotEmpty()) {
            hosts.removeAll { it == computer.host }
            hosts.add(0, computer.host)
        }
        settings.selectComputer(computer.computerId)
        activeComputerId = computer.computerId
        connect(hosts, computer.port, computer.authToken, computer.computerId, computer.platform)
    }

    fun switchToComputer(computerId: String) {
        if (computerId == activeComputerId && state.isActive) return
        val previous = activeComputerId
        if (state.isActive) {
            sendMouseUp(MouseButtonName.Left)
            sendMouseUp(MouseButtonName.Right)
            sendTapCancel()
            sendZoom(false)
        }
        settings.selectComputer(computerId)
        activeComputerId = computerId
        if (pendingComputerId.equals(computerId, ignoreCase = true) && primaryConnected) {
            routedBackground = null
            computerPlatform = primaryPlatform
            focusTargets = primaryFocus
            val name = primaryName.ifEmpty { settings.computer(computerId)?.name ?: "Computer" }
            state = ConnectionState.Connected(name)
            refreshConnectedIds()
            notifyChange()
            if (activeComputerId != previous) onMachineSwitch?.invoke()
            return
        }
        val session = background[computerId]
        if (session != null && session.connected) {
            routedBackground = session
            computerPlatform = session.platform
            focusTargets = session.focusTargets
            state = ConnectionState.Connected(session.computerName)
            refreshConnectedIds()
            notifyChange()
            if (activeComputerId != previous) onMachineSwitch?.invoke()
            return
        }
        settings.computer(computerId)?.let { connectTo(it) }
        if (activeComputerId != previous) onMachineSwitch?.invoke()
    }

    fun isConnected(computerId: String): Boolean = connectedComputerIds.contains(computerId)

    fun refreshAfterSavedComputersChanged() {
        refreshBackgroundSessions()
        notifyChange()
    }

    fun disconnect() {
        if (state.isActive) {
            sendMouseUp(MouseButtonName.Left)
            sendMouseUp(MouseButtonName.Right)
            sendTapCancel()
            sendZoom(false)
        }
        wantsConnection = false
        cancel(reconnectTask); reconnectTask = null
        pendingTarget = null
        hostQueue = emptyList()
        hostCursor = 0
        provedReachable = false
        socketOpened = false
        cancel(wifiWatch); wifiWatch = null
        cancel(authWatch); authWatch = null
        stopWifiProbe()
        client.disconnect(notify = false)
        bluetooth.disconnect(notify = false)
        bluetoothActive = false
        bluetoothLive = false
        primaryConnected = false
        stopBackgroundSessions()
        routedBackground = null
        clearFocusTargets()
        connectedComputerIds = emptySet()
        state = ConnectionState.Disconnected
        notifyChange()
    }

    fun sendFocusTarget(target: FocusTarget) {
        if (!state.isActive) return
        val token = target.identity
        if (token.isEmpty()) return
        markFocusCurrent(token)
        sendLine(ProtocolCodec.focusTarget(token), fast = false)
    }

    fun sendMouseMove(dx: Double, dy: Double) {
        if (!dx.isFinite() || !dy.isFinite()) return
        sendLine(ProtocolCodec.mouseMove(dx, dy), fast = true)
    }

    fun sendTapAnchor() = sendLine(ProtocolCodec.tapAnchor(), fast = true)
    fun sendTapRestore() = sendLine(ProtocolCodec.tapRestore(), fast = true)
    fun sendTapCancel() = sendLine(ProtocolCodec.tapCancel(), fast = true)

    fun sendMouseClick(button: MouseButtonName, count: Int = 1) {
        if (!state.isActive) return
        sendLine(ProtocolCodec.mouseClick(button, count), fast = false)
    }

    fun sendMouseDown(button: MouseButtonName) {
        if (!state.isActive) return
        sendLine(ProtocolCodec.mouseDown(button), fast = false)
    }

    fun sendMouseUp(button: MouseButtonName) {
        if (!state.isActive) return
        sendLine(ProtocolCodec.mouseUp(button), fast = false)
    }

    fun sendScroll(dx: Double, dy: Double) {
        if (!dx.isFinite() || !dy.isFinite()) return
        sendLine(ProtocolCodec.scroll(dx, dy), fast = true)
    }

    fun sendText(text: String, mode: TextInsertMode = TextInsertMode.Type): Boolean {
        val trimmed = text.trim()
        if (!state.isActive || trimmed.isEmpty()) return false
        sendLine(ProtocolCodec.text(trimmed, mode), fast = false)
        return true
    }

    fun sendTypedText(text: String): Boolean {
        if (!state.isActive || text.isEmpty()) return false
        sendLine(ProtocolCodec.text(text), fast = false)
        return true
    }

    fun sendKey(key: String, modifiers: List<ModifierName> = emptyList()) {
        if (!state.isActive) return
        sendLine(ProtocolCodec.key(key, modifiers), fast = false)
    }

    fun sendImage(data: ByteArray) {
        if (!state.isActive || data.isEmpty()) return
        sendLine(ProtocolCodec.image(data), fast = false)
    }

    fun sendMute(on: Boolean) {
        if (!state.isActive) return
        sendLine(ProtocolCodec.mute(on), fast = false)
    }

    fun sendZoom(on: Boolean, amount: Double = 0.0) {
        if (!state.isActive) return
        sendLine(ProtocolCodec.zoom(on, amount), fast = false)
    }

    fun sendSearch() {
        if (!state.isActive) return
        sendLine(ProtocolCodec.search(), fast = false)
    }

    private fun connect(hosts: List<String>, port: Int, auth: String, computerId: String, platform: String = "") {
        val cleaned = mutableListOf<String>()
        var resolvedPort = port
        for (host in hosts) {
            val parsed = sanitize(host, port)
            if (parsed.first.isEmpty() || parsed.second !in 1..65535) continue
            if (cleaned.isEmpty()) resolvedPort = parsed.second
            if (parsed.first !in cleaned) cleaned.add(parsed.first)
        }
        val id = computerId.trim()
        parkPrimary(id)
        primaryConnected = false
        val first = cleaned.firstOrNull() ?: if (id.isEmpty()) null else ""
        if (first == null) {
            lastError = "That pairing code has no computer address."
            state = ConnectionState.Disconnected
            notifyChange()
            return
        }
        hostQueue = cleaned
        hostCursor = 0
        provedReachable = false
        wantsConnection = true
        cancel(reconnectTask); reconnectTask = null
        cancel(wifiWatch); wifiWatch = null
        stopWifiProbe()
        reconnectAttempt = 0
        lastError = null
        pendingComputerId = id
        pendingPlatform = platform.trim().lowercase()
        pendingTarget = Triple(first, resolvedPort, auth)
        state = ConnectionState.Connecting
        notifyChange()
        startPreferredTransport()
    }

    private fun startPreferredTransport() {
        if (hostQueue.isEmpty()) {
            if (openBluetooth()) return
            lastError = reachabilityError()
            scheduleReconnect()
            return
        }
        val target = pendingTarget
        val host = hostQueue.firstOrNull()
        if (target == null || host == null) {
            if (openBluetooth()) return
            lastError = reachabilityError()
            scheduleReconnect()
            return
        }
        hostCursor = 0
        pendingTarget = Triple(host, target.second, target.third)
        openSocket(host, target.second)
    }

    private fun openSocket(host: String, port: Int) {
        stopWifiProbe()
        socketOpened = false
        bluetoothActive = false
        bluetooth.disconnect(notify = false)
        client.connect("ws://$host:$port/ws")
        flushParkedBackground()
        cancel(wifiWatch)
        val watch = Runnable {
            if (!wantsConnection || socketOpened || bluetoothActive) return@Runnable
            client.disconnect(notify = false)
            if (tryNextHost()) return@Runnable
            if (openBluetooth()) return@Runnable
            lastError = reachabilityError()
            scheduleReconnect()
        }
        wifiWatch = watch
        main.postDelayed(watch, if (wifiOnly()) 5000 else 1500)
    }

    private fun openBluetooth(): Boolean {
        if (!wantsConnection || pendingTarget == null || wifiOnly()) return false
        cancel(wifiWatch); wifiWatch = null
        stopWifiProbe()
        client.disconnect(notify = false)
        socketOpened = false
        bluetoothLive = false
        bluetoothActive = true
        if (state !is ConnectionState.Connected) {
            state = ConnectionState.Connecting
            notifyChange()
        }
        bluetooth.connect(pendingComputerId)
        return true
    }

    private fun authenticate() {
        if (!wantsConnection) return
        val target = pendingTarget ?: return
        if (!probingWifi) {
            state = ConnectionState.Authenticating
            notifyChange()
        }
        val hello = ProtocolCodec.hello(settings.clientId, deviceName, target.third, settings.pendingFocusReset, pendingComputerId, pendingPair)
        if (probingWifi) client.send(hello) else sendLine(hello, fast = false)
        startAuthWatch()
    }

    private fun startAuthWatch() {
        cancel(authWatch)
        val watch = Runnable {
            if (!wantsConnection || provedReachable) return@Runnable
            if (probingWifi) {
                client.disconnect(notify = false)
                if (tryNextProbeHost()) return@Runnable
                finishFailedProbe()
                return@Runnable
            }
            client.disconnect(notify = false)
            bluetooth.disconnect(notify = false)
            socketOpened = false
            if (tryNextHost()) return@Runnable
            if (openBluetooth()) return@Runnable
            lastError = "The computer did not finish connecting."
            scheduleReconnect()
        }
        authWatch = watch
        main.postDelayed(watch, 4000)
    }

    private fun sendLine(text: String, fast: Boolean) {
        val background = routedBackground
        if (background != null) {
            background.send(text)
            return
        }
        if (bluetoothActive) {
            if (fast) bluetooth.sendFast(text) else bluetooth.send(text)
        } else {
            client.send(text)
        }
    }

    private fun wifiPathChanged(available: Boolean) {
        val changed = available != wifiPathAvailable
        wifiPathAvailable = available
        if (!wantsConnection || pendingTarget == null) return
        if (available) {
            if (bluetoothActive && state is ConnectionState.Connected) {
                probeWifiIfNeeded()
            } else if (changed && state is ConnectionState.Reconnecting) {
                cancel(reconnectTask)
                state = ConnectionState.Connecting
                notifyChange()
                startPreferredTransport()
            } else if (changed && !bluetoothActive && !socketOpened && !provedReachable) {
                startPreferredTransport()
            }
            return
        }
        if (probingWifi) {
            stopWifiProbe()
            client.disconnect(notify = false)
        }
        if (bluetoothActive) return
        cancel(wifiWatch); wifiWatch = null
        client.disconnect(notify = false)
        socketOpened = false
        if (hostQueue.isNotEmpty()) {
            startPreferredTransport()
            return
        }
        if (openBluetooth()) return
        scheduleReconnect()
    }

    private fun startWifiProbeLoop() {
        cancel(wifiProbeLoop)
        val loop = object : Runnable {
            override fun run() {
                if (!wantsConnection || !bluetoothActive) return
                probeWifiIfNeeded()
                main.postDelayed(this, 3000)
            }
        }
        wifiProbeLoop = loop
        main.postDelayed(loop, 3000)
    }

    private fun probeWifiIfNeeded() {
        if (!wantsConnection || !bluetoothActive || probingWifi || !wifiPathAvailable) return
        if (hostQueue.isEmpty() || pendingTarget == null) return
        if (state !is ConnectionState.Connected) return
        probingWifi = true
        bluetoothLive = true
        probeCursor = 0
        openProbe(hostQueue[0])
    }

    private fun openProbe(host: String) {
        val target = pendingTarget ?: run {
            stopWifiProbe()
            return
        }
        cancel(probeWatch)
        client.connect("ws://$host:${target.second}/ws")
        val watch = Runnable {
            if (!probingWifi || !bluetoothActive) return@Runnable
            client.disconnect(notify = false)
            if (tryNextProbeHost()) return@Runnable
            finishFailedProbe()
        }
        probeWatch = watch
        main.postDelayed(watch, 1500)
    }

    private fun tryNextProbeHost(): Boolean {
        if (!probingWifi || !bluetoothActive || probeCursor + 1 >= hostQueue.size) return false
        probeCursor += 1
        openProbe(hostQueue[probeCursor])
        return true
    }

    private fun adoptWifi(host: String) {
        cancel(probeWatch); probeWatch = null
        cancel(wifiProbeLoop); wifiProbeLoop = null
        probingWifi = false
        bluetoothActive = false
        bluetooth.disconnect(notify = false)
        socketOpened = true
        pendingTarget?.let { target ->
            pendingTarget = Triple(host, target.second, target.third)
            val index = hostQueue.indexOf(host)
            if (index >= 0) hostCursor = index
        }
    }

    private fun finishFailedProbe() {
        probingWifi = false
        cancel(probeWatch); probeWatch = null
        if (!wantsConnection || !bluetoothActive || bluetoothLive) return
        bluetoothActive = false
        if (wifiPathAvailable && hostQueue.isNotEmpty()) startPreferredTransport() else scheduleReconnect()
    }

    private fun stopWifiProbe() {
        probingWifi = false
        cancel(probeWatch); probeWatch = null
        cancel(wifiProbeLoop); wifiProbeLoop = null
    }

    private fun handleIncoming(text: String, wifi: Boolean) {
        if (!wantsConnection) return
        val command = Command.parse(text) ?: return
        if (probingWifi && !wifi) {
            when (command) {
                is Command.HelloAck, is Command.Error, is Command.FocusTargets -> {}
                Command.Ping -> {
                    bluetooth.send(ProtocolCodec.pong())
                    return
                }
                else -> {}
            }
        }
        if (routedBackground != null) {
            handleParkedPrimary(command, wifi)
            return
        }
        when (command) {
            is Command.HelloAck -> handleHello(command, wifi)
            is Command.FocusTargets -> {
                if (probingWifi && wifi) return
                storeFocusTargets(command.items)
                primaryFocus = focusTargets
                notifyChange()
            }
            is Command.Error -> handleError(command.code, command.message, wifi)
            Command.Ping -> {
                if (wifi) client.send(ProtocolCodec.pong()) else bluetooth.send(ProtocolCodec.pong())
            }
            is Command.ComputerName -> {
                if (probingWifi && wifi) return
                applyRemoteComputerName(command.name)
            }
            Command.Disconnect -> {
                lastError = "The computer disconnected this phone."
                disconnect()
            }
            else -> {}
        }
    }

    private fun handleHello(ack: Command.HelloAck, wifi: Boolean) {
        val target = pendingTarget
        if (!ack.ok || target == null) {
            lastError = "The computer rejected this pairing code."
            wantsConnection = false
            cancel(reconnectTask)
            stopWifiProbe()
            client.disconnect(notify = false)
            bluetooth.disconnect(notify = false)
            bluetoothActive = false
            state = ConnectionState.Disconnected
            notifyChange()
            return
        }
        if (pendingComputerId.isNotEmpty() && ack.computerId.isNotEmpty() &&
            !pendingComputerId.equals(ack.computerId, ignoreCase = true)
        ) {
            lastError = if (bluetoothActive) {
                "That Bluetooth connection is a different computer."
            } else {
                "That Wi-Fi connection is a different computer."
            }
            if (probingWifi && wifi) {
                client.disconnect(notify = false)
                if (tryNextProbeHost()) return
                finishFailedProbe()
                return
            }
            if (bluetoothActive) {
                bluetooth.rejectAndContinue()
                return
            }
            client.disconnect(notify = false)
            socketOpened = false
            if (tryNextHost()) return
            if (openBluetooth()) return
            wantsConnection = false
            state = ConnectionState.Disconnected
            notifyChange()
            return
        }
        if (probingWifi) {
            if (!wifi) return
            val host = hostQueue.getOrNull(probeCursor) ?: target.first
            adoptWifi(host)
        }
        val keepFocusOrder = state.isActive
        reconnectAttempt = 0
        provedReachable = true
        cancel(wifiWatch); wifiWatch = null
        cancel(authWatch); authWatch = null
        settings.markFocusResetSent()
        settings.applyCompanionBuildStamp(ack.buildStamp)
        val resolvedId = ack.computerId.ifEmpty { pendingComputerId }
        if (resolvedId.isNotEmpty()) pendingComputerId = resolvedId
        val fallbackName = ack.computerName.ifEmpty { target.first.ifEmpty { "Computer" } }
        settings.remember(
            computerId = resolvedId.ifEmpty { target.first },
            name = fallbackName,
            host = pendingTarget?.first ?: target.first,
            hosts = hostQueue,
            port = target.second,
            auth = target.third,
            platform = ack.platform.ifEmpty { pendingPlatform },
        )
        lastError = null
        if (pendingPair) pairConnectCompleted = true
        pendingPair = false
        if (resolvedId.isNotEmpty()) {
            rescanComputerIds.removeAll { it.equals(resolvedId, ignoreCase = true) }
        }
        computerPlatform = ack.platform
        primaryPlatform = ack.platform
        primaryName = fallbackName
        primaryConnected = true
        activeComputerId = resolvedId.ifEmpty { pendingComputerId }
        if (ack.platform.isNotEmpty()) pendingPlatform = ack.platform.lowercase()
        if (!keepFocusOrder) clearFocusTargets()
        state = ConnectionState.Connected(fallbackName)
        refreshBackgroundSessions()
        refreshConnectedIds()
        notifyChange()
        if (bluetoothActive) {
            startWifiProbeLoop()
            probeWifiIfNeeded()
        }
    }

    private fun handleError(code: String, message: String, wifi: Boolean) {
        if (code == "busy") {
            stopAfterBusy(message)
            return
        }
        if (code == "rescan") {
            stopAfterRescan(message)
            return
        }
        if (probingWifi && wifi) {
            client.disconnect(notify = false)
            if (tryNextProbeHost()) return
            finishFailedProbe()
            return
        }
        if (bluetoothActive && !provedReachable && !bluetooth.confirmedComputer) {
            lastError = message.ifEmpty { "That Bluetooth connection is a different computer." }
            bluetooth.rejectAndContinue()
            notifyChange()
            return
        }
        if (!provedReachable && wifi) {
            lastError = message.ifEmpty { "The computer rejected the connection." }
            client.disconnect(notify = false)
            socketOpened = false
            cancel(authWatch); authWatch = null
            if (tryNextHost()) return
            if (openBluetooth()) return
        }
        lastError = message.ifEmpty { "The computer rejected the connection." }
        wantsConnection = false
        cancel(reconnectTask)
        cancel(authWatch); authWatch = null
        stopWifiProbe()
        client.disconnect(notify = false)
        bluetooth.disconnect(notify = false)
        bluetoothActive = false
        clearFocusTargets()
        state = ConnectionState.Disconnected
        notifyChange()
    }

    private fun stopAfterBusy(message: String) {
        stopAfterRefusal(message.ifEmpty { "This computer is already connected to another phone." })
    }

    private fun stopAfterRescan(message: String) {
        if (pendingComputerId.isNotEmpty()) rescanComputerIds.add(pendingComputerId)
        stopAfterRefusal(message.ifEmpty { RESCAN_MESSAGE })
    }

    private fun stopAfterRefusal(message: String) {
        lastError = message
        pendingPair = false
        wantsConnection = false
        cancel(reconnectTask); reconnectTask = null
        cancel(authWatch); authWatch = null
        cancel(wifiWatch); wifiWatch = null
        stopWifiProbe()
        client.disconnect(notify = false)
        bluetooth.disconnect(notify = false)
        bluetoothActive = false
        bluetoothLive = false
        socketOpened = false
        primaryConnected = false
        clearFocusTargets()
        refreshConnectedIds()
        val other = background.values.firstOrNull { it.connected }
        if (other != null) {
            switchToComputer(other.computerId)
            return
        }
        state = ConnectionState.Disconnected
        notifyChange()
    }

    private fun applyRemoteComputerName(name: String) {
        val trimmed = name.trim()
        if (trimmed.isEmpty() || !state.isActive) return
        settings.renameSavedComputer(trimmed)
        val current = state as? ConnectionState.Connected
        if (current?.computerName == trimmed) return
        state = ConnectionState.Connected(trimmed)
        notifyChange()
    }

    private fun tryNextHost(): Boolean {
        val target = pendingTarget ?: return false
        if (!wantsConnection || provedReachable || hostCursor + 1 >= hostQueue.size) return false
        socketOpened = false
        hostCursor += 1
        val host = hostQueue[hostCursor]
        pendingTarget = Triple(host, target.second, target.third)
        lastError = null
        state = ConnectionState.Connecting
        notifyChange()
        openSocket(host, target.second)
        return true
    }

    private fun scheduleReconnect() {
        if (!wantsConnection || pendingTarget == null) {
            state = ConnectionState.Disconnected
            notifyChange()
            return
        }
        stopWifiProbe()
        if (!provedReachable) {
            hostQueue.firstOrNull()?.let { first ->
                pendingTarget?.let { target ->
                    hostCursor = 0
                    pendingTarget = Triple(first, target.second, target.third)
                }
            }
        }
        if (routedBackground != null) {
            reconnectAttempt += 1
            val delay = min(2.0.pow(min(reconnectAttempt, 4).toDouble()), 12.0)
            cancel(reconnectTask)
            val task = Runnable {
                if (!wantsConnection) return@Runnable
                startPreferredTransport()
            }
            reconnectTask = task
            main.postDelayed(task, (delay * 1000).toLong())
            return
        }
        if (state is ConnectionState.Reconnecting) return
        reconnectAttempt += 1
        clearFocusTargets()
        state = ConnectionState.Reconnecting(reconnectAttempt)
        notifyChange()
        val delay = min(2.0.pow(min(reconnectAttempt, 4).toDouble()), 12.0)
        cancel(reconnectTask)
        val task = Runnable {
            if (!wantsConnection) return@Runnable
            state = ConnectionState.Connecting
            notifyChange()
            startPreferredTransport()
        }
        reconnectTask = task
        main.postDelayed(task, (delay * 1000).toLong())
    }

    private fun wifiTransportFailed(error: String?) {
        primaryConnected = false
        refreshConnectedIds()
        if (!wantsConnection) {
            if (routedBackground == null) {
                state = ConnectionState.Disconnected
                notifyChange()
            }
            return
        }
        if (probingWifi) {
            client.disconnect(notify = false)
            if (tryNextProbeHost()) return
            finishFailedProbe()
            return
        }
        if (bluetoothActive) return
        cancel(wifiWatch)
        cancel(authWatch); authWatch = null
        socketOpened = false
        if (routedBackground == null) {
            background.values.firstOrNull { it.connected }?.let { switchToComputer(it.computerId) }
        }
        if (tryNextHost()) return
        if (openBluetooth()) return
        if (routedBackground == null) {
            if (!provedReachable) {
                lastError = reachabilityError()
            } else if (lastError == null && error != null) {
                lastError = error
            }
        }
        scheduleReconnect()
    }

    private fun parkPrimary(computerId: String) {
        if (pendingComputerId.isEmpty()) return
        if (computerId.isNotEmpty() && pendingComputerId.equals(computerId, ignoreCase = true)) return
        if (settings.computer(pendingComputerId) == null) return
        parkedComputerId = pendingComputerId
        primaryConnected = false
    }

    private fun flushParkedBackground() {
        val parked = parkedComputerId
        parkedComputerId = ""
        if (parked.isEmpty()) return
        val computer = settings.computer(parked) ?: return
        if (pendingComputerId.equals(parked, ignoreCase = true)) return
        if (needsRescan(parked)) return
        main.postDelayed({
            if (settings.computer(parked) == null) return@postDelayed
            if (pendingComputerId.equals(parked, ignoreCase = true)) return@postDelayed
            if (needsRescan(parked)) return@postDelayed
            startBackground(computer)
        }, 400)
    }

    private fun refreshBackgroundSessions() {
        val activePrimary = pendingComputerId
        for (computer in settings.savedComputers) {
            if (activePrimary.isNotEmpty() && computer.computerId.equals(activePrimary, ignoreCase = true)) {
                background[computer.computerId]?.disconnect()
                background.remove(computer.computerId)
                continue
            }
            if (needsRescan(computer.computerId)) {
                background[computer.computerId]?.disconnect()
                continue
            }
            startBackground(computer)
        }
        background.keys.filter { settings.computer(it) == null }.forEach { id ->
            background[id]?.disconnect()
            background.remove(id)
        }
        refreshConnectedIds()
    }

    private fun needsRescan(computerId: String): Boolean =
        rescanComputerIds.any { it.equals(computerId, ignoreCase = true) }

    private fun startBackground(computer: SavedComputer) {
        if (needsRescan(computer.computerId)) return
        val existing = background[computer.computerId]
        if (existing != null) {
            existing.update(computer)
            if (!existing.connected && !existing.needsRescan) existing.connect()
            return
        }
        val session = BackgroundSession(computer, settings.clientId, deviceName)
        session.onChange = { backgroundChanged(session) }
        session.onFocus = { items ->
            if (routedBackground?.computerId == session.computerId) {
                focusTargets = items
                notifyChange()
            }
        }
        background[computer.computerId] = session
        session.connect()
    }

    private fun backgroundChanged(session: BackgroundSession) {
        if (session.needsRescan) {
            rescanComputerIds.add(session.computerId)
            lastError = session.stopMessage.ifEmpty { RESCAN_MESSAGE }
        }
        if (!session.connected && routedBackground?.computerId == session.computerId) {
            routedBackground = null
            when {
                primaryConnected -> switchToComputer(pendingComputerId)
                else -> background.values.firstOrNull { it.connected }?.let { switchToComputer(it.computerId) }
                    ?: run {
                        state = ConnectionState.Disconnected
                    }
            }
        } else if (routedBackground?.computerId == session.computerId && session.connected) {
            computerPlatform = session.platform
            state = ConnectionState.Connected(session.computerName)
        }
        refreshConnectedIds()
        notifyChange()
    }

    private fun stopBackgroundSessions() {
        background.values.forEach { it.disconnect() }
        background.clear()
    }

    private fun refreshConnectedIds() {
        val ids = background.values.filter { it.connected }.map { it.computerId }.toMutableSet()
        if (primaryConnected && pendingComputerId.isNotEmpty()) ids.add(pendingComputerId)
        connectedComputerIds = ids
    }

    private fun handleParkedPrimary(command: Command, wifi: Boolean) {
        when (command) {
            is Command.HelloAck -> {
                if (!command.ok) return
                primaryConnected = true
                if (command.computerName.isNotEmpty()) primaryName = command.computerName
                if (command.platform.isNotEmpty()) primaryPlatform = command.platform
                refreshConnectedIds()
                notifyChange()
            }
            is Command.FocusTargets -> primaryFocus = command.items
            is Command.ComputerName -> {
                val trimmed = command.name.trim()
                if (trimmed.isNotEmpty()) primaryName = trimmed
            }
            Command.Ping -> {
                if (wifi) client.send(ProtocolCodec.pong()) else bluetooth.send(ProtocolCodec.pong())
            }
            Command.Disconnect -> {
                primaryConnected = false
                refreshConnectedIds()
                notifyChange()
            }
            is Command.Error -> {
                if (command.code != "rescan" && command.code != "busy") return
                if (command.code == "rescan" && pendingComputerId.isNotEmpty()) {
                    rescanComputerIds.add(pendingComputerId)
                }
                lastError = command.message.ifEmpty {
                    if (command.code == "rescan") RESCAN_MESSAGE else "This computer is already connected to another phone."
                }
                pendingPair = false
                wantsConnection = false
                cancel(reconnectTask); reconnectTask = null
                cancel(authWatch); authWatch = null
                cancel(wifiWatch); wifiWatch = null
                stopWifiProbe()
                client.disconnect(notify = false)
                bluetooth.disconnect(notify = false)
                bluetoothActive = false
                bluetoothLive = false
                socketOpened = false
                primaryConnected = false
                refreshConnectedIds()
                notifyChange()
            }
            else -> Unit
        }
    }

    private fun wifiOnly(): Boolean = pendingPlatform == "windows" || pendingPlatform == "linux"

    private fun reachabilityError(): String {
        if (wifiOnly() || hostQueue.isNotEmpty()) {
            return "Could not reach the computer over Wi-Fi. The phone and the computer need the same network."
        }
        return "Could not reach the computer. Use the same Wi-Fi, or turn Bluetooth on and try again."
    }

    private fun markFocusCurrent(identity: String) {
        pendingFocusChoice = identity to (System.currentTimeMillis() + 2000)
        val items = focusTargets.map { it.copy(isCurrent = it.identity == identity || it.id == identity) }.toMutableList()
        val index = items.indexOfFirst { it.isCurrent }
        if (index >= 0) {
            val chosen = items.removeAt(index)
            items.add(0, chosen)
        }
        focusTargets = items
        notifyChange()
    }

    private fun storeFocusTargets(incoming: List<FocusTarget>) {
        var items = incoming
        pendingFocusChoice?.let { pending ->
            val matches: (FocusTarget) -> Boolean = { it.identity == pending.first || it.id == pending.first }
            val confirmed = items.any { it.isCurrent && matches(it) }
            if (confirmed || pending.second <= System.currentTimeMillis() || items.none(matches)) {
                pendingFocusChoice = null
            } else {
                items = items.map { it.copy(isCurrent = matches(it)) }
            }
        }
        val incomingCurrent = items.firstOrNull { it.isCurrent }?.identity
        val previousCurrent = focusTargets.firstOrNull { it.isCurrent }?.identity
        val remaining = items.toMutableList()
        val ordered = mutableListOf<FocusTarget>()
        for (old in focusTargets) {
            val index = remaining.indexOfFirst { it.identity == old.identity }
            if (index >= 0) ordered.add(remaining.removeAt(index))
        }
        ordered.addAll(remaining)
        if (incomingCurrent != null && incomingCurrent != previousCurrent) {
            val index = ordered.indexOfFirst { it.identity == incomingCurrent }
            if (index > 0) {
                val chosen = ordered.removeAt(index)
                ordered.add(0, chosen)
            }
        }
        focusTargets = ordered
    }

    private fun clearFocusTargets() {
        pendingFocusChoice = null
        focusTargets = emptyList()
    }

    private fun notifyChange() {
        onChange?.invoke()
    }

    private fun cancel(task: Runnable?) {
        if (task != null) main.removeCallbacks(task)
    }

    override fun webSocketDidOpen(generation: Int) {
        main.post {
            if (generation != client.generation) return@post
            if (probingWifi) {
                authenticate()
                return@post
            }
            socketOpened = true
            bluetoothLive = false
            authenticate()
        }
    }

    override fun webSocketDidReceive(text: String, generation: Int) {
        main.post {
            if (generation != client.generation) return@post
            handleIncoming(text, wifi = true)
        }
    }

    override fun webSocketDidFail(error: String?, generation: Int) {
        main.post {
            if (generation != client.generation) return@post
            wifiTransportFailed(error)
        }
    }

    override fun webSocketDidClose(generation: Int) {
        main.post {
            if (generation != client.generation) return@post
            wifiTransportFailed(null)
        }
    }

    override fun bluetoothDidOpen(generation: Int) {
        main.post {
            if (generation != bluetooth.generation) return@post
            socketOpened = true
            bluetoothLive = true
            authenticate()
        }
    }

    override fun bluetoothDidReceive(text: String, generation: Int) {
        main.post {
            if (generation != bluetooth.generation) return@post
            handleIncoming(text, wifi = false)
        }
    }

    override fun bluetoothDidFail(error: String, generation: Int) {
        main.post {
            if (generation != bluetooth.generation) return@post
            if (!wantsConnection) {
                state = ConnectionState.Disconnected
                notifyChange()
                return@post
            }
            bluetoothLive = false
            if (probingWifi) return@post
            if (!provedReachable && hostQueue.isNotEmpty()) {
                bluetoothActive = false
                lastError = reachabilityError()
                startPreferredTransport()
                notifyChange()
                return@post
            }
            if (!provedReachable || lastError == null) lastError = error
            scheduleReconnect()
        }
    }

    override fun bluetoothDidClose(generation: Int) {
        main.post {
            if (generation != bluetooth.generation) return@post
            if (!wantsConnection) {
                state = ConnectionState.Disconnected
                notifyChange()
                return@post
            }
            bluetoothLive = false
            if (probingWifi) {
                bluetoothActive = false
                return@post
            }
            if (!bluetoothActive) return@post
            if (wifiPathAvailable && hostQueue.isNotEmpty()) {
                bluetoothActive = false
                startPreferredTransport()
                return@post
            }
            scheduleReconnect()
        }
    }

    companion object {
        private fun wifiAvailable(connectivity: ConnectivityManager): Boolean {
            val network = connectivity.activeNetwork ?: return false
            val caps = connectivity.getNetworkCapabilities(network) ?: return false
            return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        }

        const val RESCAN_MESSAGE = "Another phone connected by scanning the pairing code. Scan the code to connect again."

        fun sanitize(raw: String, port: Int): Pair<String, Int> {
            var text = raw.trim()
            for (prefix in listOf("ws://", "wss://", "http://", "https://")) {
                if (text.lowercase().startsWith(prefix)) text = text.drop(prefix.length)
            }
            val slash = text.indexOf('/')
            if (slash >= 0) text = text.substring(0, slash)
            var resolved = port
            if (!text.startsWith("[")) {
                val colon = text.lastIndexOf(':')
                if (colon >= 0) {
                    val parsed = text.substring(colon + 1).toIntOrNull()
                    if (parsed != null && parsed in 1..65535) {
                        text = text.substring(0, colon)
                        resolved = parsed
                    }
                }
            }
            return text to resolved
        }
    }
}
