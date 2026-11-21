import AppKit
import Foundation
import LazyClickCore
import SwiftUI

@MainActor
@Observable
final class AppModel {
    enum ConnectionState: Equatable {
        case searching
        case connected(name: String)
        case permissionNeeded
    }

    var connection: ConnectionState = .searching
    var seized = false
    var pressed: Set<RemoteControl> = []
    var map: BindingMap = .recommended
    var pointerSpeed = PointerTuning.standard.speed
    var dragSensitivity = PointerTuning.standard.speed
    var dragModifier: RemoteControl? = .center
    var lastHID = ""
    var voiceNote = ""
    var voiceSetupStatus = ""
    var voiceSetupBusy = false
    var accessibilityGranted = false
    var inputMonitoringGranted = false
    var touchReady = false
    var touchError: String?

    var isConnected: Bool {
        if case .connected = connection { return true }
        return false
    }

    var statusLine: String {
        switch connection {
        case .searching: "正在寻找遥控器"
        case .connected(let name): "已连接 · \(name)"
        case .permissionNeeded: "需要输入监控权限"
        }
    }
}

@MainActor
@Observable
final class AppEnvironment {
    var model = AppModel()

    private let store = MappingStore()
    private let pointer = PointerEngine()
    private let runner: FunctionRunner
    private let hid = HIDSession()
    private let mediaKeys = MediaKeyGate()
    private let textKeys = TextKeyRepeater()
    private var textControls: Set<RemoteControl> = []
    private let touch: TouchSession
    private let dispatcher = Dispatcher()
    private var rescanTimer: Timer?
    private var powerObservers: [NSObjectProtocol] = []
    private var wakeRecovery: Task<Void, Never>?
    private var backgroundActivity: NSObjectProtocol?
    private var nudgeTimer: Timer?
    private var nudgeKey: CGKeyCode?

    init() {
        runner = FunctionRunner(pointer: pointer)
        touch = TouchSession(pointer: pointer)
        runner.onVoiceNote = { [weak self] note in
            self?.model.voiceNote = note
        }
    }

    func start() {
        apply(store.load())
        hid.onEvent = { [weak self] event in
            self?.handle(event)
        }
        hid.onStatus = { [weak self] status in
            self?.apply(status)
        }
        hid.onUnknown = { [weak self] line in
            self?.model.lastHID = line
        }
        stayResponsive()
        observePower()
        pointer.setDoubleTapGap(NSEvent.doubleClickInterval)
        mediaKeys.start()
        hid.start()
        model.touchError = touch.start()
        model.touchReady = model.touchError == nil
        refreshPermissions()
        EventPoster.rememberAppKitCursor()
        EventPoster.ensureReady()
        rescanTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.touch.rescan()
                self.mediaKeys.ensureTap()
                self.refreshPermissions()
                EventPoster.rememberAppKitCursor()
                EventPoster.ensureReady()
            }
        }
    }

    func stop() {
        wakeRecovery?.cancel()
        wakeRecovery = nil
        endResponsive()
        removePowerObservers()
        rescanTimer?.invalidate()
        rescanTimer = nil
        stopNudge()
        textKeys.release()
        runner.cancel()
        mediaKeys.stop()
        hid.stop()
        touch.stop()
    }

    func bind(_ control: RemoteControl, to function: FunctionID) {
        model.map.bind(control, to: function)
        persist()
    }

    func unbind(_ control: RemoteControl) {
        model.map.unbind(control)
        persist()
    }

    func useRecommended() {
        model.map = .recommended
        persist()
    }

    func clearBindings() {
        model.map.removeAll()
        persist()
    }

    func setSpeed(_ speed: Double) {
        model.pointerSpeed = speed
        pointer.setSpeed(speed)
        persist()
    }

    func setDragSensitivity(_ sensitivity: Double) {
        model.dragSensitivity = sensitivity
        pointer.setDragSensitivity(sensitivity)
        persist()
    }

    func setDragModifier(_ control: RemoteControl?) {
        model.dragModifier = control
        mediaKeys.setModifier(control)
        mediaKeys.cancelHold()
        pointer.notePressed(model.pressed, modifier: control)
        persist()
    }

    func refreshPermissions() {
        Permissions.refreshTrust()
        model.accessibilityGranted = Permissions.accessibilityGranted
        model.inputMonitoringGranted = Permissions.inputMonitoringGranted
    }

    func installVoiceSupport() {
        guard !model.voiceSetupBusy else { return }
        model.voiceSetupBusy = true
        model.voiceSetupStatus = "正在安装语音组件…"
        MicService.install { result in
            self.model.voiceSetupBusy = false
            switch result {
            case .success(let message):
                self.model.voiceSetupStatus = message
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    if AudioInput.lazyClickMicAvailable {
                        self.model.voiceSetupStatus = "LazyClick Mic 已就绪"
                    }
                }
            case .failure(let error):
                self.model.voiceSetupStatus = error.localizedDescription
            }
        }
    }

    private func observePower() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification)
        observe(workspace, NSWorkspace.screensDidSleepNotification)
        observe(workspace, NSWorkspace.didWakeNotification)
        observe(workspace, NSWorkspace.screensDidWakeNotification)
        observe(
            DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"))
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let sleep =
            name == NSWorkspace.willSleepNotification || name == NSWorkspace.screensDidSleepNotification
        powerObservers.append(
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if sleep {
                        self.prepareForSleep()
                    } else {
                        self.scheduleWakeRecovery()
                    }
                }
            })
    }

    private func removePowerObservers() {
        for observer in powerObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        powerObservers.removeAll()
    }

    private func prepareForSleep() {
        wakeRecovery?.cancel()
        wakeRecovery = nil
        runner.cancel()
        EventPoster.releaseStuckButtons()
    }

    private func scheduleWakeRecovery() {
        stayResponsive()
        pointer.prepareForWake()
        EventPoster.rememberAppKitCursor()
        refreshPermissions()
        EventPoster.reconnectAfterWake()
        wakeRecovery?.cancel()
        wakeRecovery = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self.reopenInput()
            try? await Task.sleep(for: .milliseconds(2_200))
            guard !Task.isCancelled else { return }
            if !self.model.isConnected {
                self.hid.restart()
            }
            if self.model.touchError != nil {
                self.model.touchError = self.touch.restart()
                self.model.touchReady = self.model.touchError == nil
            }
            EventPoster.releaseStuckButtons()
            EventPoster.ensureReady()
        }
    }

    private func reopenInput() {
        hid.restart()
        model.touchError = touch.restart()
        model.touchReady = model.touchError == nil
        EventPoster.rememberAppKitCursor()
        EventPoster.releaseStuckButtons()
        EventPoster.ensureReady()
    }

    /// Keeps wake handling and touch frames scheduled without blocking idle sleep.
    private func stayResponsive() {
        if let backgroundActivity {
            ProcessInfo.processInfo.endActivity(backgroundActivity)
        }
        backgroundActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "唤醒后继续响应遥控器"
        )
    }

    private func endResponsive() {
        if let backgroundActivity {
            ProcessInfo.processInfo.endActivity(backgroundActivity)
        }
        backgroundActivity = nil
    }

    private func handle(_ event: RemoteEvent) {
        EventPoster.rememberAppKitCursor()
        switch event.phase {
        case .began:
            model.pressed.insert(event.control)
        case .ended:
            model.pressed.remove(event.control)
        }
        let editingKey = TextInputKeys.key(for: event.control)
        if let editingKey, TextInputFocus.isActive() || textControls.contains(event.control) {
            // While a text field is focused, these controls edit text only. Do not
            // lock the surface or arm the center button as the drag modifier.
            switch event.phase {
            case .began:
                textControls.insert(event.control)
                textKeys.repeatKey(editingKey)
            case .ended:
                textControls.remove(event.control)
                textKeys.release()
            }
            return
        }
        if textControls.contains(event.control) {
            textControls.remove(event.control)
            textKeys.release()
        }
        pointer.notePressed(model.pressed, modifier: model.dragModifier)
        if event.control == model.dragModifier, event.phase == .ended {
            stopNudge()
        }
        if extendsSelection(event) {
            switch event.phase {
            case .began: startNudge(event.control)
            case .ended: stopNudge()
            }
            return
        }
        if event.control == model.dragModifier, event.control.mediaKeyCode != nil {
            handleMediaModifier(event)
            return
        }
        if let invocation = dispatcher.invocation(for: event, map: model.map) {
            runner.perform(invocation.function, phase: invocation.phase)
        }
    }

    /// Direction ring while the drag modifier is held grows the current selection.
    private func extendsSelection(_ event: RemoteEvent) -> Bool {
        guard event.control != model.dragModifier, event.control.nudgesSelection else { return false }
        return model.dragModifier.map { model.pressed.contains($0) } ?? false
    }

    private func startNudge(_ control: RemoteControl) {
        let key: CGKeyCode? =
            switch control {
            case .ringLeft: 123
            case .ringRight: 124
            case .ringDown: 125
            case .ringUp: 126
            default: nil
            }
        guard let key else { return }
        stopNudge()
        nudgeKey = key
        EventPoster.postShiftArrow(key)
        nudgeTimer = Timer.scheduledTimer(
            withTimeInterval: max(NSEvent.keyRepeatDelay, 0.15), repeats: false
        ) { [weak self] _ in
            Task { @MainActor in
                self?.repeatNudge()
            }
        }
    }

    private func repeatNudge() {
        guard let nudgeKey else { return }
        EventPoster.postShiftArrow(nudgeKey)
        let interval = max(NSEvent.keyRepeatInterval, 0.03)
        nudgeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let key = self?.nudgeKey else { return }
                EventPoster.postShiftArrow(key)
            }
        }
    }

    private func stopNudge() {
        nudgeTimer?.invalidate()
        nudgeTimer = nil
        nudgeKey = nil
    }

    /// Play, mute, and volume still work as a tap. A hold used for dragging does not fire them.
    private func handleMediaModifier(_ event: RemoteEvent) {
        switch event.phase {
        case .began:
            pointer.prepareModifierHold()
            mediaKeys.hidBegan(event.control)
        case .ended:
            let duration = mediaKeys.hidEnded(event.control)
            let suppress = ModifierHold.suppressesOwnFunction(
                duration: duration,
                dragEngaged: pointer.takeModifierDrag()
            )
            guard !suppress else { return }
            mediaKeys.replay(event.control)
            guard let function = model.map.function(for: event.control) else { return }
            runner.perform(function, phase: .began)
            runner.perform(function, phase: .ended)
        }
    }

    private func apply(_ status: HIDStatus) {
        let wasConnected = model.isConnected
        model.connection = status.connection
        model.seized = status.seized
        model.inputMonitoringGranted = status.inputMonitoringGranted
        if wasConnected, !model.isConnected {
            model.pressed.removeAll()
            mediaKeys.cancelHold()
            stopNudge()
            textControls.removeAll()
            textKeys.release()
            pointer.notePressed([], modifier: model.dragModifier)
            runner.cancel()
        }
    }

    private func apply(_ document: SettingsDocument) {
        model.map = document.map
        model.pointerSpeed = document.pointerSpeed
        model.dragSensitivity = document.dragSensitivity
        model.dragModifier = document.dragModifier
        pointer.setSpeed(document.pointerSpeed)
        pointer.setDragSensitivity(document.dragSensitivity)
        mediaKeys.setModifier(document.dragModifier)
        pointer.notePressed(model.pressed, modifier: document.dragModifier)
    }

    private func persist() {
        store.save(
            SettingsDocument(
                map: model.map,
                pointerSpeed: model.pointerSpeed,
                dragSensitivity: model.dragSensitivity,
                dragModifier: model.dragModifier
            ))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let environment = AppEnvironment()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        environment.start()
        showSettings()
        presentPermissionAlertIfNeeded()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment.stop()
    }

    private func presentPermissionAlertIfNeeded() {
        let missing = Permissions.missingRequired
        guard !missing.isEmpty, let settingsWindow else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "需要开启系统权限"
        alert.informativeText =
            missing.map { permission in
                "• \(permission.title)：\(permission.reason)"
            }.joined(separator: "\n") + "\n\n在打开的设置页中开启「懒人点」，再返回这里点击「重新检查」。"
        for permission in missing {
            alert.addButton(withTitle: "打开\(permission.title)设置")
        }
        alert.addButton(withTitle: "重新检查")
        alert.addButton(withTitle: "稍后")

        alert.beginSheetModal(for: settingsWindow) { [weak self] response in
            guard let self else { return }
            let buttonIndex =
                response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if missing.indices.contains(buttonIndex) {
                Permissions.openSettings(for: missing[buttonIndex])
            } else if buttonIndex == missing.count {
                environment.refreshPermissions()
                presentPermissionAlertIfNeeded()
            }
        }
    }

    func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(environment: environment))
            let window = NSWindow(contentViewController: host)
            window.title = "懒人点"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 1040, height: 820))
            window.minSize = NSSize(width: 980, height: 760)
            window.isReleasedWhenClosed = false
            window.titlebarAppearsTransparent = false
            window.collectionBehavior = [.moveToActiveSpace]
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
