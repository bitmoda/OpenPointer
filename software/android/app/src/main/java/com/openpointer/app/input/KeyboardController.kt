package com.openpointer.app.input

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.openpointer.app.connection.ConnectionManager
import com.openpointer.app.protocol.ModifierName
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class KeyboardController(private val connection: ConnectionManager) {
    fun press(key: String, modifiers: List<ModifierName> = emptyList()) {
        connection.sendKey(key, modifiers)
    }

    fun enter() = press("ENTER")
    fun backspace() = press("BACKSPACE")
    fun space() = press("SPACE")

    fun typeCharacters(text: String) {
        if (text.isEmpty()) return
        if (text.all { it == '\n' || it == '\r' }) {
            enter()
            return
        }
        if (text.all { it.isWhitespace() }) {
            repeat(text.length) { space() }
            return
        }
        connection.sendTypedText(text)
    }

    fun sendPhoto(bitmap: Bitmap) {
        val data = PhotoPayload.jpeg(bitmap) ?: return
        connection.sendImage(data)
    }

    fun sendPhoto(bytes: ByteArray) {
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return
        sendPhoto(bitmap)
    }

    /// Command-Space on a Mac. The Windows key on a PC. The Super key on Linux.
    /// An older Mac companion does not report its platform, so that case uses
    /// the Mac combination.
    fun openSearch() {
        if (connection.computerPlatform == "windows" || connection.computerPlatform == "linux") {
            connection.sendKey("META")
        } else {
            connection.sendKey("SPACE", listOf(ModifierName.Meta))
        }
    }
}

object PhotoPayload {
    fun jpeg(image: Bitmap): ByteArray? {
        val maxSide = 1600f
        if (image.width <= 0 || image.height <= 0) return null
        val scale = min(1f, maxSide / max(image.width, image.height).toFloat())
        val width = max(1, (image.width * scale).roundToInt())
        val height = max(1, (image.height * scale).roundToInt())
        val rendered = if (width == image.width && height == image.height) {
            image
        } else {
            Bitmap.createScaledBitmap(image, width, height, true)
        }
        var quality = 76
        var data = compress(rendered, quality)
        while (data.size > 1_250_000 && quality > 38) {
            quality -= 12
            data = compress(rendered, quality)
        }
        return data
    }

    private fun compress(bitmap: Bitmap, quality: Int): ByteArray {
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)
        return out.toByteArray()
    }
}
