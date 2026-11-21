import CLazyClickTouch
import Foundation

nonisolated final class TouchSession: @unchecked Sendable {
    private let bridge = LCTouchBridge()
    private let pointer: PointerEngine

    init(pointer: PointerEngine) {
        self.pointer = pointer
    }

    func start() -> String? {
        let context = Unmanaged.passUnretained(pointer).toOpaque()
        let handler: LCTouchHandler = { samples, count, context in
            guard let context else { return }
            let engine = Unmanaged<PointerEngine>.fromOpaque(context).takeUnretainedValue()
            engine.ingest(samples, count: Int(count))
        }
        guard bridge.start(handler: handler, context: context) else {
            return bridge.lastError ?? "触摸面没有启动"
        }
        return nil
    }

    func rescan() {
        bridge.rescan()
    }

    /// Sleep leaves the old touch device "running" but silent. Rescan will not replace it.
    func restart() -> String? {
        stop()
        return start()
    }

    func stop() {
        bridge.stop()
    }
}
