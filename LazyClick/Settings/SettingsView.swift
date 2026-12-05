import LazyClickCore
import SwiftUI

struct SettingsView: View {
    var environment: AppEnvironment
    @State private var tab = Tab.keys

    private enum Tab: String, CaseIterable, Identifiable {
        case keys = "按键"
        case controls = "全局控制"
        case general = "通用"
        var id: String { rawValue }

        var icon: String {
            switch self {
            case .keys: "keyboard"
            case .controls: "slider.horizontal.3"
            case .general: "gearshape"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 236)
                .background(AppTheme.sidebar)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(AppTheme.hairline).frame(width: 1)
                }

            VStack(spacing: 0) {
                topBar
                Group {
                    switch tab {
                    case .keys: KeyMappingSettings(environment: environment)
                    case .controls: GlobalControlsSettings(environment: environment)
                    case .general: GeneralSettings(environment: environment)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppTheme.content)
            }
        }
        .frame(minWidth: 1080, minHeight: 708)
        .background(AppTheme.content)
        .foregroundStyle(AppTheme.text)
        .tint(AppTheme.blue)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Text(tab.rawValue)
                .font(.system(size: 20, weight: .bold))
            Spacer()
            Text("启用\(AppDisplay.name)")
                .font(.callout)
                .foregroundStyle(AppTheme.secondary)
            Toggle(
                "启用\(AppDisplay.name)",
                isOn: Binding(
                    get: { environment.model.isEnabled },
                    set: environment.setEnabled
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .padding(.horizontal, 26)
        .frame(height: 56)
        .background(AppTheme.header)
        .overlay(alignment: .bottom) {
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(nsImage: RemoteIcon.remote(isConnected: environment.model.isConnected))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                    .foregroundStyle(AppTheme.secondary)
                    .frame(width: 42, height: 42)
                    .background(AppTheme.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.border))
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppDisplay.name)
                        .font(.system(size: 16, weight: .semibold))
                    Text("用 Apple TV 遥控器控制这台\nMac")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 62)

            remoteStatus
                .padding(.horizontal, 12)
                .padding(.top, 16)

            VStack(spacing: 4) {
                ForEach(Tab.allCases) { item in
                    Button {
                        tab = item
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.icon)
                                .font(.system(size: 15, weight: .regular))
                                .frame(width: 20)
                            Text(item.rawValue)
                                .font(.callout.weight(tab == item ? .semibold : .regular))
                            Spacer()
                        }
                        .foregroundStyle(tab == item ? AppTheme.text : AppTheme.secondary)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .leading)
                        // A clear fill is not part of a macOS plain button's hit target.
                        .background(
                            tab == item ? AppTheme.selected : AppTheme.sidebar,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .overlay {
                            if tab == item {
                                RoundedRectangle(cornerRadius: 9).stroke(AppTheme.border)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 18)
            Spacer()
            Text("版本 \(AppVersion.marketing)")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiary)
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
        }
    }

    private var remoteStatus: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(environment.model.isConnected ? Color.green : .orange)
                .frame(width: 6, height: 6)
            if environment.model.isConnected {
                Text(remoteName)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let level = environment.model.batteryLevel {
                    Rectangle()
                        .fill(AppTheme.border)
                        .frame(width: 1, height: 12)
                    Image(systemName: batteryIcon(for: level))
                        .font(.system(size: 12))
                        .foregroundStyle(.green)
                    Text("\(level)%")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.secondary)
                }
            } else {
                Text(environment.model.statusLine)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AppTheme.secondary)
                    .lineLimit(1)
                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(AppTheme.control, in: Capsule())
    }

    private var remoteName: String {
        guard environment.model.isConnected else { return "Siri Remote" }
        return RemoteIdentity.displayName(productID: environment.model.productID)
    }

    private func batteryIcon(for level: Int) -> String {
        switch level {
        case 0...12: "battery.25"
        case 13...37: "battery.25"
        case 38...62: "battery.50"
        case 63...87: "battery.75"
        default: "battery.100"
        }
    }
}
