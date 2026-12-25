import CoreAudio
import Foundation

/// Whether another app is playing sound, such as a video, that an open
/// microphone would hear. A conversation then takes only what starts with
/// Starfall's name, so a video never gives it a request.
enum OtherAudio {
    static var playing: Bool {
        guard #available(macOS 14.4, *) else { return false }
        let own = getpid()
        return objects(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).contains { process in
            guard let pid: pid_t = value(process, kAudioProcessPropertyPID), pid != own,
                  let running: UInt32 = value(process, kAudioProcessPropertyIsRunningOutput) else { return false }
            return running != 0
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func objects(_ of: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var at = address(selector), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(of, &at, 0, nil, &size) == noErr, size > 0 else { return [] }
        var out = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(of, &at, 0, nil, &size, &out) == noErr else { return [] }
        return Array(out.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func value<T: FixedWidthInteger>(_ of: AudioObjectID, _ selector: AudioObjectPropertySelector) -> T? {
        var at = address(selector), size = UInt32(MemoryLayout<T>.size), out = T.zero
        return AudioObjectGetPropertyData(of, &at, 0, nil, &size, &out) == noErr ? out : nil
    }
}
