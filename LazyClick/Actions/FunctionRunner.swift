import AppKit
import CoreGraphics
import Foundation
import LazyClickCore
import Synchronization

/// Executes resolved actions and owns their press/release lifetime. Callers resolve
/// only on key-down; ending a trigger always uses the action captured at begin.
@MainActor
final class FunctionRunner {
    private let pointer: PointerEngine
    private let voiceQueue = DispatchQueue(label: "com.kxq.LazyClick.voice")
    private var dictating = false
    private var active: [InputTrigger: MappingAction] = [:]
    private var repeatState: (trigger: InputTrigger, action: MappingAction)?
    private var repeatTimer: Timer?
    var onVoiceNote: ((String) -> Void)?

    init(pointer: PointerEngine) {
        self.pointer = pointer
    }

    func begin(_ action: MappingAction, for trigger: InputTrigger) {
        if active[trigger] != nil { end(trigger) }
        active[trigger] = action
        performOneShot(action)
        if Self.repeats(action) { armRepeat(action, for: trigger) }
        switch action {
        case .mouse(.leftClick): pointer.setButton(.left, down: true)
        case .mouse(.rightClick): pointer.setButton(.right, down: true)
        case .mouse(.middleClick): postMouseButton(.center, down: true)
        case .voiceInput: performVoice(.began)
        default: break
        }
    }

    func end(_ trigger: InputTrigger) {
        guard let action = active.removeValue(forKey: trigger) else { return }
        if repeatState?.trigger == trigger { stopRepeat() }
        switch action {
        case .mouse(.leftClick): pointer.setButton(.left, down: false)
        case .mouse(.rightClick): pointer.setButton(.right, down: false)
        case .mouse(.middleClick): postMouseButton(.center, down: false)
        case .voiceInput: performVoice(.ended)
        default: break
        }
    }

    func cancel() {
        let needsMiddleUp = active.values.contains { $0 == .mouse(.middleClick) }
        active.removeAll()
        stopRepeat()
        if dictating {
            dictating = false
            voiceQueue.async { [weak self] in
                self?.endDictation()
            }
        }
        pointer.releaseAll()
        if needsMiddleUp { postMouseButton(.center, down: false) }
    }

    private static func repeats(_ action: MappingAction) -> Bool {
        switch action {
        case .repeatingShortcut: true
        case .mouse(let mouse): mouse.repeatsWhileHeld
        case .media(let media): media.repeatsWhileHeld
        default: false
        }
    }

    private func performOneShot(_ action: MappingAction) {
        switch action {
        case .mouse(let mouse):
            switch mouse {
            case .doubleClick: postDoubleClick()
            case .scrollUp: postScroll(wheel1: 120, wheel2: 0)
            case .scrollDown: postScroll(wheel1: -120, wheel2: 0)
            case .scrollLeft: postScroll(wheel1: 0, wheel2: 120)
            case .scrollRight: postScroll(wheel1: 0, wheel2: -120)
            default: break
            }
        case .shortcut(let shortcut), .repeatingShortcut(let shortcut):
            EventPoster.postShortcut(shortcut)
        case .media(let media):
            postMedia(media)
        case .voiceInput, .surface:
            break
        }
    }

    private func armRepeat(_ action: MappingAction, for trigger: InputTrigger) {
        stopRepeat()
        repeatState = (trigger, action)
        repeatTimer = Timer.scheduledTimer(
            withTimeInterval: max(NSEvent.keyRepeatDelay, 0.15), repeats: false
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.startRepeatInterval() }
        }
    }

    private func startRepeatInterval() {
        guard let repeatState else { return }
        performOneShot(repeatState.action)
        repeatTimer = Timer.scheduledTimer(
            withTimeInterval: max(NSEvent.keyRepeatInterval, 0.03), repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let repeatState = self.repeatState else { return }
                self.performOneShot(repeatState.action)
            }
        }
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatState = nil
    }

    private func postDoubleClick() {
        guard let location = EventPoster.cursorLocation() else { return }
        for count: Int64 in 1...2 {
            EventPoster.postMouse(.leftMouseDown, at: location, button: .left, clickCount: count)
            EventPoster.postMouse(.leftMouseUp, at: location, button: .left, clickCount: count)
        }
    }

    private func postMouseButton(_ button: CGMouseButton, down: Bool) {
        guard button == .center else { return }
        guard let location = EventPoster.cursorLocation() else {
            if !down {
                EventPoster.postMouse(.otherMouseUp, at: .zero, button: button)
            }
            return
        }
        EventPoster.postMouse(
            down ? .otherMouseDown : .otherMouseUp,
            at: location,
            button: button
        )
    }

    private func postScroll(wheel1: Int32, wheel2: Int32) {
        EventPoster.postScroll(
            wheel1: wheel1,
            wheel2: wheel2,
            scrollPhase: 0,
            momentumPhase: 0
        )
    }

    private func postMedia(_ media: MediaAction) {
        let code: Int =
            switch media {
            case .volumeUp: 0
            case .volumeDown: 1
            case .brightnessUp: 2
            case .brightnessDown: 3
            case .mute: 7
            case .playPause: 16
            case .nextTrack: 17
            case .previousTrack: 18
            }
        EventPoster.postMediaKey(code, down: true)
        EventPoster.postMediaKey(code, down: false)
    }

    private func performVoice(_ phase: InputPhase) {
        switch phase {
        case .began:
            guard !dictating else { return }
            dictating = true
            onVoiceNote?("正在听写")
            voiceQueue.async { [weak self] in
                self?.beginDictation()
            }
        case .ended:
            guard dictating else { return }
            dictating = false
            voiceQueue.async { [weak self] in
                self?.endDictation()
            }
        }
    }

    private nonisolated func beginDictation() {
        guard !SystemDictation.frontmostIsThisApp else {
            publish("请先点进要输入的文本框")
            return
        }
        let inputReady = AudioInput.useRemoteMicrophoneIfPresent()
        DictationMicrophone.useLazyClick()
        ControlDoublePress.perform()
        VoiceSession.arm()
        publish(inputReady ? "正在听写 · LazyClick Mic" : "没有找到 LazyClick Mic，请在设置中安装语音组件")
    }

    private nonisolated func endDictation() {
        if VoiceSession.disarm() {
            ControlDoublePress.perform()
        }
        DictationMicrophone.restore()
        AudioInput.restoreDefaultInput()
        publish("已结束")
    }

    private nonisolated func publish(_ note: String) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.onVoiceNote?(note)
            }
        }
    }
}

/// Whether this hold already sent the start gesture. Release must not send it again.
private nonisolated enum VoiceSession {
    private static let armed = Mutex(false)

    static func arm() {
        armed.withLock { $0 = true }
    }

    static func disarm() -> Bool {
        armed.withLock { armed in
            let value = armed
            armed = false
            return value
        }
    }
}

extension SystemDictation.Failure {
    var message: String {
        switch self {
        case .needsAccessibility: "听写需要\(PrivacyPermission.postingEventsTitle)权限"
        case .needsTextField: "请先点进要输入的文本框，并打开系统听写"
        case .unavailable: "当前应用没有「开始听写」"
        }
    }
}
