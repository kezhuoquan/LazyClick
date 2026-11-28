import LazyClickCore
import SwiftUI

struct GlobalControlsSettings: View {
    var environment: AppEnvironment

    private let gestures: [(String, String, String)] = [
        ("单指滑动", "移动鼠标指针", "hand.draw"),
        ("轻点一下", "鼠标左键单击", "hand.tap"),
        ("轻点两下", "鼠标左键双击", "hand.tap"),
        ("点两下，第二下按住滑动", "滚动，支持惯性", "arrow.up.and.down"),
        ("按住修饰键并滑动", "鼠标左键拖拽", "hand.point.up.left"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SettingsSection(title: "触摸手势", subtitle: "所有 App 共用，不能单独修改映射") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 10) {
                        ForEach(gestures, id: \.0) { gesture in
                            HStack(spacing: 12) {
                                Image(systemName: gesture.2)
                                    .font(.system(size: 24, weight: .regular))
                                    .foregroundStyle(AppTheme.blue)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(gesture.0)
                                        .font(.callout.weight(.semibold))
                                        .lineLimit(1)
                                    Text(gesture.1)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 56)
                            .settingsPanel(cornerRadius: 12)
                        }
                    }
                }
                .padding(.bottom, 28)

                SettingsSection(title: "手势参数") {
                    VStack(spacing: 0) {
                        settingSlider(
                            title: "指针速度",
                            value: Binding(get: { environment.model.pointerSpeed }, set: environment.setSpeed)
                        )
                        rowDivider
                        settingSlider(
                            title: "拖拽灵敏度",
                            value: Binding(
                                get: { environment.model.dragSensitivity }, set: environment.setDragSensitivity)
                        )
                        rowDivider
                        modifierRow
                    }
                    .settingsPanel(cornerRadius: 12)
                }
                .padding(.bottom, 24)

                SettingsSection(
                    title: "文本输入框",
                    subtitle: "自动识别，全局固定；仅限制单按，修饰键组合仍然有效"
                ) {
                    VStack(spacing: 0) {
                        fixedRow("方向上 / 下 / 左 / 右", "移动文字光标，按住连续移动")
                        rowDivider
                        fixedRow("中间键", "Return")
                        rowDivider
                        fixedRow("返回键", "Delete，删除前一个字符")
                    }
                    .settingsPanel(cornerRadius: 12)
                }
            }
            .padding(.leading, 32)
            .padding(.trailing, 36)
            .padding(.top, 28)
            .padding(.bottom, 14)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.content)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(AppTheme.hairline)
            .frame(height: 1)
            .padding(.leading, 14)
    }

    private func settingSlider(title: String, value: Binding<Double>) -> some View {
        HStack(spacing: 14) {
            Text(title)
                .font(.callout)
                .frame(width: 90, alignment: .leading)
            Slider(value: value, in: 0.4...2.8)
                .tint(AppTheme.blue)
            Text(String(format: "%.1f", value.wrappedValue))
                .font(.callout.monospacedDigit())
                .foregroundStyle(AppTheme.secondary)
                .frame(width: 56, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var modifierRow: some View {
        HStack(spacing: 14) {
            Text("修饰键")
                .font(.callout)
                .frame(width: 90, alignment: .leading)
            Menu {
                Button("关闭") { environment.setDragModifier(nil) }
                ForEach(RemoteControl.allCases, id: \.self) { control in
                    Button(control.title) { environment.setDragModifier(control) }
                }
            } label: {
                HStack {
                    Text(environment.model.mapping.modifier?.title ?? "关闭")
                        .font(.callout)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondary)
                }
                .padding(.horizontal, 12)
                .frame(width: 116, height: 32)
                .settingsPanel(cornerRadius: 8)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            Text("默认静音键，短按执行自己的功能，按住再按其他键执行组合映射")
                .font(.caption)
                .foregroundStyle(AppTheme.secondary)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
    }

    private func fixedRow(_ key: String, _ value: String) -> some View {
        HStack(spacing: 16) {
            Text(key)
                .font(.callout)
                .frame(width: 160, alignment: .leading)
            Spacer()
            Text(value)
                .font(.caption)
                .foregroundStyle(AppTheme.secondary)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }
}
