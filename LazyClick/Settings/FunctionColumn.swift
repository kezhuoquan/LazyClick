import LazyClickCore
import SwiftUI

struct FunctionColumn: View {
    var environment: AppEnvironment
    var targeted: FunctionID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("功能")
                    .font(.headline)
                Spacer()
                Button("推荐连线") { environment.useRecommended() }
                    .buttonStyle(.borderless)
                Button("清空") { environment.clearBindings() }
                    .buttonStyle(.borderless)
            }
            ForEach(FunctionID.allCases, id: \.self) { function in
                FunctionCard(
                    function: function,
                    controls: environment.model.map.controls(boundTo: function),
                    targeted: targeted == function,
                    voiceNote: environment.model.voiceNote,
                    onUnbind: { environment.unbind($0) }
                )
            }
            Spacer(minLength: 0)
        }
    }
}

struct FunctionCard: View {
    var function: FunctionID
    var controls: [RemoteControl]
    var targeted: Bool
    var voiceNote: String
    var onUnbind: (RemoteControl) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PortDot(connected: !controls.isEmpty, hot: targeted)
                .padding(.top, 4)
                .anchorPreference(key: BoardPreferenceKey.self, value: .center) { anchor in
                    BoardPreference(ports: [.function(function): anchor])
                }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: function.systemImage)
                        .foregroundStyle(Color.accentColor)
                    Text(function.title)
                        .font(.body.weight(.semibold))
                }
                Text(function.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if function == .voiceInput {
                    Text("按住时用连按两次 Control 打开系统听写，松开后再按两次结束，并切回原来的声卡。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !voiceNote.isEmpty {
                        Text(voiceNote)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                if !controls.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(controls, id: \.self) { control in
                            HStack(spacing: 6) {
                                Text(control.title)
                                    .font(.caption)
                                Button {
                                    onUnbind(control)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption2.weight(.bold))
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(targeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.04))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(targeted ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: targeted ? 1.5 : 1)
        }
        .anchorPreference(key: BoardPreferenceKey.self, value: .bounds) { anchor in
            BoardPreference(cards: [function: anchor])
        }
    }
}
