import AppKit
import LazyClickCore
import SwiftUI

struct ShortcutRecorder: View {
    var shortcut: LazyClickCore.KeyboardShortcut
    var onChange: (LazyClickCore.KeyboardShortcut) -> Void
    @State private var recording = false

    var body: some View {
        HStack(spacing: 8) {
            Text(shortcut.displayName)
                .font(.callout.monospaced())
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(AppTheme.control, in: RoundedRectangle(cornerRadius: 6))
            Button(recording ? "请按快捷键…" : "重新录制") {
                recording.toggle()
            }
            .buttonStyle(SettingsButtonStyle())
            .controlSize(.small)
            if recording {
                Button("取消") { recording = false }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }
        }
        .background(
            ShortcutEventMonitor(recording: $recording) { onChange($0) }
                .frame(width: 1, height: 1)
                .opacity(0.01)
        )
    }
}

private struct ShortcutEventMonitor: NSViewRepresentable {
    @Binding var recording: Bool
    var onChange: (LazyClickCore.KeyboardShortcut) -> Void

    final class Coordinator {
        var monitor: Any?
        var onChange: ((LazyClickCore.KeyboardShortcut) -> Void)?

        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                var modifiers: KeyboardModifiers = []
                let flags = event.modifierFlags
                if flags.contains(.command) { modifiers.insert(.command) }
                if flags.contains(.control) { modifiers.insert(.control) }
                if flags.contains(.option) { modifiers.insert(.option) }
                if flags.contains(.shift) { modifiers.insert(.shift) }
                self.onChange?(LazyClickCore.KeyboardShortcut(keyCode: event.keyCode, modifiers: modifiers))
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.onChange = { shortcut in
            onChange(shortcut)
            recording = false
        }
        return NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.onChange = { shortcut in
            onChange(shortcut)
            recording = false
        }
        if recording {
            context.coordinator.start()
        } else {
            context.coordinator.stop()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }
}
