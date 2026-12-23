package com.openpointer.app.input

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.WindowManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.openpointer.app.connection.ConnectionManager
import com.openpointer.app.settings.SettingsStore
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

class AirMouseController(
    context: Context,
    private val settings: SettingsStore,
    private val connection: ConnectionManager,
) : SensorEventListener {
    var isClutching by mutableStateOf(false)
        private set

    private val appContext = context.applicationContext
    private val sensors = appContext.getSystemService(SensorManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val lock = Any()
    private var lastTimestampNs: Long? = null
    private var filteredDX = 0.0
    private var filteredDY = 0.0
    private var pausedUntilStill = false
    private var started = false
    private var clutchEngaged = false
    private var motionPaused = false
    private var screenUp = Vec3(0.0, 1.0, 0.0)
    private var gravity = Vec3(0.0, 0.0, -1.0)
    private var gyro = Vec3(0.0, 0.0, 0.0)
    private var magnetic = Vec3(0.0, 0.0, 0.0)
    private var rotationMatrix: FloatArray? = null
    private var latestAim: Vec3? = null

    fun refreshInterfaceOrientation() {
        refreshScreenUp()
    }

    fun start() {
        refreshScreenUp()
        val gyroSensor = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE) ?: return
        val gravitySensor = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            ?: return
        if (started) return
        started = true
        synchronized(lock) { lastTimestampNs = null }
        sensors.registerListener(this, gravitySensor, SensorManager.SENSOR_DELAY_GAME)
        sensors.registerListener(this, gyroSensor, SensorManager.SENSOR_DELAY_GAME)
        sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
        sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
    }

    fun currentAim(): Vec3? = synchronized(lock) { latestAim }

    fun noteMachineSwitch() {
        synchronized(lock) {
            pausedUntilStill = true
            lastTimestampNs = null
            filteredDX = 0.0
            filteredDY = 0.0
        }
    }

    fun setClutch(engaged: Boolean) {
        if (engaged) {
            refreshScreenUp()
            start()
        }
        var changed = false
        synchronized(lock) {
            changed = clutchEngaged != engaged
            clutchEngaged = engaged
            if (engaged && changed) {
                filteredDX = 0.0
                filteredDY = 0.0
            }
            if (!engaged) motionPaused = false
        }
        if (!changed) return
        main.post { isClutching = engaged }
    }

    fun setMotionPaused(paused: Boolean) {
        synchronized(lock) {
            if (motionPaused == paused) return
            motionPaused = paused
            filteredDX = 0.0
            filteredDY = 0.0
            lastTimestampNs = null
        }
    }

    fun recenter() {
        synchronized(lock) {
            pausedUntilStill = true
            lastTimestampNs = null
            filteredDX = 0.0
            filteredDY = 0.0
        }
    }

    fun calibrate() = recenter()

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_GRAVITY, Sensor.TYPE_ACCELEROMETER -> {
                gravity = Vec3(event.values[0].toDouble(), event.values[1].toDouble(), event.values[2].toDouble())
            }
            Sensor.TYPE_GYROSCOPE -> {
                gyro = Vec3(event.values[0].toDouble(), event.values[1].toDouble(), event.values[2].toDouble())
                process(event.timestamp)
            }
            Sensor.TYPE_MAGNETIC_FIELD -> {
                magnetic = Vec3(event.values[0].toDouble(), event.values[1].toDouble(), event.values[2].toDouble())
            }
            Sensor.TYPE_ROTATION_VECTOR -> {
                val matrix = FloatArray(9)
                SensorManager.getRotationMatrixFromVector(matrix, event.values)
                synchronized(lock) { rotationMatrix = matrix }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun process(timestampNs: Long) {
        val sendX: Double
        val sendY: Double
        synchronized(lock) {
            val engaged = clutchEngaged
            val paused = motionPaused
            val pointing = screenUp
            currentSample(pointing)?.let { sample ->
                latestAim = AimMath.blend(latestAim, sample, 0.16)
            }
            if (!engaged || paused) {
                lastTimestampNs = timestampNs
                return
            }
            val omega = gyro
            val gyroLength = omega.length()
            if (pausedUntilStill) {
                if (gyroLength < 0.08) {
                    pausedUntilStill = false
                    lastTimestampNs = timestampNs
                }
                return
            }
            val last = lastTimestampNs
            if (last == null) {
                lastTimestampNs = timestampNs
                return
            }
            val rawDt = (timestampNs - last) / 1_000_000_000.0
            lastTimestampNs = timestampNs
            if (rawDt <= 0.0) return
            val dt = min(rawDt, 1.0 / 30.0)
            val rates = pointerRates(gravity, omega, pointing)
            val yaw = deadZone(rates.first, settings.deadZone)
            val pitch = deadZone(rates.second, settings.deadZone)
            val gain = 3_600.0 * settings.sensitivity
            var dx = ballistics(yaw, dt, gain, settings.acceleration)
            var dy = ballistics(pitch, dt, gain, settings.acceleration)
            if (settings.invertX) dx = -dx
            if (settings.invertY) dy = -dy
            val alpha = min(max(1.0 - settings.smoothing, 0.18), 1.0)
            filteredDX = filteredDX * (1 - alpha) + dx * alpha
            filteredDY = filteredDY * (1 - alpha) + dy * alpha
            sendX = filteredDX
            sendY = filteredDY
        }
        if (sendX.isFinite() && sendY.isFinite()) {
            connection.sendMouseMove(sendX, sendY)
        }
    }

    private fun currentSample(pointing: Vec3): Vec3? {
        rotationMatrix?.let { matrix ->
            AimMath.pointingVector(matrix, pointing)?.let { return it }
        }
        return AimMath.pointingVector(gravity, magnetic, pointing)
    }

    private fun refreshScreenUp() {
        val apply = {
            val axis = screenUpAxis(currentRotation())
            if (axis != null) {
                synchronized(lock) {
                    val changed = screenUp != axis
                    screenUp = axis
                    if (changed) {
                        filteredDX = 0.0
                        filteredDY = 0.0
                        lastTimestampNs = null
                        latestAim = null
                    }
                }
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) apply() else main.post(apply)
    }

    private fun currentRotation(): Int {
        val window = appContext.getSystemService(WindowManager::class.java)
        return window.defaultDisplay.rotation
    }

    companion object {
        /// Device axis that points toward the top of the screen in the current rotation.
        fun screenUpAxis(rotation: Int): Vec3? = when (rotation) {
            Surface.ROTATION_0 -> Vec3(0.0, 1.0, 0.0)
            Surface.ROTATION_180 -> Vec3(0.0, -1.0, 0.0)
            Surface.ROTATION_90 -> Vec3(-1.0, 0.0, 0.0)
            Surface.ROTATION_270 -> Vec3(1.0, 0.0, 0.0)
            else -> null
        }

        fun pointerRates(gravity: Vec3, rotation: Vec3, pointing: Vec3): Pair<Double, Double> {
            val gravityLength = gravity.length()
            if (gravityLength <= 0.35) return 0.0 to 0.0
            val down = gravity / gravityLength
            val up = -down
            var right = up.cross(pointing)
            val rightLength = right.length()
            right = if (rightLength < 0.12) {
                val fallback = pointing.cross(Vec3(0.0, 0.0, 1.0))
                val fallbackLength = fallback.length()
                if (fallbackLength > 0.12) fallback / fallbackLength else Vec3(1.0, 0.0, 0.0)
            } else {
                right / rightLength
            }
            return rotation.dot(down) to rotation.dot(right)
        }

        fun deadZone(value: Double, threshold: Double): Double {
            val magnitude = abs(value)
            if (magnitude <= threshold) return 0.0
            return kotlin.math.sign(value) * (magnitude - threshold)
        }

        fun ballistics(rate: Double, dt: Double, gain: Double, acceleration: Double): Double {
            val speed = abs(rate)
            if (speed <= 0.0) return 0.0
            val excess = max(0.0, speed - 0.10)
            val curve = 1.0 + max(0.35, acceleration) * (0.75 * excess + 1.15 * excess * excess)
            return kotlin.math.sign(rate) * (speed * curve * dt * gain)
        }
    }
}

data class Vec3(val x: Double, val y: Double, val z: Double) {
    fun length() = sqrt(x * x + y * y + z * z)
    operator fun plus(other: Vec3) = Vec3(x + other.x, y + other.y, z + other.z)
    operator fun unaryMinus() = Vec3(-x, -y, -z)
    operator fun times(scale: Double) = Vec3(x * scale, y * scale, z * scale)
    operator fun div(scale: Double) = Vec3(x / scale, y / scale, z / scale)
    fun dot(other: Vec3) = x * other.x + y * other.y + z * other.z
    fun cross(other: Vec3) = Vec3(
        y * other.z - z * other.y,
        z * other.x - x * other.z,
        x * other.y - y * other.x,
    )
}
