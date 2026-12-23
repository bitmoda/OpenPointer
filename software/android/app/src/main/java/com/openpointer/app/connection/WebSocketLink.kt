package com.openpointer.app.connection

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.concurrent.TimeUnit

interface WebSocketLinkDelegate {
    fun webSocketDidOpen(generation: Int)
    fun webSocketDidReceive(text: String, generation: Int)
    fun webSocketDidFail(error: String?, generation: Int)
    fun webSocketDidClose(generation: Int)
}

class WebSocketLink {
    var delegate: WebSocketLinkDelegate? = null
    private val client = OkHttpClient.Builder()
        .pingInterval(15, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .build()
    private var socket: WebSocket? = null
    @Volatile var generation = 0
        private set

    fun connect(url: String) {
        disconnect(notify = false)
        generation += 1
        val current = generation
        val request = Request.Builder().url(url).build()
        socket = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                if (current != generation) return
                delegate?.webSocketDidOpen(current)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                if (current != generation) return
                delegate?.webSocketDidReceive(text, current)
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (current != generation) return
                delegate?.webSocketDidFail(t.message, current)
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                if (current != generation) return
                delegate?.webSocketDidClose(current)
            }
        })
    }

    fun send(text: String) {
        socket?.send(text)
    }

    fun disconnect(notify: Boolean) {
        val current = generation
        generation += 1
        socket?.close(1000, null)
        socket = null
        if (notify) delegate?.webSocketDidClose(current)
    }
}
