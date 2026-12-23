package com.openpointer.app.connection

sealed class ConnectionState {
    data object Disconnected : ConnectionState()
    data object Connecting : ConnectionState()
    data object Authenticating : ConnectionState()
    data class Connected(val computerName: String) : ConnectionState()
    data class Reconnecting(val attempt: Int) : ConnectionState()

    val title: String
        get() = when (this) {
            Disconnected -> "Not connected"
            Connecting -> "Connecting…"
            Authenticating -> "Authenticating…"
            is Connected -> "Connected: $computerName"
            is Reconnecting -> if (attempt > 1) "Reconnecting… ($attempt)" else "Reconnecting…"
        }

    val isActive: Boolean get() = this is Connected
}
