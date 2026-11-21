import CoreGraphics
import Foundation
import LazyClickCore
import Synchronization

@MainActor
final class FunctionRunner {
    private let pointer: PointerEngine
    private let voiceQueue = DispatchQueue(label: "com.kxq.LazyClick.voice")
    private var dictating = false
    var onVoiceNote: ((String) -> Void)?

    init(pointer: PointerEngine) {
        self.pointer = pointer
    }

    func perform(_ function: FunctionID, phase: InputPhase) {
        switch function {
        case .leftClick:
            pointer.setButton(.left, down: phase == .began)
        case .rightClick:
            pointer.setButton(.right, down: phase == .began)
        case .voiceInput:
            performVoice(phase)
        }
    }

    func cancel() {
        if dictating {
            dictating = false
            voiceQueue.async { [weak self] in
                self?.endDictation()
            }
        }
        pointer.releaseAll()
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
        case .needsAccessibility: "听写需要辅助功能权限"
        case .needsTextField: "请先点进要输入的文本框，并打开系统听写"
        case .unavailable: "当前应用没有「开始听写」"
        }
    }
}
