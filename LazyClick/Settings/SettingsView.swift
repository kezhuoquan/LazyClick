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
            voiceSetupRow
            HStack(spacing: 16) {
                Text("指针速度")
                    .font(.callout)
                Slider(value: speedBinding, in: 0.4...2.8)
                Text(String(format: "%.1f", environment.model.pointerSpeed))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 32, alignment: .trailing)
            }
            HStack(spacing: 16) {
                Text("拖拽灵敏度")
                    .font(.callout)
                Slider(value: dragSensitivityBinding, in: 0.4...2.8)
                Text(String(format: "%.1f", environment.model.dragSensitivity))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 32, alignment: .trailing)
            }
            HStack(spacing: 16) {
                Text("拖拽修饰键")
                    .font(.callout)
                Picker("拖拽修饰键", selection: dragModifierID) {
                    Text("关闭").tag("")
                    ForEach(RemoteControl.railOrder, id: \.rawValue) { control in
                        Text(control.title).tag(control.rawValue)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 160)
                Text(dragModifierHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            if let modifier = environment.model.dragModifier,
                let function = environment.model.map.function(for: modifier)
            {
                let note =
                    modifier.mediaKeyCode == nil
                    ? "\(modifier.title) 还连着「\(function.title)」，按住时会一起触发。"
                    : "短按 \(modifier.title) 仍会触发「\(function.title)」。长按只拖拽。"
                Label(note, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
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
            Text(
                "单指滑动移动指针。轻点是左键单击，会等一下以确认不是双击。快速点两下，第二下不松开再滑动可以滚动，方向跟随系统的自然滚动设置，这次不会点击。按住拖拽修饰键再滑动可以选中文字；手指抬起再按会接着选，松开修饰键才结束。按住修饰键再按方向键，可以按字符或行继续扩展选区。按下其他实体键时指针会停住，直到手指离开。"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Text("文本输入框获得焦点时，方向键只移动文字光标，中间键是回车，返回键是删除。这些按键在输入时不拖拽，也不触发连线功能。离开输入框后自动恢复。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(
                "按住侧面 Siri 键时，系统听写和输入都改用 LazyClick Mic，并用连按两次 Control 打开听写。松开后再按两次 Control 结束，并切回按下前的声卡。听写快捷键需要设成「连按两次 Control」。点一下不够，遥控器只在按住时送出声音。"
            )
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

    private var voiceSetupRow: some View {
        HStack(spacing: 10) {
            Button(environment.model.voiceSetupBusy ? "正在安装…" : "安装或更新语音组件") {
                environment.installVoiceSupport()
            }
            .disabled(environment.model.voiceSetupBusy)
            if environment.model.voiceSetupBusy {
                ProgressView()
                    .controlSize(.small)
            }
            Text(
                environment.model.voiceSetupStatus.isEmpty
                    ? "使用 Siri 听写前安装；安装时会请求管理员批准。"
                    : environment.model.voiceSetupStatus
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var permissionRow: some View {
        HStack(spacing: 10) {
            if !environment.model.inputMonitoringGranted {
                Button("打开输入监控设置") { Permissions.openSettings(for: .inputMonitoring) }
            }
            if !environment.model.accessibilityGranted {
                Button("打开辅助功能设置") { Permissions.openSettings(for: .accessibility) }
            }
            Text("读取遥控器按键需要输入监控；移动指针、点击和听写需要辅助功能。")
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

    private var dragSensitivityBinding: Binding<Double> {
        Binding(
            get: { environment.model.dragSensitivity },
            set: { environment.setDragSensitivity($0) }
        )
    }

    private var dragModifierID: Binding<String> {
        Binding(
            get: { environment.model.dragModifier?.rawValue ?? "" },
            set: { raw in
                environment.setDragModifier(raw.isEmpty ? nil : RemoteControl(rawValue: raw))
            }
        )
    }

    private var dragModifierHelp: String {
        switch environment.model.dragModifier {
        case nil:
            "拖拽已关闭。选一个按键后，按住它再滑动触摸面即可拖拽。"
        case .playPause, .mute, .volumeUp, .volumeDown:
            "按住再滑动可以拖拽，抬指后还能接着选，松开才结束。长按不会播放、静音或调节音量。按住它再按方向键可继续扩展选区。"
        default:
            "按住再滑动拖拽。手指抬起再按会接着选，松开修饰键才结束。按住它再按方向键，可按字符或行继续选。"
        }
    }
}
