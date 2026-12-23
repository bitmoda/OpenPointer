package com.openpointer.app.settings

import android.content.Context
import com.openpointer.app.input.AimMath
import com.openpointer.app.protocol.FocusTarget
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.sqrt

data class SavedFocusFavorite(
    val key: String,
    val app: String,
    val detail: String,
    val icon: ByteArray?,
)

data class AimPose(
    val x: Double,
    val y: Double,
    val z: Double,
) {
    companion object {
        fun from(x: Double, y: Double, z: Double): AimPose {
            val length = sqrt(x * x + y * y + z * z)
            return if (length > 0.0001) AimPose(x / length, y / length, z / length) else AimPose(0.0, 1.0, 0.0)
        }
    }
}

data class SavedComputer(
    val computerId: String,
    val name: String,
    val host: String,
    val port: Int,
    val authToken: String,
    val hosts: List<String>,
    val platform: String = "",
    val aim: AimPose? = null,
    val aimFrame: String = "",
) {
    val hasFusedAim: Boolean get() = aim != null && aimFrame == AimMath.frameName
}

class SettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("openpointer", Context.MODE_PRIVATE)

    var savedComputers: List<SavedComputer> = emptyList()
        private set
    var activeComputerId: String = ""
        private set
    val savedComputer: SavedComputer?
        get() = savedComputers.firstOrNull { it.computerId == activeComputerId } ?: savedComputers.firstOrNull()
    var sensitivity: Double = prefs.floatOr("sensitivity", 1.0)
        private set
    var acceleration: Double = prefs.floatOr("acceleration", 1.0)
        private set
    var smoothing: Double = prefs.floatOr("smoothing", 0.36)
        private set
    var deadZone: Double = prefs.floatOr("deadZone", 0.03)
        private set
    var invertX: Boolean = prefs.getBoolean("invertX", false)
        private set
    var invertY: Boolean = prefs.getBoolean("invertY", false)
        private set
    var rightHanded: Boolean = if (prefs.contains("rightHanded")) prefs.getBoolean("rightHanded", true) else true
        private set
    var focusFavorites: List<SavedFocusFavorite> = emptyList()
        private set
    var pendingFocusReset: Boolean = false
        private set
    val clientId: String
    var onChange: (() -> Unit)? = null

    val hasSavedComputer: Boolean get() = savedComputers.isNotEmpty()
    val calibratedComputers: List<SavedComputer> get() = savedComputers.filter { it.hasFusedAim }
    val needsPointingCalibration: Boolean
        get() = savedComputers.size > 1 && savedComputers.any { !it.hasFusedAim }

    private var lastCompanionBuildStamp = prefs.getString("lastCompanionBuildStamp", "") ?: ""
    private var favoritesByComputer = mutableMapOf<String, List<SavedFocusFavorite>>()
    private var companionBuildStamps = mutableMapOf<String, String>()

    init {
        val existing = prefs.getString("clientId", null)
        clientId = if (!existing.isNullOrEmpty()) {
            existing
        } else {
            UUID.randomUUID().toString().also { prefs.edit().putString("clientId", it).apply() }
        }

        savedComputers = readComputers()
        val storedActive = prefs.getString("activeComputerId", "") ?: ""
        activeComputerId = if (savedComputers.any { it.computerId == storedActive }) {
            storedActive
        } else {
            savedComputers.firstOrNull()?.computerId ?: ""
        }

        val stamp = AppBuildStamp.current(context)
        val lastStamp = prefs.getString("lastAppBuildStamp", "") ?: ""
        if (lastStamp != stamp) {
            prefs.edit()
                .putString("lastAppBuildStamp", stamp)
                .putBoolean("pendingFocusReset", true)
                .remove("focusFavorites")
                .remove("focusFavoritesByComputer")
                .apply()
            pendingFocusReset = true
            favoritesByComputer = mutableMapOf()
            focusFavorites = emptyList()
        } else {
            pendingFocusReset = prefs.getBoolean("pendingFocusReset", false)
            favoritesByComputer = readFavoritesByComputer().toMutableMap()
            if (favoritesByComputer.isEmpty()) {
                val legacy = readFavorites()
                val computerId = savedComputers.firstOrNull()?.computerId
                if (legacy.isNotEmpty() && !computerId.isNullOrEmpty()) {
                    favoritesByComputer[computerId] = legacy
                }
            }
            focusFavorites = favoritesByComputer[activeComputerId].orEmpty()
        }
        companionBuildStamps = readStamps().toMutableMap()
        lastCompanionBuildStamp = companionBuildStamps[activeComputerId] ?: lastCompanionBuildStamp
    }

    fun setSensitivity(value: Double) { sensitivity = value; prefs.edit().putFloat("sensitivity", value.toFloat()).apply(); onChange?.invoke() }
    fun setAcceleration(value: Double) { acceleration = value; prefs.edit().putFloat("acceleration", value.toFloat()).apply(); onChange?.invoke() }
    fun setSmoothing(value: Double) { smoothing = value; prefs.edit().putFloat("smoothing", value.toFloat()).apply(); onChange?.invoke() }
    fun setDeadZone(value: Double) { deadZone = value; prefs.edit().putFloat("deadZone", value.toFloat()).apply(); onChange?.invoke() }
    fun setInvertX(value: Boolean) { invertX = value; prefs.edit().putBoolean("invertX", value).apply(); onChange?.invoke() }
    fun setInvertY(value: Boolean) { invertY = value; prefs.edit().putBoolean("invertY", value).apply(); onChange?.invoke() }
    fun setRightHanded(value: Boolean) { rightHanded = value; prefs.edit().putBoolean("rightHanded", value).apply(); onChange?.invoke() }

    fun markFocusResetSent() {
        if (!pendingFocusReset) return
        pendingFocusReset = false
        prefs.edit().putBoolean("pendingFocusReset", false).apply()
    }

    fun applyCompanionBuildStamp(stamp: String) {
        if (stamp.isEmpty()) return
        val previous = companionBuildStamps[activeComputerId].orEmpty()
        if (stamp == previous) return
        if (previous.isNotEmpty()) {
            focusFavorites = emptyList()
            persistFavorites()
        }
        companionBuildStamps[activeComputerId] = stamp
        lastCompanionBuildStamp = stamp
        writeStamps()
        prefs.edit().putString("lastCompanionBuildStamp", stamp).apply()
        onChange?.invoke()
    }

    fun toggleFocusFavorite(target: FocusTarget) {
        val identity = target.identity
        if (identity.isEmpty()) return
        val next = focusFavorites.toMutableList()
        val index = next.indexOfFirst { it.key == identity }
        if (index >= 0) {
            next.removeAt(index)
        } else if (next.size < 6) {
            next.add(SavedFocusFavorite(identity, target.app, target.detail, target.icon))
        }
        focusFavorites = next
        persistFavorites()
        onChange?.invoke()
    }

    fun remember(computerId: String, name: String, host: String, hosts: List<String>, port: Int, auth: String, platform: String = "") {
        val ordered = hosts.filter { it.isNotEmpty() }.toMutableList()
        if (host.isNotEmpty()) {
            ordered.removeAll { it == host }
            ordered.add(0, host)
        }
        val previous = savedComputers.firstOrNull { it.computerId == computerId }
        val computer = SavedComputer(computerId, name, host, port, auth, ordered, platform, previous?.aim, previous?.aimFrame ?: "")
        val next = savedComputers.toMutableList()
        val index = next.indexOfFirst { it.computerId == computerId }
        if (index >= 0) next[index] = computer else next.add(computer)
        savedComputers = next
        persistFavorites()
        activeComputerId = computerId
        loadFavorites(computerId)
        writeComputers()
        onChange?.invoke()
    }

    fun forgetComputer() {
        forgetComputer(activeComputerId)
    }

    fun forgetComputer(id: String) {
        persistFavorites()
        savedComputers = savedComputers.filterNot { it.computerId == id }
        favoritesByComputer.remove(id)
        companionBuildStamps.remove(id)
        if (activeComputerId == id) {
            activeComputerId = savedComputers.firstOrNull()?.computerId ?: ""
            loadFavorites(activeComputerId)
        }
        writeComputers()
        persistFavorites()
        writeStamps()
        onChange?.invoke()
    }

    fun selectComputer(id: String) {
        if (savedComputers.none { it.computerId == id }) return
        if (activeComputerId != id) persistFavorites()
        activeComputerId = id
        loadFavorites(id)
        prefs.edit().putString("activeComputerId", activeComputerId).apply()
        onChange?.invoke()
    }

    fun renameSavedComputer(name: String) {
        renameComputer(activeComputerId, name)
    }

    fun renameComputer(id: String, name: String) {
        val index = savedComputers.indexOfFirst { it.computerId == id }
        if (index < 0) return
        val computer = savedComputers[index]
        if (computer.name == name) return
        savedComputers = savedComputers.toMutableList().also { it[index] = computer.copy(name = name) }
        writeComputers()
        onChange?.invoke()
    }

    fun setAim(pose: AimPose, computerId: String) {
        val index = savedComputers.indexOfFirst { it.computerId == computerId }
        if (index < 0) return
        savedComputers = savedComputers.toMutableList().also {
            it[index] = savedComputers[index].copy(aim = pose, aimFrame = AimMath.frameName)
        }
        writeComputers()
        onChange?.invoke()
    }

    fun computer(id: String): SavedComputer? = savedComputers.firstOrNull { it.computerId == id }

    private fun loadFavorites(computerId: String) {
        lastCompanionBuildStamp = companionBuildStamps[computerId].orEmpty()
        focusFavorites = favoritesByComputer[computerId].orEmpty()
    }

    private fun persistFavorites() {
        if (activeComputerId.isNotEmpty()) {
            favoritesByComputer[activeComputerId] = focusFavorites
        }
        writeFavoritesByComputer()
    }

    private fun writeComputers() {
        val editor = prefs.edit()
        if (savedComputers.isEmpty()) {
            editor.remove("savedComputers").remove("savedComputer").remove("activeComputerId")
        } else {
            val array = JSONArray()
            savedComputers.forEach { array.put(computerJson(it)) }
            editor.putString("savedComputers", array.toString())
            editor.putString("activeComputerId", activeComputerId)
            editor.remove("savedComputer")
        }
        editor.apply()
    }

    private fun readComputers(): List<SavedComputer> {
        val rawList = prefs.getString("savedComputers", null)
        if (!rawList.isNullOrEmpty()) {
            val array = runCatching { JSONArray(rawList) }.getOrNull() ?: return emptyList()
            return buildList {
                for (i in 0 until array.length()) {
                    array.optJSONObject(i)?.let { parseComputer(it) }?.let(::add)
                }
            }
        }
        val legacy = prefs.getString("savedComputer", null) ?: return emptyList()
        val json = runCatching { JSONObject(legacy) }.getOrNull() ?: return emptyList()
        val computer = parseComputer(json) ?: return emptyList()
        prefs.edit().putString("savedComputers", JSONArray().put(computerJson(computer)).toString()).apply()
        return listOf(computer)
    }

    private fun computerJson(computer: SavedComputer): JSONObject {
        val json = JSONObject()
            .put("computerId", computer.computerId)
            .put("name", computer.name)
            .put("host", computer.host)
            .put("port", computer.port)
            .put("authToken", computer.authToken)
            .put("hosts", JSONArray(computer.hosts))
            .put("platform", computer.platform)
        computer.aim?.let {
            json.put("aim", JSONObject().put("x", it.x).put("y", it.y).put("z", it.z))
        }
        if (computer.aimFrame.isNotEmpty()) {
            json.put("aimFrame", computer.aimFrame)
        }
        return json
    }

    private fun parseComputer(json: JSONObject): SavedComputer? {
        val hosts = json.optJSONArray("hosts")
        val aimJson = json.optJSONObject("aim")
        return SavedComputer(
            computerId = json.optString("computerId"),
            name = json.optString("name"),
            host = json.optString("host"),
            port = json.optInt("port"),
            authToken = json.optString("authToken"),
            hosts = buildList {
                if (hosts != null) for (i in 0 until hosts.length()) add(hosts.optString(i))
            },
            platform = json.optString("platform"),
            aim = aimJson?.let { AimPose.from(it.optDouble("x"), it.optDouble("y"), it.optDouble("z")) },
            aimFrame = json.optString("aimFrame"),
        )
    }

    private fun writeFavorites() {
        persistFavorites()
    }

    private fun writeFavoritesByComputer() {
        val root = JSONObject()
        favoritesByComputer.forEach { (id, favorites) ->
            val array = JSONArray()
            favorites.forEach { favorite ->
                val item = JSONObject()
                    .put("key", favorite.key)
                    .put("app", favorite.app)
                    .put("detail", favorite.detail)
                favorite.icon?.let { item.put("icon", android.util.Base64.encodeToString(it, android.util.Base64.NO_WRAP)) }
                array.put(item)
            }
            root.put(id, array)
        }
        prefs.edit().putString("focusFavoritesByComputer", root.toString()).apply()
    }

    private fun readFavoritesByComputer(): Map<String, List<SavedFocusFavorite>> {
        val raw = prefs.getString("focusFavoritesByComputer", null) ?: return emptyMap()
        val root = runCatching { JSONObject(raw) }.getOrNull() ?: return emptyMap()
        return buildMap {
            val keys = root.keys()
            while (keys.hasNext()) {
                val id = keys.next()
                put(id, parseFavorites(root.optJSONArray(id)))
            }
        }
    }

    private fun readFavorites(): List<SavedFocusFavorite> {
        val raw = prefs.getString("focusFavorites", null) ?: return emptyList()
        return parseFavorites(runCatching { JSONArray(raw) }.getOrNull())
    }

    private fun parseFavorites(array: JSONArray?): List<SavedFocusFavorite> {
        if (array == null) return emptyList()
        return buildList {
            for (i in 0 until array.length()) {
                val item = array.optJSONObject(i) ?: continue
                val iconText = item.optString("icon")
                add(
                    SavedFocusFavorite(
                        key = item.optString("key"),
                        app = item.optString("app"),
                        detail = item.optString("detail"),
                        icon = if (iconText.isEmpty()) null else android.util.Base64.decode(iconText, android.util.Base64.DEFAULT),
                    )
                )
            }
        }
    }

    private fun writeStamps() {
        val json = JSONObject()
        companionBuildStamps.forEach { (id, stamp) -> json.put(id, stamp) }
        prefs.edit().putString("companionBuildStamps", json.toString()).apply()
    }

    private fun readStamps(): Map<String, String> {
        val raw = prefs.getString("companionBuildStamps", null) ?: return emptyMap()
        val json = runCatching { JSONObject(raw) }.getOrNull() ?: return emptyMap()
        return buildMap {
            val keys = json.keys()
            while (keys.hasNext()) {
                val id = keys.next()
                put(id, json.optString(id))
            }
        }
    }
}

private fun android.content.SharedPreferences.floatOr(key: String, fallback: Double): Double {
    return if (contains(key)) getFloat(key, fallback.toFloat()).toDouble() else fallback
}

object AppBuildStamp {
    fun current(context: Context): String {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val modified = context.packageManager.getApplicationInfo(context.packageName, 0).sourceDir
            ?.let { java.io.File(it).lastModified() } ?: 0L
        return "${info.versionName}.${info.longVersionCode}.${modified / 1000}"
    }
}
