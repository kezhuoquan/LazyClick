import LazyClickCore
import SwiftUI

struct SettingsView: View {
    var environment: AppEnvironment

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            WireBoard(environment: environment)
            Divider()
            footer
        }
        .frame(minWidth: 980, minHeight: 760)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("懒人点")
                    .font(.title2.weight(.semibold))
                Text("用 Apple TV 遥控器 A2854 控制这台 Mac")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            statusPill
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(environment.model.isConnected ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(environment.model.statusLine)
                .font(.callout)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.quaternary, in: Capsule())
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !environment.model.accessibilityGranted || !environment.model.inputMonitoringGranted {
                permissionRow
            }
            HStack(spacing: 16) {
                Text("指针速度")
                    .font(.callout)
                Slider(value: speedBinding, in: 0.4...2.8)
                Text(String(format: "%.1f", environment.model.pointerSpeed))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 32, alignment: .trailing)
            }
            if environment.model.map.function(for: .power) != nil {
                Label("电源键即使被连线，macOS 仍可能让电脑睡眠。", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if !environment.model.seized, environment.model.isConnected {
                Text("没能独占遥控器，系统可能同时响应音量和电源键。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let touchError = environment.model.touchError {
                Text(touchError)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if !environment.model.lastHID.isEmpty {
                Text(environment.model.lastHID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }
            Text("按住侧面 Siri 键时，系统听写和输入都改用 LazyClick Mic，并用连按两次 Control 打开听写。松开后再按两次 Control 结束，并切回按下前的声卡。听写快捷键需要设成「连按两次 Control」。点一下不够，遥控器只在按住时送出声音。")
                .font(.caption)
                .foregroundStyle(.secondary)
            DisclosureGroup("如何配对") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. 给遥控器充电，并把它靠近 Mac。")
                    Text("2. 同时按住返回键和音量加键约 5 秒，直到指示灯闪烁。")
                    Text("3. 在系统设置的蓝牙里连接 Siri Remote。")
                    Text("未连线的按键不会触发系统操作。")
                    Button("打开蓝牙设置") { Permissions.openBluetooth() }
                        .buttonStyle(.borderless)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            }
            .font(.caption)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private var permissionRow: some View {
        HStack(spacing: 10) {
            if !environment.model.inputMonitoringGranted {
                Button("允许输入监控") { Permissions.promptInputMonitoring() }
            }
            if !environment.model.accessibilityGranted {
                Button("允许辅助功能") { Permissions.promptAccessibility() }
            }
            Text("移动指针、点击和听写都需要这两项权限。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var speedBinding: Binding<Double> {
        Binding(
            get: { environment.model.pointerSpeed },
            set: { environment.setSpeed($0) }
        )
    }
}
