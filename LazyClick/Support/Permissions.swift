import AppKit
import ApplicationServices
import CoreGraphics
import IOKit.hidsystem

enum PrivacyPermission: CaseIterable {
    case inputMonitoring
    case accessibility

    var title: String {
        switch self {
        case .inputMonitoring: "输入监控"
        case .accessibility: "辅助功能"
        }
    }

    var reason: String {
        switch self {
        case .inputMonitoring: "读取遥控器按键"
        case .accessibility: "移动指针、发送点击和键盘事件、检测文本输入框"
        }
    }

    fileprivate var settingsURL: String {
        switch self {
        case .inputMonitoring:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        case .accessibility:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
    }
}

enum Permissions {
    static var accessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    static var inputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    static var missingRequired: [PrivacyPermission] {
        PrivacyPermission.allCases.filter { permission in
            switch permission {
            case .inputMonitoring: !inputMonitoringGranted
            case .accessibility: !accessibilityGranted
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
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        openSettingsPane(permission.settingsURL)
    }

    static func openSettingsPane(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    static func openBluetooth() {
        openSettingsPane("x-apple.systempreferences:com.apple.BluetoothSettings")
    }
}
