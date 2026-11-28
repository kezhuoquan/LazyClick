import AppKit
import ApplicationServices
import CoreGraphics
import IOKit
import IOKit.hidsystem
import os

enum PrivacyPermission {
    case inputMonitoring
    case accessibility
    case deviceControlAndDataAccess

    static var usesDeviceControlAndDataAccess: Bool {
        // macOS 27.3 splits Device Control and Data Access back into
        // System & App Protection Override and Accessibility.
        if #available(macOS 27.3, *) { return false }
        if #available(macOS 27.0, *) { return true }
        return false
    }

    static var required: [Self] {
        usesDeviceControlAndDataAccess ? [.deviceControlAndDataAccess] : [.inputMonitoring, .accessibility]
    }

    var title: String {
        switch self {
        case .inputMonitoring: "输入监控"
        case .accessibility: "辅助功能"
        case .deviceControlAndDataAccess: "设备控制与数据访问"
        }
    }

    var reason: String {
        switch self {
        case .inputMonitoring: "读取遥控器按键"
        case .accessibility: "移动指针、发送点击和键盘事件、检测文本输入框"
        case .deviceControlAndDataAccess: "读取遥控器、控制指针和键盘、检测文本输入框"
        }
    }

    fileprivate var settingsURL: String {
        switch self {
        case .inputMonitoring:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        case .accessibility, .deviceControlAndDataAccess:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
    }
}

@MainActor
enum Permissions {
    private static let log = Logger(subsystem: "com.kxq.LazyClick", category: "permissions")

    static var accessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    static var inputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    static var missingRequired: [PrivacyPermission] {
        PrivacyPermission.required.filter { permission in
            switch permission {
            case .inputMonitoring: !inputMonitoringGranted
            case .accessibility: !accessibilityGranted
            case .deviceControlAndDataAccess: !(accessibilityGranted && inputMonitoringGranted)
            }
        }
    }

    /// Re-reads the trust token. Sleep can leave the checkbox on while posting is ignored.
    static func refreshTrust() {
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        _ = CGPreflightPostEventAccess()
    }

    static func openSettings(for permission: PrivacyPermission) {
        // Register a newly installed app with TCC before opening the pane.
        switch permission {
        case .inputMonitoring:
            requestInputMonitoring()
        case .accessibility, .deviceControlAndDataAccess:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        openSettingsPane(permission.settingsURL)
    }

    private static func requestInputMonitoring() {
        let requestType = kIOHIDRequestTypeListenEvent
        let requested = IOHIDRequestAccess(requestType)

        // Opening a manager from the explicit request path makes IOHID register
        // the app even when the main manager was denied during application launch.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        _ = IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))

        var access = IOHIDCheckAccess(requestType)
        if access == kIOHIDAccessTypeUnknown {
            _ = CGRequestListenEventAccess()
            access = IOHIDCheckAccess(requestType)
        }
        log.notice(
            "Input Monitoring registration requested=\(requested, privacy: .public) managerOpen=\(openResult) access=\(access.rawValue)"
        )
    }

    static func revealForInputMonitoring() {
        openSettingsPane(PrivacyPermission.inputMonitoring.settingsURL)
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    static func openSettingsPane(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    static func openBluetooth() {
        openSettingsPane("x-apple.systempreferences:com.apple.BluetoothSettings")
    }
}
