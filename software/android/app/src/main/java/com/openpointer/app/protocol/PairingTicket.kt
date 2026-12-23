package com.openpointer.app.protocol

import android.net.Uri

data class PairingTicket(
    val name: String,
    val port: Int,
    val code: String,
    val hosts: List<String>,
    val computerId: String,
    val platform: String = "",
) {
    companion object {
        fun parse(raw: String): PairingTicket? {
            val text = raw.trim()
            val uri = runCatching { Uri.parse(text) }.getOrNull() ?: return null
            if (!uri.scheme.equals("openpointer", ignoreCase = true)) return null
            if (!uri.host.equals("pair", ignoreCase = true)) return null
            val hosts = uri.getQueryParameters("host").map { it.trim() }.filter { it.isNotEmpty() }
            val computerId = uri.getQueryParameter("id")?.trim().orEmpty()
            val port = uri.getQueryParameter("port")?.toIntOrNull() ?: return null
            val code = uri.getQueryParameter("code").orEmpty()
            if (port !in 1..65535 || code.isEmpty() || (hosts.isEmpty() && computerId.isEmpty())) return null
            return PairingTicket(
                name = uri.getQueryParameter("name").orEmpty(),
                port = port,
                code = code,
                hosts = hosts,
                computerId = computerId,
                platform = uri.getQueryParameter("platform")?.trim().orEmpty(),
            )
        }
    }
}
