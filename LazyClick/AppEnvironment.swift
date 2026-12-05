import AppKit
import LazyClickCore
import QuartzCore
import SwiftUI

struct ApplicationChoice: Identifiable, Hashable {
    var id: String
    var name: String
}

@MainActor
@Observable
final class AppModel {
    enum ConnectionState: Equatable {
        case searching
        case connected(name: String)
        case permissionNeeded
    }

    var connection: ConnectionState = .searching
    var productID: Int?
    var batteryLevel: Int?
    var seized = false
    var pressed: Set<RemoteControl> = []
    var mapping: ControlMapping = .recommended
    var pointerSpeed = PointerTuning.standard.speed
    var dragSensitivity = PointerTuning.standard.speed
    var isEnabled = true
    var launchAtLogin = false
    var launchAtLoginNote = ""
    var activeApplicationName = ""
    var lastHID = ""
    var voiceNote = ""
    var voiceSetupStatus = ""
    var voiceSetupBusy = false
    var voiceSupportAvailable = false
    var accessibilityGranted = false
    var inputMonitoringGranted = false
    var touchReady = false
    var touchError: String?

    var isConnected: Bool {
        if case .connected = connection { return true }
        return false
    }

    var statusLine: String {
        guard isEnabled else { return "已暂停" }
        return switch connection {
        case .searching: "正在寻找遥控器"
        case .connected: connectedStatus
        case .permissionNeeded: "需要输入监控权限"
        }
    }

    private var connectedStatus: String {
        let model = RemoteIdentity.displayName(productID: productID)
        let battery = batteryLevel.map { " | 🔋:\($0)%" } ?? ""
        return "\(model)\(battery)"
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
    private let battery = RemoteBattery()
    private let mediaKeys = MediaKeyGate()
    private let touch: TouchSession
    private var chordTracker = ButtonChordTracker(modifier: .mute)
    private var rescanTimer: Timer?
    private var powerObservers: [NSObjectProtocol] = []
    private var applicationObserver: NSObjectProtocol?
    private var wakeRecovery: Task<Void, Never>?
    private var backgroundActivity: NSObjectProtocol?

    init() {
        runner = FunctionRunner(pointer: pointer)
        touch = TouchSession(pointer: pointer)
        runner.onVoiceNote = { [weak self] note in
            self?.model.voiceNote = note
        }
        battery.onLevel = { [weak self] level in
            self?.model.batteryLevel = level
        }
    }

    func start() {
        apply(store.load())
        model.launchAtLogin = LaunchAtLogin.isEnabled
        model.activeApplicationName = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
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
        observeApplications()
        pointer.setDoubleTapGap(NSEvent.doubleClickInterval)
        if model.isEnabled {
            mediaKeys.start()
            startTouch()
        }
        battery.start()
        hid.start()
        refreshPermissions()
        refreshVoiceSupport()
        EventPoster.rememberAppKitCursor()
        EventPoster.releaseStuckButtons()
        EventPoster.ensureReady()
        rescanTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.model.isEnabled {
                    self.touch.rescan()
                    self.mediaKeys.ensureTap()
                }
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
        if let applicationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(applicationObserver)
            self.applicationObserver = nil
        }
        rescanTimer?.invalidate()
        rescanTimer = nil
        cancelInput()
        EventPoster.releaseStuckButtons()
        mediaKeys.stop()
        battery.stop()
        hid.stop()
        touch.stop()
    }

    // MARK: Mapping edits

    func globalAction(for trigger: InputTrigger) -> MappingAction? {
        model.mapping.global.action(for: trigger)
    }

    func applicationEntry(for trigger: InputTrigger, bundleID: String) -> MappingEntry? {
        model.mapping.applications[bundleID]?.entry(for: trigger)
    }

    func resolvedAction(for trigger: InputTrigger, bundleID: String? = nil) -> MappingResolution {
        MappingResolver(mapping: model.mapping).resolve(
            trigger,
            context: InputContext(applicationBundleID: bundleID)
        )
    }

    func setGlobalAction(_ action: MappingAction?, for trigger: InputTrigger) {
        var mapping = model.mapping
        if let action {
            mapping.global.bind(trigger, to: action)
        } else {
            mapping.global.unbind(trigger)
        }
        model.mapping = mapping
        persist()
    }

    func setApplicationEntry(_ entry: MappingEntry?, for trigger: InputTrigger, bundleID: String) {
        guard var application = model.mapping.applications[bundleID] else { return }
        application.setEntry(entry, for: trigger)
        model.mapping.applications[bundleID] = application
        persist()
    }

    func addApplication(_ choice: ApplicationChoice) {
        guard model.mapping.applications[choice.id] == nil else { return }
        model.mapping.applications[choice.id] = ApplicationMapping(displayName: choice.name)
        persist()
    }

    func removeApplication(_ bundleID: String) {
        model.mapping.applications.removeValue(forKey: bundleID)
        persist()
    }

    func resetApplication(_ bundleID: String) {
        model.mapping.applications[bundleID]?.removeAll()
        persist()
    }

    func useRecommended() {
        cancelInput()
        model.mapping.global = .recommended
        model.mapping.modifier = .mute
        applyModifier()
        persist()
    }

    func clearBindings() {
        cancelInput()
        model.mapping.global.removeAll()
        persist()
    }

    var runningApplications: [ApplicationChoice] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                let bundleID = app.bundleIdentifier,
                bundleID != Bundle.main.bundleIdentifier,
                let name = app.localizedName
            else { return nil }
            return ApplicationChoice(id: bundleID, name: name)
        }
        .uniquedByID()
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: General settings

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
        cancelInput()
        model.mapping.modifier = control
        applyModifier()
        persist()
    }

    func setEnabled(_ enabled: Bool) {
        guard model.isEnabled != enabled else { return }
        cancelInput()
        model.isEnabled = enabled
        if enabled {
            mediaKeys.start()
            startTouch()
        } else {
            mediaKeys.stop()
            touch.stop()
            model.touchReady = false
        }
        persist()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            model.launchAtLogin = LaunchAtLogin.isEnabled
            model.launchAtLoginNote = model.launchAtLogin == enabled ? "" : "系统尚未更新登录项状态"
        } catch {
            model.launchAtLogin = LaunchAtLogin.isEnabled
            model.launchAtLoginNote = error.localizedDescription
        }
    }

    func refreshPermissions() {
        Permissions.refreshTrust()
        let accessibility = Permissions.accessibilityGranted
        let input = Permissions.inputMonitoringGranted
        let gainedInput = input && !model.inputMonitoringGranted
        model.accessibilityGranted = accessibility
        model.inputMonitoringGranted = input
        // A manager opened before the grant stays failed until it is created again.
        if gainedInput, case .permissionNeeded = model.connection {
            hid.restart()
        }
    }

    func refreshVoiceSupport() {
        model.voiceSupportAvailable = AudioInput.lazyClickMicAvailable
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
                    self.refreshVoiceSupport()
                    if self.model.voiceSupportAvailable {
                        self.model.voiceSetupStatus = "LazyClick Mic 已就绪"
                    }
                }
            case .failure(let error):
                self.model.voiceSetupStatus = error.localizedDescription
            }
        }
    }

    func removeVoiceSupport() {
        guard !model.voiceSetupBusy else { return }
        model.voiceSetupBusy = true
        model.voiceSetupStatus = "正在移除语音组件…"
        MicService.remove { result in
            self.model.voiceSetupBusy = false
            switch result {
            case .success(let message):
                self.model.voiceSetupStatus = message
                self.refreshVoiceSupport()
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    self.refreshVoiceSupport()
                }
            case .failure(let error):
                self.model.voiceSetupStatus = error.localizedDescription
            }
        }
    }

    // MARK: Runtime

    private func handle(_ event: RemoteEvent) {
        switch event.phase {
        case .began: model.pressed.insert(event.control)
        case .ended: model.pressed.remove(event.control)
        }
        guard model.isEnabled else { return }
        EventPoster.rememberAppKitCursor()

        let modifier = model.mapping.modifier
        var dragged = false
        if event.control == modifier {
            switch event.phase {
            case .began:
                pointer.prepareModifierHold()
            case .ended:
                dragged = pointer.takeModifierDrag()
            }
        }
        switch event.phase {
        case .began:
            mediaKeys.hidBegan(event.control)
        case .ended:
            _ = mediaKeys.hidEnded(event.control)
        }
        pointer.notePressed(model.pressed, modifier: modifier)
        let recognized = chordTracker.ingest(
            event,
            at: CACurrentMediaTime(),
            modifierDragEngaged: dragged
        )
        for input in recognized {
            switch input.phase {
            case .began:
                let context = InputContext(
                    applicationBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                    textInputActive: TextInputFocus.isActive()
                )
                if case .action(let action) = MappingResolver(mapping: model.mapping)
                    .resolve(input.trigger, context: context)
                {
                    runner.begin(action, for: input.trigger)
                }
            case .ended:
                runner.end(input.trigger)
            }
        }
    }

    private func cancelInput() {
        chordTracker.reset()
        mediaKeys.cancelHold()
        model.pressed.removeAll()
        runner.cancel()
        pointer.notePressed([], modifier: model.mapping.modifier)
    }

    private func applyModifier() {
        chordTracker.setModifier(model.mapping.modifier)
        mediaKeys.setModifier(model.mapping.modifier)
        mediaKeys.cancelHold()
        pointer.notePressed(model.pressed, modifier: model.mapping.modifier)
    }

    private func startTouch() {
        model.touchError = touch.start()
        model.touchReady = model.touchError == nil
    }

    private func apply(_ document: SettingsDocument) {
        model.mapping = document.mapping
        model.pointerSpeed = document.pointerSpeed
        model.dragSensitivity = document.dragSensitivity
        model.isEnabled = document.isEnabled
        pointer.setSpeed(document.pointerSpeed)
        pointer.setDragSensitivity(document.dragSensitivity)
        applyModifier()
    }

    private func persist() {
        store.save(
            SettingsDocument(
                mapping: model.mapping,
                pointerSpeed: model.pointerSpeed,
                dragSensitivity: model.dragSensitivity,
                isEnabled: model.isEnabled
            ))
    }

    private func apply(_ status: HIDStatus) {
        let wasConnected = model.isConnected
        model.connection = status.connection
        model.productID = status.productID
        model.seized = status.seized
        if case .connected(let name) = status.connection {
            battery.setRemoteName(name)
        } else {
            battery.setRemoteName(nil)
        }
        if wasConnected, !model.isConnected { cancelInput() }
    }

    // MARK: App switching, sleep and wake

    private func observeApplications() {
        applicationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let appName = app?.localizedName ?? ""
            Task { @MainActor in
                guard let self else { return }
                self.model.activeApplicationName = appName
                self.cancelInput()
            }
        }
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
        powerObservers.append(
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if sleep { self.prepareForSleep() } else { self.scheduleWakeRecovery() }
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
        cancelInput()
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
            if !self.model.isConnected { self.hid.restart() }
            if self.model.isEnabled, self.model.touchError != nil {
                self.model.touchError = self.touch.restart()
                self.model.touchReady = self.model.touchError == nil
            }
            EventPoster.releaseStuckButtons()
            EventPoster.ensureReady()
        }
    }

    private func reopenInput() {
        hid.restart()
        if model.isEnabled {
            model.touchError = touch.restart()
            model.touchReady = model.touchError == nil
        }
        EventPoster.rememberAppKitCursor()
        EventPoster.releaseStuckButtons()
        EventPoster.ensureReady()
    }

    private func stayResponsive() {
        if let backgroundActivity { ProcessInfo.processInfo.endActivity(backgroundActivity) }
        backgroundActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "唤醒后继续响应遥控器"
        )
    }

    private func endResponsive() {
        if let backgroundActivity { ProcessInfo.processInfo.endActivity(backgroundActivity) }
        backgroundActivity = nil
    }
}

extension Array where Element == ApplicationChoice {
    fileprivate func uniquedByID() -> Self {
        var seen: Set<String> = []
        return filter { seen.insert($0.id).inserted }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let environment = AppEnvironment()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let loginLaunch = LaunchAtLogin.launchedByLoginItem
        NSApp.setActivationPolicy(.accessory)
        environment.start()
        guard !loginLaunch else { return }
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
            missing.map { "• \($0.title)：\($0.reason)" }.joined(separator: "\n")
            + "\n\n在打开的设置页中开启「\(AppDisplay.name)」，再返回这里点击「重新检查」。"
        for permission in missing { alert.addButton(withTitle: "打开\(permission.title)设置") }
        alert.addButton(withTitle: "重新检查")
        alert.addButton(withTitle: "稍后")
        alert.beginSheetModal(for: settingsWindow) { [weak self] response in
            guard let self else { return }
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if missing.indices.contains(index) {
                Permissions.openSettings(for: missing[index])
            } else if index == missing.count {
                self.environment.refreshPermissions()
                self.presentPermissionAlertIfNeeded()
            }
        }
    }

    func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(environment: environment))
            let window = NSWindow(contentViewController: host)
            window.title = AppDisplay.name
            window.titleVisibility = .hidden
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.appearance = nil
            window.backgroundColor = .windowBackgroundColor
            window.setContentSize(NSSize(width: 1168, height: 708))
            window.minSize = NSSize(width: 1080, height: 736)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.center()
            settingsWindow = window
        }
        environment.refreshPermissions()
        environment.refreshVoiceSupport()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
