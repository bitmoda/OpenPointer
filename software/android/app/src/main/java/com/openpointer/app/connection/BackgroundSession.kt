package com.openpointer.app.connection

import android.os.Handler
import android.os.Looper
import com.openpointer.app.protocol.Command
import com.openpointer.app.protocol.FocusTarget
import com.openpointer.app.protocol.ProtocolCodec
import com.openpointer.app.settings.SavedComputer
import kotlin.math.min
import kotlin.math.pow

class BackgroundSession(
    computer: SavedComputer,
    private val clientId: String,
    private val deviceName: String,
) : WebSocketLinkDelegate {
    val computerId: String = computer.computerId
    var computer: SavedComputer = computer
        private set
    var connected = false
        private set
    var computerName: String = computer.name
        private set
    var platform: String = computer.platform
        private set
    var focusTargets: List<FocusTarget> = emptyList()
        private set
    var needsRescan = false
        private set
    var stopMessage: String = ""
        private set
    var onChange: (() -> Unit)? = null
    var onFocus: ((List<FocusTarget>) -> Unit)? = null

    private val main = Handler(Looper.getMainLooper())
    private val client = WebSocketLink().also { it.delegate = this }
    private var hostCursor = 0
    private var wantsConnection = false
    private var reconnectAttempt = 0
    private var reconnectTask: Runnable? = null
    private var authWatch: Runnable? = null

    fun update(computer: SavedComputer) {
        this.computer = computer
        if (computerName.isEmpty()) computerName = computer.name
    }

    fun allowReconnect() {
        needsRescan = false
        stopMessage = ""
    }

    fun connect() {
        if (needsRescan) return
        wantsConnection = true
        reconnectAttempt = 0
        cancel(reconnectTask)
        val work = Runnable {
            if (wantsConnection) openCurrentHost()
        }
        reconnectTask = work
        main.postDelayed(work, 400)
    }

    fun disconnect() {
        wantsConnection = false
        cancel(reconnectTask)
        cancel(authWatch)
        connected = false
        client.disconnect(notify = false)
        onChange?.invoke()
    }

    fun send(text: String) {
        if (connected) client.send(text)
    }

    private val hosts: List<String>
        get() {
            val ordered = computer.hosts.filter { it.isNotEmpty() }.toMutableList()
            if (computer.host.isNotEmpty()) {
                ordered.removeAll { it == computer.host }
                ordered.add(0, computer.host)
            }
            return ordered
        }

    private fun openCurrentHost() {
        val hosts = hosts
        if (!wantsConnection || hostCursor >= hosts.size) {
            scheduleReconnect()
            return
        }
        connected = false
        client.connect("ws://${hosts[hostCursor]}:${computer.port}/ws")
    }

    private fun authenticate() {
        val hello = ProtocolCodec.hello(clientId, deviceName, computer.authToken, false, computer.computerId)
        client.send(hello)
        cancel(authWatch)
        val watch = Runnable {
            if (!wantsConnection || connected) return@Runnable
            client.disconnect(notify = false)
            tryNextHostOrReconnect()
        }
        authWatch = watch
        main.postDelayed(watch, 4000)
    }

    private fun tryNextHostOrReconnect() {
        hostCursor += 1
        if (hostCursor < hosts.size) {
            openCurrentHost()
        } else {
            hostCursor = 0
            scheduleReconnect()
        }
    }

    private fun scheduleReconnect() {
        if (!wantsConnection) return
        reconnectAttempt += 1
        val delay = min(2.0.pow(min(reconnectAttempt, 4).toDouble()), 12.0)
        cancel(reconnectTask)
        val work = Runnable {
            if (!wantsConnection) return@Runnable
            hostCursor = 0
            openCurrentHost()
        }
        reconnectTask = work
        main.postDelayed(work, (delay * 1000).toLong())
    }

    private fun handle(text: String) {
        when (val command = Command.parse(text) ?: return) {
            is Command.HelloAck -> {
                if (!command.ok) {
                    client.disconnect(notify = false)
                    tryNextHostOrReconnect()
                    return
                }
                if (computer.computerId.isNotEmpty() && command.computerId.isNotEmpty() &&
                    !computer.computerId.equals(command.computerId, ignoreCase = true)
                ) {
                    client.disconnect(notify = false)
                    tryNextHostOrReconnect()
                    return
                }
                cancel(authWatch)
                reconnectAttempt = 0
                connected = true
                if (command.computerName.isNotEmpty()) computerName = command.computerName
                if (command.platform.isNotEmpty()) platform = command.platform
                onChange?.invoke()
            }
            is Command.FocusTargets -> {
                focusTargets = command.items
                onFocus?.invoke(command.items)
            }
            is Command.ComputerName -> {
                val trimmed = command.name.trim()
                if (trimmed.isEmpty()) return
                computerName = trimmed
                onChange?.invoke()
            }
            Command.Ping -> client.send(ProtocolCodec.pong())
            is Command.Error -> {
                if (command.code == "rescan") {
                    needsRescan = true
                    stopMessage = command.message
                    wantsConnection = false
                    cancel(reconnectTask)
                    cancel(authWatch)
                    connected = false
                    client.disconnect(notify = false)
                    onChange?.invoke()
                    return
                }
                connected = false
                client.disconnect(notify = false)
                tryNextHostOrReconnect()
                onChange?.invoke()
            }
            Command.Disconnect -> {
                connected = false
                client.disconnect(notify = false)
                tryNextHostOrReconnect()
                onChange?.invoke()
            }
            else -> Unit
        }
    }

    private fun cancel(task: Runnable?) {
        if (task != null) main.removeCallbacks(task)
    }

    override fun webSocketDidOpen(generation: Int) {
        main.post {
            if (generation != client.generation) return@post
            authenticate()
        }
    }

    override fun webSocketDidReceive(text: String, generation: Int) {
        main.post {
            if (generation != client.generation) return@post
            handle(text)
        }
    }

    override fun webSocketDidFail(error: String?, generation: Int) {
        main.post {
            if (generation != client.generation || !wantsConnection) return@post
            connected = false
            tryNextHostOrReconnect()
            onChange?.invoke()
        }
    }

    override fun webSocketDidClose(generation: Int) {
        main.post {
            if (generation != client.generation || !wantsConnection) return@post
            connected = false
            scheduleReconnect()
            onChange?.invoke()
        }
    }
}
