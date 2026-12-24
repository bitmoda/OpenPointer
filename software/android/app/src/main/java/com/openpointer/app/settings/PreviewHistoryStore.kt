package com.openpointer.app.settings

import android.content.Context
import com.openpointer.app.protocol.TextInsertMode
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

data class PreviewHistoryItem(
    val id: String,
    val text: String,
    val mode: TextInsertMode,
    val updatedAt: Long,
)

class PreviewHistoryStore(context: Context) {
    private val prefs = context.getSharedPreferences("openpointer", Context.MODE_PRIVATE)
    private val limit = 40

    var items: List<PreviewHistoryItem> = load()
        private set
    var onChange: (() -> Unit)? = null

    fun item(id: String): PreviewHistoryItem? = items.firstOrNull { it.id == id }

    fun upsert(id: String?, text: String, mode: TextInsertMode): String? {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) {
            return id
        }
        val now = System.currentTimeMillis()
        val existing = id?.let { current -> items.firstOrNull { it.id == current } }
        val next = if (existing != null) {
            existing.copy(text = trimmed, mode = mode, updatedAt = now)
        } else {
            PreviewHistoryItem(UUID.randomUUID().toString(), trimmed, mode, now)
        }
        items = (listOf(next) + items.filter { it.id != next.id }).take(limit)
        save()
        onChange?.invoke()
        return next.id
    }

    fun remove(id: String) {
        items = items.filter { it.id != id }
        save()
        onChange?.invoke()
    }

    private fun load(): List<PreviewHistoryItem> {
        val raw = prefs.getString("previewHistory", null) ?: return emptyList()
        return runCatching {
            val array = JSONArray(raw)
            buildList {
                for (index in 0 until array.length()) {
                    val obj = array.getJSONObject(index)
                    add(
                        PreviewHistoryItem(
                            id = obj.getString("id"),
                            text = obj.getString("text"),
                            mode = if (obj.optString("mode") == "replace") TextInsertMode.Replace else TextInsertMode.Type,
                            updatedAt = obj.optLong("updatedAt"),
                        ),
                    )
                }
            }
        }.getOrDefault(emptyList())
    }

    private fun save() {
        val array = JSONArray()
        items.forEach { item ->
            array.put(
                JSONObject()
                    .put("id", item.id)
                    .put("text", item.text)
                    .put("mode", if (item.mode == TextInsertMode.Replace) "replace" else "type")
                    .put("updatedAt", item.updatedAt),
            )
        }
        prefs.edit().putString("previewHistory", array.toString()).apply()
    }
}
