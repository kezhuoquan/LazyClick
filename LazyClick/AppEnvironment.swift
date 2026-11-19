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
    var lastHID = ""
    var voiceNote = ""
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
    private let touch: TouchSession
    private let dispatcher = Dispatcher()
    private var rescanTimer: Timer?
    private var powerObservers: [NSObjectProtocol] = []
    private var wakeRecovery: Task<Void, Never>?
    private var backgroundActivity: NSObjectProtocol?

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
        hid.start()
        model.touchError = touch.start()
        model.touchReady = model.touchError == nil
        refreshAccessibility()
        EventPoster.rememberAppKitCursor()
        EventPoster.ensureReady()
        rescanTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.touch.rescan()
                self.refreshAccessibility()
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
        runner.cancel()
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

    func refreshAccessibility() {
        Permissions.refreshTrust()
        model.accessibilityGranted = Permissions.accessibilityGranted
    }

    private func observePower() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification)
        observe(workspace, NSWorkspace.screensDidSleepNotification)
        observe(workspace, NSWorkspace.didWakeNotification)
        observe(workspace, NSWorkspace.screensDidWakeNotification)
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"))
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let sleep = name == NSWorkspace.willSleepNotification || name == NSWorkspace.screensDidSleepNotification
        powerObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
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
        refreshAccessibility()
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
            pointer.freeze(for: 0.15)
        case .ended:
            model.pressed.remove(event.control)
        }
        if let invocation = dispatcher.invocation(for: event, map: model.map) {
            runner.perform(invocation.function, phase: invocation.phase)
        }
    }

    private func apply(_ status: HIDStatus) {
        let wasConnected = model.isConnected
        model.connection = status.connection
        model.seized = status.seized
        model.inputMonitoringGranted = status.inputMonitoringGranted
        if wasConnected, !model.isConnected {
            model.pressed.removeAll()
            runner.cancel()
        }
    }

    private func apply(_ document: SettingsDocument) {
        model.map = document.map
        model.pointerSpeed = document.pointerSpeed
        pointer.setSpeed(document.pointerSpeed)
    }

    private func persist() {
        store.save(SettingsDocument(
            map: model.map,
            pointerSpeed: model.pointerSpeed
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
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment.stop()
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
