import CoreAudio
import Foundation

final class MacAudioController: @unchecked Sendable {
    private let lock = NSLock()
    private var restoreMuted: Bool?
    private var restoreVolume: Float32?

    func setSessionMuted(_ muted: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if muted {
            if restoreMuted == nil, restoreVolume == nil {
                if let current = Self.readMuted() {
                    restoreMuted = current
                } else {
                    restoreVolume = Self.readVolume()
                }
            }
            if Self.writeMuted(true) {
                return
            }
            if restoreVolume != nil {
                Self.writeVolume(0)
            }
        } else {
            if let previous = restoreMuted {
                Self.writeMuted(previous)
            } else if let volume = restoreVolume {
                Self.writeVolume(volume)
            } else {
                Self.writeMuted(false)
            }
            restoreMuted = nil
            restoreVolume = nil
        }
    }

    func restoreIfNeeded() {
        setSessionMuted(false)
    }

    private static func defaultOutput() -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &device
        )
        return status == noErr && device != 0 ? device : nil
    }

    private static func readMuted() -> Bool? {
        guard let device = defaultOutput() else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = muteAddress
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value != 0
    }

    private static func writeMuted(_ muted: Bool) -> Bool {
        guard let device = defaultOutput() else { return false }
        var value: UInt32 = muted ? 1 : 0
        var address = muteAddress
        return AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &value
        ) == noErr
    }

    private static func readVolume() -> Float32? {
        guard let device = defaultOutput() else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = volumeAddress
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    private static func writeVolume(_ volume: Float32) {
        guard let device = defaultOutput() else { return }
        var value = max(0, min(volume, 1))
        var address = volumeAddress
        AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &value
        )
    }

    private static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
