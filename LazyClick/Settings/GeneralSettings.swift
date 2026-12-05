import LazyClickCore
import SwiftUI

struct GeneralSettings: View {
    var environment: AppEnvironment
    @State private var pairingExpanded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsSection(title: "启动") {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("开机自动启动").font(.callout.weight(.semibold))
                            Text("登录 Mac 后在后台运行，不自动打开设置窗口")
                                .font(.caption).foregroundStyle(AppTheme.secondary)
                        }
                        Spacer()
                        Toggle(
                            "开机自动启动",
                            isOn: Binding(
                                get: { environment.model.launchAtLogin },
                                set: environment.setLaunchAtLogin
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 64)
                    .settingsPanel(cornerRadius: 12)
                    if !environment.model.launchAtLoginNote.isEmpty {
                        Text(environment.model.launchAtLoginNote)
                            .font(.caption).foregroundStyle(.orange)
                    }
                }

                SettingsSection(title: "系统权限") {
                    if PrivacyPermission.usesDeviceControlAndDataAccess {
                        VStack(alignment: .leading, spacing: 12) {
                            permissionCard(
                                title: "设备控制与数据访问",
                                detail: "移动指针、发送点击和键盘事件、滚动、听写和检测文本输入框",
                                granted: environment.model.accessibilityGranted
                            ) {
                                Button("打开设备控制与数据访问设置") {
                                    Permissions.openSettings(for: .deviceControlAndDataAccess)
                                }
                                .buttonStyle(SettingsButtonStyle())
                                recheckButton
                            }
                            permissionCard(
                                title: "输入监控",
                                detail: "读取遥控器按键",
                                granted: environment.model.inputMonitoringGranted,
                                footnote: inputMonitoringFootnote
                            ) {
                                Button("打开输入监控设置") { Permissions.openSettings(for: .inputMonitoring) }
                                    .buttonStyle(SettingsButtonStyle())
                                Button("手动添加") { Permissions.revealForInputMonitoring() }
                                    .buttonStyle(SettingsButtonStyle())
                                recheckButton
                            }
                        }
                    } else {
                        permissionCard(
                            title: "输入监控与辅助功能",
                            detail: "读取遥控器需要输入监控，鼠标、键盘、滚动和听写需要辅助功能",
                            granted: environment.model.accessibilityGranted && environment.model.inputMonitoringGranted,
                            footnote: inputMonitoringFootnote
                        ) {
                            Button("打开输入监控设置") { Permissions.openSettings(for: .inputMonitoring) }
                                .buttonStyle(SettingsButtonStyle())
                            Button("手动添加") { Permissions.revealForInputMonitoring() }
                                .buttonStyle(SettingsButtonStyle())
                            if !environment.model.accessibilityGranted {
                                Button("打开辅助功能设置") { Permissions.openSettings(for: .accessibility) }
                                    .buttonStyle(SettingsButtonStyle())
                            }
                            recheckButton
                        }
                    }
                }

                SettingsSection(title: "语音输入") {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("语音组件").font(.callout.weight(.semibold))
                                Text("声音只留在这台 Mac。安装后才会在本机记录遥控器语音所需的蓝牙诊断日志，移除时关闭并删除。")
                                    .font(.caption).foregroundStyle(AppTheme.secondary)
                            }
                            Spacer()
                            SettingsBadge(text: voiceBadge, color: voiceBadgeColor)
                        }
                        HStack(spacing: 14) {
                            Button(installButtonTitle) {
                                environment.installVoiceSupport()
                            }
                            .buttonStyle(SettingsButtonStyle())
                            .disabled(environment.model.voiceSetupBusy)
                            Button(environment.model.voiceSetupStatus.contains("移除") && environment.model.voiceSetupBusy ? "正在移除…" : "移除") {
                                environment.removeVoiceSupport()
                            }
                            .buttonStyle(SettingsButtonStyle())
                            .disabled(environment.model.voiceSetupBusy)
                            if environment.model.voiceSetupBusy { ProgressView().controlSize(.small) }
                            Text("系统听写快捷键需要设为「连按两次 Control」")
                                .font(.caption).foregroundStyle(AppTheme.secondary)
                        }
                        if !environment.model.voiceSetupStatus.isEmpty {
                            Text(environment.model.voiceSetupStatus)
                                .font(.caption).foregroundStyle(AppTheme.secondary)
                                .lineLimit(2)
                        }
                        if !environment.model.voiceNote.isEmpty {
                            Text(environment.model.voiceNote)
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 9)
                    .padding(.bottom, 12)
                    .frame(minHeight: 100)
                    .settingsPanel(cornerRadius: 12)
                }

                SettingsSection(title: "遥控器") {
                    VStack(spacing: 0) {
                        remoteRow("连接状态", connectionDetail)
                        rowDivider
                        remoteRow(
                            "当前应用",
                            environment.model.activeApplicationName.isEmpty
                                ? "—" : environment.model.activeApplicationName)
                        rowDivider
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) { pairingExpanded.toggle() }
                        } label: {
                            HStack {
                                Text("如何配对").font(.callout)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.tertiary)
                                    .rotationEffect(.degrees(pairingExpanded ? 90 : 0))
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if pairingExpanded {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("1. 给遥控器充电，并把它靠近 Mac。")
                                Text("2. 同时按住返回键和音量加键约 5 秒，直到指示灯闪烁。")
                                Text("3. 在系统设置的蓝牙中连接 Siri Remote。")
                                Text("输入框处于编辑状态时先退出编辑，再使用配对组合。")
                                Button("打开蓝牙设置") { Permissions.openBluetooth() }
                                    .buttonStyle(SettingsButtonStyle())
                            }
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                        }
                        if environment.model.isConnected, !environment.model.seized {
                            Label("没能独占遥控器，系统可能同时响应音量和电源键。", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                                .padding(16)
                        }
                        if let touchError = environment.model.touchError {
                            Text(touchError)
                                .font(.caption).foregroundStyle(.orange)
                                .padding(16)
                        }
                        if !environment.model.lastHID.isEmpty {
                            Text(environment.model.lastHID)
                                .font(.caption.monospaced()).foregroundStyle(AppTheme.tertiary)
                                .padding(16)
                        }
                    }
                    .settingsPanel(cornerRadius: 12)
                }
            }
            .padding(.leading, 32)
            .padding(.trailing, 36)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.content)
    }

    private var recheckButton: some View {
        Button("重新检查") { environment.refreshPermissions() }
            .buttonStyle(SettingsButtonStyle())
    }

    private var inputMonitoringFootnote: String {
        "如果列表没有“\(AppDisplay.name)”，点击“手动添加”，再把 Finder 中选中的 App 拖入输入监控列表。"
    }

    private func permissionCard<Actions: View>(
        title: String,
        detail: String,
        granted: Bool,
        footnote: String? = nil,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.callout.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(AppTheme.secondary)
                }
                Spacer()
                SettingsBadge(
                    text: granted ? "已授权" : "待授权",
                    color: granted ? .green : .orange
                )
            }
            HStack(spacing: 10) { actions() }
            if let footnote {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
        .padding(.bottom, 12)
        .frame(minHeight: 100)
        .settingsPanel(cornerRadius: 12)
    }

    private var installButtonTitle: String {
        guard environment.model.voiceSetupBusy else { return "安装或更新语音组件" }
        return environment.model.voiceSetupStatus.contains("移除") ? "请稍候…" : "正在安装…"
    }

    private var voiceBadge: String {
        if environment.model.voiceSetupBusy {
            return environment.model.voiceSetupStatus.contains("移除") ? "移除中" : "安装中"
        }
        if environment.model.voiceNote.contains("正在") { return environment.model.voiceNote }
        if environment.model.voiceSupportAvailable { return "已就绪" }
        if !environment.model.voiceNote.isEmpty { return "已结束" }
        if environment.model.voiceSetupStatus.isEmpty { return "未安装" }
        return "需检查"
    }

    private var voiceBadgeColor: Color {
        if environment.model.voiceSupportAvailable { return .green }
        if voiceBadge == "未安装" { return AppTheme.secondary }
        return .orange
    }

    private var connectionDetail: String {
        if environment.model.isConnected {
            return "已连接 \(RemoteIdentity.displayName(productID: environment.model.productID))"
        }
        return environment.model.statusLine
    }

    private var rowDivider: some View {
        Rectangle().fill(AppTheme.hairline).frame(height: 1).padding(.leading, 16)
    }

    private func remoteRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 16) {
            Text(title).font(.callout)
            Spacer()
            Text(value)
                .font(.caption)
                .foregroundStyle(AppTheme.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }
}
