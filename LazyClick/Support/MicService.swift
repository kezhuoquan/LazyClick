import AppKit
import Foundation
import Security
@preconcurrency import ServiceManagement

enum MicServiceError: LocalizedError {
    case helperMissing
    case authorizationFailed(String)
    case serviceFailed(String)

    var errorDescription: String? {
        switch self {
        case .helperMissing: "App 内缺少语音组件，请重新打包"
        case .authorizationFailed(let message): message
        case .serviceFailed(let message): message
        }
    }
}

enum MicService {
    private static let plistName = "com.kxq.LazyClick.micfeed.plist"
    private static let legacyPlist = URL(
        fileURLWithPath: "/Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist")

    static func install(completion: @escaping @MainActor @Sendable (Result<String, Error>) -> Void) {
        let service = SMAppService.daemon(plistName: plistName)
        let hasModernRegistration = service.status == .enabled || service.status == .requiresApproval
        if !hasModernRegistration,
            FileManager.default.fileExists(atPath: legacyPlist.path) || !hasStapledNotarizationTicket
        {
            completion(installWithAdministratorApproval())
            return
        }

        switch service.status {
        case .enabled:
            service.unregister { error in
                Task { @MainActor in
                    if let error {
                        completion(.failure(MicServiceError.serviceFailed(error.localizedDescription)))
                    } else {
                        register(SMAppService.daemon(plistName: plistName), completion: completion)
                    }
                }
            }
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
            completion(.success("请在「系统设置 → 通用 → 登录项与扩展」中允许\(AppDisplay.name)后台服务"))
        case .notRegistered, .notFound:
            register(service, completion: completion)
        @unknown default:
            completion(.failure(MicServiceError.serviceFailed("无法识别语音服务状态")))
        }
    }

    private static func register(
        _ service: SMAppService,
        completion: @escaping @MainActor @Sendable (Result<String, Error>) -> Void
    ) {
        do {
            try service.register()
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                completion(.success("请在「系统设置 → 通用 → 登录项与扩展」中允许\(AppDisplay.name)后台服务"))
            } else {
                completion(.success("语音服务已注册；首次启动可能需要允许后台运行"))
            }
        } catch {
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                completion(.success("请在「系统设置 → 通用 → 登录项与扩展」中允许\(AppDisplay.name)后台服务"))
            } else {
                completion(.failure(MicServiceError.serviceFailed(error.localizedDescription)))
            }
        }
    }

    private static func installWithAdministratorApproval() -> Result<String, Error> {
        guard let helper = Bundle.main.resourceURL?.appendingPathComponent("LazyClickMicFeed") else {
            return .failure(MicServiceError.helperMissing)
        }
        let command = shellQuote(helper.path) + " --install-legacy"
        let source = "do shell script \(appleScriptQuote(command)) with administrator privileges"
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let message = error["NSAppleScriptErrorMessage"] as? String ?? "管理员授权未完成"
            return .failure(MicServiceError.authorizationFailed(message))
        }
        guard result != nil else {
            return .failure(MicServiceError.authorizationFailed("无法创建管理员授权请求"))
        }
        return .success("语音组件已安装；Core Audio 和蓝牙服务可能已短暂重启")
    }

    static func remove(completion: @escaping @MainActor @Sendable (Result<String, Error>) -> Void) {
        let service = SMAppService.daemon(plistName: plistName)
        switch service.status {
        case .enabled, .requiresApproval:
            service.unregister { error in
                Task { @MainActor in
                    if let error {
                        completion(.failure(MicServiceError.serviceFailed(error.localizedDescription)))
                    } else {
                        completion(privilegedRemove())
                    }
                }
            }
        case .notRegistered, .notFound:
            completion(privilegedRemove())
        @unknown default:
            completion(privilegedRemove())
        }
    }

    private static func privilegedRemove() -> Result<String, Error> {
        guard let helper = Bundle.main.resourceURL?.appendingPathComponent("LazyClickMicFeed") else {
            return .failure(MicServiceError.helperMissing)
        }
        let command = shellQuote(helper.path) + " --remove"
        let source = "do shell script \(appleScriptQuote(command)) with administrator privileges"
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let message = error["NSAppleScriptErrorMessage"] as? String ?? "管理员授权未完成"
            return .failure(MicServiceError.authorizationFailed(message))
        }
        guard result != nil else {
            return .failure(MicServiceError.authorizationFailed("无法创建管理员授权请求"))
        }
        return .success("语音组件已移除。本机蓝牙诊断记录已关闭并删除")
    }

    private static var hasStapledNotarizationTicket: Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == noErr,
            let code
        else { return false }
        var information: CFDictionary?
        guard
            SecCodeCopySigningInformation(
                code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == noErr,
            let information
        else { return false }
        let dictionary = information as NSDictionary
        return dictionary[kSecCodeInfoStapledNotarizationTicket] != nil
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptQuote(_ value: String) -> String {
        let escaped =
            value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
