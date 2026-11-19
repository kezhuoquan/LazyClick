import CoreAudio
import Foundation
import Synchronization

/// Switches the default input to the remote's microphone when macOS actually exposes one.
nonisolated enum AudioInput {
    private static let savedDefault = Mutex<AudioDeviceID?>(nil)

    /// Returns true when a remote microphone was selected.
    static func useRemoteMicrophoneIfPresent() -> Bool {
        guard let remote = remoteMicrophone() else { return false }
        let current = defaultInput()
        guard current != remote else { return true }
        savedDefault.withLock { $0 = current }
        setDefault(remote)
        return true
    }

    static func restoreDefaultInput() {
        let saved = savedDefault.withLock { saved -> AudioDeviceID? in
            let value = saved
            saved = nil
            return value
        }
        guard let saved, saved != 0 else { return }
        setDefault(saved)
    }

    static var lazyClickMicAvailable: Bool {
        remoteMicrophone() != nil
    }

    private static func remoteMicrophone() -> AudioDeviceID? {
        let devices = inputDevices()
        if let match = devices.first(where: { name(of: $0).localizedCaseInsensitiveContains("LazyClick Mic") }) {
            return match
        }
        return devices.first { id in
            let lowered = name(of: id).lowercased()
            return lowered.contains("siri remote")
                || lowered.contains("apple tv remote")
                || lowered.contains("siriremote")
        }
    }

    private static func inputDevices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.filter(hasInputStream)
    }

    private static func hasInputStream(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func defaultInput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    private static func setDefault(_ id: AudioDeviceID) {
        var id = id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &id)
    }

    private static func name(of id: AudioDeviceID) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr,
              let name else { return "" }
        return name.takeRetainedValue() as String
    }
}

/// Keyboard → Dictation → Microphone source. This is not the Sound input device.
///
/// The working selection is stored as `DictationIMMicrophoneIdentifier` in
/// `com.apple.speech.recognition.AppleSpeechRecognition.prefs`. DictationIM
/// rereads it when told the microphone changed.
nonisolated enum DictationMicrophone {
    private static let suite = "com.apple.speech.recognition.AppleSpeechRecognition.prefs"
    private static let identifierKey = "DictationIMMicrophoneIdentifier"
    private static let nameKey = "DictationIMMicrophoneName"
    private static let lazyClickIdentifier = "LazyClickMic_UID"
    private static let lazyClickName = "LazyClick Mic"
    private static let changed = "DictationIMNotificationMicrophoneChanged"
    private static let saved = Mutex<Saved?>(nil)

    private struct Saved: Sendable {
        var identifier: String?
        var name: String?
    }

    static func useLazyClick() {
        let current = Saved(identifier: string(identifierKey), name: string(nameKey))
        saved.withLock { slot in
            if slot == nil { slot = current }
        }
        set(identifierKey, lazyClickIdentifier)
        set(nameKey, lazyClickName)
        publish()
    }

    static func restore() {
        let previous = saved.withLock { slot -> Saved? in
            let value = slot
            slot = nil
            return value
        }
        guard let previous else { return }
        set(identifierKey, previous.identifier)
        set(nameKey, previous.name)
        publish()
    }

    private static func string(_ key: String) -> String? {
        CFPreferencesCopyAppValue(key as CFString, suite as CFString) as? String
    }

    private static func set(_ key: String, _ value: String?) {
        CFPreferencesSetAppValue(key as CFString, value as CFString?, suite as CFString)
    }

    private static func publish() {
        CFPreferencesAppSynchronize(suite as CFString)
        let name = CFNotificationName(changed as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDistributedCenter(), name, nil, nil, true)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }
}
