import CoreMotion
import Foundation
import simd

enum PointingCaptureResult {
    case saved
    case notReady
    case moved
}

enum AimMath {
    static let frameName = "fused-v1"

    /// Pointing direction of the top of the phone in Core Motion's magnetic-north frame.
    static func pointingVector(attitude: CMAttitude, screenUp: SIMD3<Double>) -> SIMD3<Double>? {
        let r = attitude.rotationMatrix
        // rotationMatrix maps the reference frame into the device frame, so the transpose
        // takes the device pointing axis back into the room frame.
        let world = SIMD3(
            r.m11 * screenUp.x + r.m21 * screenUp.y + r.m31 * screenUp.z,
            r.m12 * screenUp.x + r.m22 * screenUp.y + r.m32 * screenUp.z,
            r.m13 * screenUp.x + r.m23 * screenUp.y + r.m33 * screenUp.z
        )
        return normalized(world)
    }

    /// Fallback when fused attitude is unavailable: gravity plus a magnetic heading.
    static func pointingVector(
        gravity: CMAcceleration,
        magnetic: CMMagneticField,
        screenUp: SIMD3<Double>
    ) -> SIMD3<Double>? {
        let down = SIMD3(gravity.x, gravity.y, gravity.z)
        let downLength = simd_length(down)
        guard downLength > 0.35 else { return nil }
        let downUnit = down / downLength
        let magneticVector = SIMD3(magnetic.x, magnetic.y, magnetic.z)
        var north = magneticVector - downUnit * simd_dot(magneticVector, downUnit)
        let northLength = simd_length(north)
        guard northLength > 8 else { return nil }
        north /= northLength
        let up = -downUnit
        var east = simd_cross(north, up)
        let eastLength = simd_length(east)
        guard eastLength > 0.12 else { return nil }
        east /= eastLength
        north = simd_cross(up, east)
        return normalized(
            SIMD3(
                simd_dot(screenUp, east),
                simd_dot(screenUp, north),
                simd_dot(screenUp, up)
            )
        )
    }

    static func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let cosine = min(1, max(-1, simd_dot(a, b)))
        return acos(cosine)
    }

    static func normalized(_ vector: SIMD3<Double>) -> SIMD3<Double>? {
        let length = simd_length(vector)
        guard length > 0.2 else { return nil }
        return vector / length
    }

    static func blend(_ current: SIMD3<Double>?, toward sample: SIMD3<Double>, amount: Double) -> SIMD3<Double> {
        guard let current else { return sample }
        return normalized(current * (1 - amount) + sample * amount) ?? sample
    }

    static func average(_ samples: [SIMD3<Double>]) -> SIMD3<Double>? {
        guard !samples.isEmpty else { return nil }
        let sum = samples.reduce(SIMD3<Double>(0, 0, 0), +)
        return normalized(sum)
    }

    static func spread(_ samples: [SIMD3<Double>], around mean: SIMD3<Double>) -> Double {
        samples.map { angle($0, mean) }.max() ?? .pi
    }

    /// Closest calibrated machine, if the phone is pointing inside that machine's cone.
    static func aimedMachine(for aim: SIMD3<Double>, computers: [SavedComputer]) -> String? {
        let calibrated = computers.compactMap { computer -> (String, SIMD3<Double>, Double)? in
            guard computer.hasFusedAim, let pose = computer.aim else { return nil }
            return (computer.computerId, pose.vector, angle(aim, pose.vector))
        }
        guard let best = calibrated.min(by: { $0.2 < $1.2 }) else { return nil }
        if calibrated.count < 2 { return best.0 }
        let separation = nearestSeparation(calibrated.map(\.1))
        let cone = max(0.28, min(0.70, separation * 0.62))
        guard best.2 <= cone else { return nil }
        return best.0
    }

    static func overlappingNames(_ computers: [SavedComputer]) -> [String] {
        let calibrated = computers.filter(\.hasFusedAim)
        var names: [String] = []
        for i in calibrated.indices {
            for j in calibrated.indices where j > i {
                guard let a = calibrated[i].aim, let b = calibrated[j].aim else { continue }
                if angle(a.vector, b.vector) < 0.30 {
                    names.append(calibrated[i].name)
                    names.append(calibrated[j].name)
                }
            }
        }
        return Array(Set(names)).sorted()
    }

    private static func nearestSeparation(_ poses: [SIMD3<Double>]) -> Double {
        var nearest = Double.pi
        for i in poses.indices {
            for j in poses.indices where j > i {
                nearest = min(nearest, angle(poses[i], poses[j]))
            }
        }
        return nearest
    }
}
