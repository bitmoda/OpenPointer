package com.openpointer.app.input

import com.openpointer.app.settings.SavedComputer
import kotlin.math.acos
import kotlin.math.max
import kotlin.math.min

enum class PointingCaptureResult { Saved, NotReady, Moved }

object AimMath {
    const val frameName = "fused-v1"

    /// Rotation matrix maps device coordinates into East-North-Up.
    fun pointingVector(rotation: FloatArray, screenUp: Vec3): Vec3? {
        if (rotation.size < 9) return null
        val world = Vec3(
            rotation[0] * screenUp.x + rotation[1] * screenUp.y + rotation[2] * screenUp.z,
            rotation[3] * screenUp.x + rotation[4] * screenUp.y + rotation[5] * screenUp.z,
            rotation[6] * screenUp.x + rotation[7] * screenUp.y + rotation[8] * screenUp.z,
        )
        return normalized(world)
    }

    fun pointingVector(gravity: Vec3, magnetic: Vec3, screenUp: Vec3): Vec3? {
        val downLength = gravity.length()
        if (downLength <= 0.35) return null
        val down = gravity / downLength
        var north = magnetic + down * -magnetic.dot(down)
        val northLength = north.length()
        if (northLength <= 8.0) return null
        north /= northLength
        val up = -down
        var east = north.cross(up)
        val eastLength = east.length()
        if (eastLength <= 0.12) return null
        east /= eastLength
        north = up.cross(east)
        return normalized(Vec3(screenUp.dot(east), screenUp.dot(north), screenUp.dot(up)))
    }

    fun angle(a: Vec3, b: Vec3): Double {
        val cosine = min(1.0, max(-1.0, a.dot(b)))
        return acos(cosine)
    }

    fun normalized(vector: Vec3): Vec3? {
        val length = vector.length()
        if (length <= 0.2) return null
        return vector / length
    }

    fun blend(current: Vec3?, toward: Vec3, amount: Double): Vec3 {
        if (current == null) return toward
        return normalized(current * (1 - amount) + toward * amount) ?: toward
    }

    fun average(samples: List<Vec3>): Vec3? {
        if (samples.isEmpty()) return null
        val sum = samples.fold(Vec3(0.0, 0.0, 0.0)) { acc, sample -> acc + sample }
        return normalized(sum)
    }

    fun spread(samples: List<Vec3>, around: Vec3): Double {
        return samples.maxOfOrNull { angle(it, around) } ?: Math.PI
    }

    fun aimedMachine(aim: Vec3, computers: List<SavedComputer>): String? {
        val calibrated = computers.mapNotNull { computer ->
            if (!computer.hasFusedAim) return@mapNotNull null
            val pose = computer.aim ?: return@mapNotNull null
            Triple(computer.computerId, Vec3(pose.x, pose.y, pose.z), angle(aim, Vec3(pose.x, pose.y, pose.z)))
        }
        val best = calibrated.minByOrNull { it.third } ?: return null
        if (calibrated.size < 2) return best.first
        val separation = nearestSeparation(calibrated.map { it.second })
        val cone = max(0.28, min(0.70, separation * 0.62))
        if (best.third > cone) return null
        return best.first
    }

    fun overlappingNames(computers: List<SavedComputer>): List<String> {
        val calibrated = computers.filter { it.hasFusedAim }
        val names = linkedSetOf<String>()
        for (i in calibrated.indices) {
            for (j in i + 1 until calibrated.size) {
                val a = calibrated[i].aim ?: continue
                val b = calibrated[j].aim ?: continue
                if (angle(Vec3(a.x, a.y, a.z), Vec3(b.x, b.y, b.z)) < 0.30) {
                    names.add(calibrated[i].name)
                    names.add(calibrated[j].name)
                }
            }
        }
        return names.sorted()
    }

    private fun nearestSeparation(poses: List<Vec3>): Double {
        var nearest = Math.PI
        for (i in poses.indices) {
            for (j in i + 1 until poses.size) {
                nearest = min(nearest, angle(poses[i], poses[j]))
            }
        }
        return nearest
    }
}
