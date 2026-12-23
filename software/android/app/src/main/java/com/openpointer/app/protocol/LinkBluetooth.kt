package com.openpointer.app.protocol

import java.nio.ByteBuffer
import java.util.UUID

object LinkBluetooth {
    val service: UUID = UUID.fromString("A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F48")
    val command: UUID = UUID.fromString("A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F49")
    val event: UUID = UUID.fromString("A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F4A")
    val identity: UUID = UUID.fromString("A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F4B")

    fun advertisedName(computerId: String): String = "OPMac-${shortId(computerId)}"

    fun computerId(fromServiceData: ByteArray): String? {
        if (fromServiceData.size != 16) return null
        val buffer = ByteBuffer.wrap(fromServiceData)
        return UUID(buffer.long, buffer.long).toString()
    }

    fun matches(computerId: String, serviceData: ByteArray?, name: String?): Boolean {
        if (computerId.isEmpty()) return false
        val found = serviceData?.let(::computerId)
        if (found != null && found.equals(computerId, ignoreCase = true)) return true
        if (name == advertisedName(computerId)) return true
        if (name != null && name.startsWith("OPMac-")) return false
        return true
    }

    private fun shortId(computerId: String): String {
        val hex = computerId.replace("-", "").uppercase()
        return when {
            hex.length >= 8 -> hex.take(8)
            hex.isEmpty() -> "COMPANION"
            else -> hex
        }
    }
}

object LinkFraming {
    const val maxPayload = 4 * 1024 * 1024

    fun encode(text: String): ByteArray {
        val payload = text.toByteArray(Charsets.UTF_8)
        val data = ByteArray(4 + payload.size)
        data[0] = ((payload.size ushr 24) and 0xFF).toByte()
        data[1] = ((payload.size ushr 16) and 0xFF).toByte()
        data[2] = ((payload.size ushr 8) and 0xFF).toByte()
        data[3] = (payload.size and 0xFF).toByte()
        payload.copyInto(data, 4)
        return data
    }

    fun pop(buffer: MutableList<Byte>): String? {
        if (buffer.size < 4) return null
        val length = ((buffer[0].toInt() and 0xFF) shl 24) or
            ((buffer[1].toInt() and 0xFF) shl 16) or
            ((buffer[2].toInt() and 0xFF) shl 8) or
            (buffer[3].toInt() and 0xFF)
        if (length < 0 || length > maxPayload) {
            buffer.clear()
            return null
        }
        if (buffer.size < 4 + length) return null
        val payload = ByteArray(length) { buffer[4 + it] }
        repeat(4 + length) { buffer.removeAt(0) }
        return payload.toString(Charsets.UTF_8)
    }
}
