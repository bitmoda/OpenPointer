package com.openpointer.app.protocol

import org.json.JSONArray
import org.json.JSONObject
import java.util.Base64

object ProtocolVersion {
    const val current = 1
}

enum class MouseButtonName(val raw: String) {
    Left("left"),
    Right("right"),
    Middle("middle");

    companion object {
        fun parse(raw: String) = entries.firstOrNull { it.raw == raw } ?: Left
    }
}

enum class ModifierName(val raw: String) {
    Ctrl("CTRL"),
    Alt("ALT"),
    Shift("SHIFT"),
    Meta("META");
}

enum class TextInsertMode(val raw: String) {
    Type("type"),
    Replace("replace");

    companion object {
        fun parse(raw: String) = if (raw == "replace") Replace else Type
    }
}

data class FocusTarget(
    val id: String,
    val key: String,
    val app: String,
    val detail: String,
    val isField: Boolean,
    val isCurrent: Boolean,
    val icon: ByteArray?,
) {
    val identity: String get() = key.ifEmpty { id }

    companion object {
        fun parse(objectJson: JSONObject): FocusTarget? {
            val id = objectJson.optString("id")
            val app = objectJson.optString("app")
            if (id.isEmpty() || app.isEmpty()) return null
            val rawKey = objectJson.optString("key")
            val iconText = objectJson.optString("icon")
            val icon = if (iconText.isNotEmpty()) {
                runCatching { Base64.getDecoder().decode(iconText) }.getOrNull()?.takeIf { it.isNotEmpty() }
            } else {
                null
            }
            return FocusTarget(
                id = id,
                key = rawKey.ifEmpty { id },
                app = app,
                detail = objectJson.optString("detail"),
                isField = objectJson.optBoolean("field"),
                isCurrent = objectJson.optBoolean("current"),
                icon = icon,
            )
        }
    }
}

sealed class Command {
    data class HelloAck(
        val ok: Boolean,
        val computerId: String,
        val computerName: String,
        val buildStamp: String,
        val platform: String,
    ) : Command()

    data class FocusTargets(val items: List<FocusTarget>) : Command()
    data class Error(val code: String, val message: String) : Command()
    data class ComputerName(val name: String) : Command()
    data object Ping : Command()
    data object Disconnect : Command()
    data object Other : Command()

    companion object {
        fun parse(text: String): Command? {
            val objectJson = runCatching { JSONObject(text) }.getOrNull() ?: return null
            return when (objectJson.optString("type")) {
                "hello_ack" -> HelloAck(
                    ok = objectJson.optBoolean("ok"),
                    computerId = objectJson.optString("computerId"),
                    computerName = objectJson.optString("computerName"),
                    buildStamp = objectJson.optString("buildStamp"),
                    platform = objectJson.optString("platform"),
                )
                "focus_targets" -> {
                    val raw = objectJson.optJSONArray("items") ?: JSONArray()
                    val items = buildList {
                        for (index in 0 until raw.length()) {
                            val item = raw.optJSONObject(index) ?: continue
                            FocusTarget.parse(item)?.let(::add)
                        }
                    }
                    FocusTargets(items)
                }
                "error" -> Error(objectJson.optString("code"), objectJson.optString("message"))
                "computer_name" -> {
                    val name = objectJson.optString("name")
                    if (name.isEmpty()) null else ComputerName(name)
                }
                "ping" -> Ping
                "disconnect" -> Disconnect
                else -> Other
            }
        }
    }
}

object ProtocolCodec {
    fun mouseMove(dx: Double, dy: Double) =
        """{"v":1,"type":"mouse_move","dx":${fmt(dx)},"dy":${fmt(dy)}}"""

    fun mouseClick(button: MouseButtonName, count: Int = 1) =
        """{"v":1,"type":"mouse_click","button":"${button.raw}","count":$count}"""

    fun tapAnchor() = """{"v":1,"type":"tap_anchor"}"""
    fun tapRestore() = """{"v":1,"type":"tap_restore"}"""
    fun tapCancel() = """{"v":1,"type":"tap_cancel"}"""

    fun mouseDown(button: MouseButtonName) =
        """{"v":1,"type":"mouse_down","button":"${button.raw}"}"""

    fun mouseUp(button: MouseButtonName) =
        """{"v":1,"type":"mouse_up","button":"${button.raw}"}"""

    fun scroll(dx: Double, dy: Double) =
        """{"v":1,"type":"scroll","dx":${fmt(dx)},"dy":${fmt(dy)}}"""

    fun text(text: String, mode: TextInsertMode = TextInsertMode.Type): String {
        return JSONObject()
            .put("v", 1)
            .put("type", "text")
            .put("text", text)
            .put("mode", mode.raw)
            .toString()
    }

    fun key(key: String, modifiers: List<ModifierName> = emptyList()): String {
        val array = JSONArray()
        modifiers.forEach { array.put(it.raw) }
        return JSONObject()
            .put("v", 1)
            .put("type", "key")
            .put("key", key)
            .put("modifiers", array)
            .toString()
    }

    fun image(jpeg: ByteArray): String {
        return JSONObject()
            .put("v", 1)
            .put("type", "image")
            .put("mime", "image/jpeg")
            .put("data", Base64.getEncoder().encodeToString(jpeg))
            .toString()
    }

    fun focusTarget(id: String): String {
        return JSONObject().put("v", 1).put("type", "focus_target").put("id", id).toString()
    }

    fun mute(on: Boolean) = """{"v":1,"type":"mute","on":$on}"""

    fun search() = """{"v":1,"type":"search"}"""

    fun hello(clientId: String, name: String, auth: String, resetFocus: Boolean, computerId: String = "", pair: Boolean = false): String {
        val objectJson = JSONObject()
            .put("v", 1)
            .put("type", "hello")
            .put("clientId", clientId)
            .put("name", name)
            .put("auth", auth)
        if (resetFocus) objectJson.put("resetFocus", true)
        if (pair) objectJson.put("pair", true)
        val id = computerId.trim()
        if (id.isNotEmpty()) objectJson.put("computerId", id)
        return objectJson.toString()
    }

    fun zoom(on: Boolean, amount: Double = 0.0): String {
        if (!on) return """{"v":1,"type":"zoom","on":false}"""
        val held = amount.coerceIn(0.0, 1.0)
        return """{"v":1,"type":"zoom","on":true,"amount":${"%.3f".format(held)}}"""
    }

    fun pong() = """{"v":1,"type":"pong"}"""

    private fun fmt(value: Double) = "%.2f".format(value)
}
