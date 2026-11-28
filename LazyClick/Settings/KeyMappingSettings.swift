import LazyClickCore
import SwiftUI

private enum MappingScope: Hashable {
    case global
    case application(String)
}

struct KeyMappingSettings: View {
    var environment: AppEnvironment
    @State private var scope: MappingScope = .global
    @State private var selected: RemoteControl = .volumeDown

    var body: some View {
        VStack(spacing: 0) {
            toolbar

            HStack(alignment: .top, spacing: 56) {
                VStack(spacing: 0) {
                    RemoteFace(
                        active: environment.model.pressed,
                        selected: selected,
                        modifier: environment.model.mapping.modifier,
                        configured: configuredControls,
                        onSelect: { selected = $0 }
                    )
                    .padding(.leading, 24)
                    .padding(.top, 26)
                    Spacer()
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiary)
                        .padding(.bottom, 2)
                }
                .frame(width: 316)
                .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 0) {
                    Text(selected.title)
                        .font(.system(size: 18, weight: .bold))
                    Text(scopeDescription)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondary)
                        .padding(.top, 5)

                    MappingActionEditor(
                        environment: environment,
                        scope: scope,
                        trigger: .button(selected),
                        title: "单按",
                        triggerTitle: selected.title
                    )
                    .padding(.top, 33)

                    if let modifier = environment.model.mapping.modifier, modifier != selected {
                        MappingActionEditor(
                            environment: environment,
                            scope: scope,
                            trigger: .button(selected, modifier: modifier),
                            title: "组合键（按住\(modifier.title)）",
                            triggerTitle: "\(modifier.title) + \(selected.title)"
                        )
                        .padding(.top, 24)
                    } else if selected == environment.model.mapping.modifier {
                        Label("短按执行自己的功能，按住用于组合键和触摸拖拽。", systemImage: "command")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondary)
                            .padding(.top, 20)
                    }

                    if let fixed = textInputFixedDescription {
                        Label(fixed, systemImage: "text.cursor")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 18)
                    }
                    if selected == .power {
                        Label("macOS 可能优先响应电源键，自定义功能不能保证阻止睡眠。", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.top, 18)
                    }
                    Spacer()
                    Text(combinationFooter)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiary)
                        .padding(.bottom, 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(AppTheme.content)
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Menu {
                Button("全局") { scope = .global }
                ForEach(configuredApps) { app in
                    Button(app.name) { scope = .application(app.id) }
                }
            } label: {
                HStack {
                    Text(scopeTitle).font(.callout)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondary)
                }
                .padding(.horizontal, 12)
                .frame(width: 140, height: 32)
                .settingsPanel(cornerRadius: 8)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)

            Menu {
                ForEach(availableApps) { app in
                    Button(app.name) {
                        environment.addApplication(app)
                        scope = .application(app.id)
                    }
                }
                if availableApps.isEmpty { Text("没有可添加的应用") }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("添加 App")
                }
                .font(.callout)
                .padding(.horizontal, 13)
                .frame(height: 32)
                .settingsPanel(cornerRadius: 8)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)

            Spacer()
            if case .application(let bundleID) = scope {
                Button("恢复跟随全局") { environment.resetApplication(bundleID) }
                    .buttonStyle(SettingsButtonStyle())
                Button("移除此 App") {
                    environment.removeApplication(bundleID)
                    scope = .global
                }
                .buttonStyle(SettingsButtonStyle(destructive: true))
            } else {
                Button("推荐设置") { environment.useRecommended() }
                    .buttonStyle(SettingsButtonStyle())
                Button("清空单键与组合") { environment.clearBindings() }
                    .buttonStyle(SettingsButtonStyle(destructive: true))
            }
        }
        .controlSize(.small)
    }

    private var configuredApps: [ApplicationChoice] {
        environment.model.mapping.applications.map { ApplicationChoice(id: $0.key, name: $0.value.displayName) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var availableApps: [ApplicationChoice] {
        environment.runningApplications.filter { environment.model.mapping.applications[$0.id] == nil }
    }

    private var bundleID: String? {
        if case .application(let bundleID) = scope { return bundleID }
        return nil
    }

    private var scopeTitle: String {
        guard let bundleID else { return "全局" }
        return environment.model.mapping.applications[bundleID]?.displayName ?? "App"
    }

    private var scopeDescription: String {
        bundleID == nil
            ? "全局配置是所有 App 的默认行为，可被 App 专属配置覆盖"
            : "只覆盖需要修改的按键，其余按键继续跟随全局"
    }

    private var configuredControls: Set<RemoteControl> {
        Set(
            RemoteControl.allCases.filter { control in
                if case .action = environment.resolvedAction(for: .button(control), bundleID: bundleID) {
                    return true
                }
                if let modifier = environment.model.mapping.modifier, modifier != control,
                    case .action = environment.resolvedAction(
                        for: .button(control, modifier: modifier), bundleID: bundleID)
                {
                    return true
                }
                return false
            })
    }

    private var caption: String {
        guard let modifier = environment.model.mapping.modifier?.title else {
            return "点击遥控器上的按键开始设置，修饰键已关闭"
        }
        return "点击遥控器上的按键开始设置，\(modifier)键为修饰键（M）"
    }

    private var combinationFooter: String {
        let modifier = environment.model.mapping.modifier?.title ?? "修饰键"
        return "短按执行按键自身功能，按住\(modifier)键再按其他键执行组合映射"
    }

    private var textInputFixedDescription: String? {
        switch selected {
        case .ringUp, .ringDown, .ringLeft, .ringRight:
            "文本输入框中的单按固定为移动光标；此处设置用于非输入状态，静音组合不受影响。"
        case .center:
            "文本输入框中的单按固定为 Return；此处设置用于非输入状态，静音组合不受影响。"
        case .back:
            "文本输入框中的单按固定为 Delete；此处设置用于非输入状态，静音组合不受影响。"
        default: nil
        }
    }
}

private struct MappingActionEditor: View {
    var environment: AppEnvironment
    var scope: MappingScope
    var trigger: InputTrigger
    var title: String
    var triggerTitle: String
    @State private var showingActions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.secondary)

            Button {
                showingActions.toggle()
            } label: {
                HStack(spacing: 13) {
                    Text(triggerTitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.text)
                        .padding(.horizontal, 9)
                        .frame(minHeight: 32)
                        .background(AppTheme.control, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border))
                    if let action = currentAction {
                        Image(systemName: action.systemImage)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppTheme.blue)
                            .frame(width: 20)
                    }
                    Text(summary)
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.tertiary)
                        .rotationEffect(.degrees(showingActions ? 90 : 0))
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .settingsPanel(cornerRadius: 12)
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(showingActions ? AppTheme.blue : .clear, lineWidth: 1.5)
                }
                .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingActions, arrowEdge: .bottom) {
                ActionDropdown(
                    triggerTitle: triggerTitle,
                    isApplication: bundleID != nil,
                    entry: entry,
                    selectedAction: explicitAction,
                    onInherit: {
                        selectEntry(nil)
                        showingActions = false
                    },
                    onDisabled: {
                        selectEntry(.disabled)
                        showingActions = false
                    },
                    onUnset: {
                        selectGlobal(nil)
                        showingActions = false
                    },
                    onSelect: { action in
                        select(action)
                        showingActions = false
                    },
                    onCustom: {
                        chooseCustomShortcut()
                        showingActions = false
                    }
                )
            }

            if let shortcut = editableShortcut {
                ShortcutRecorder(shortcut: shortcut) { newShortcut in
                    switch currentAction {
                    case .repeatingShortcut: select(.repeatingShortcut(newShortcut))
                    default: select(.shortcut(newShortcut))
                    }
                }
                .padding(.leading, 4)
            }
            if case .voiceInput = currentAction {
                Text("按住时开始系统听写，松开结束并切回原来的麦克风。首次使用请在“通用”中安装语音组件。")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondary)
            }
        }
    }

    private var bundleID: String? {
        if case .application(let bundleID) = scope { return bundleID }
        return nil
    }

    private var entry: MappingEntry? {
        bundleID.flatMap { environment.applicationEntry(for: trigger, bundleID: $0) }
    }

    private var currentAction: MappingAction? {
        if bundleID != nil {
            switch entry {
            case .disabled: return nil
            case .action(let action): return action
            case nil: return environment.globalAction(for: trigger)
            }
        }
        return environment.globalAction(for: trigger)
    }

    private var explicitAction: MappingAction? {
        if bundleID != nil {
            if case .action(let action) = entry { return action }
            return nil
        }
        return currentAction
    }

    private var summary: String {
        if bundleID != nil {
            switch entry {
            case nil: return "跟随全局 · \(environment.globalAction(for: trigger)?.title ?? "未设置")"
            case .disabled: return "无操作"
            case .action(let action): return action.title
            }
        }
        return currentAction?.title ?? "未设置"
    }

    private var editableShortcut: LazyClickCore.KeyboardShortcut? {
        if bundleID != nil, entry == nil { return nil }
        return switch currentAction {
        case .shortcut(let shortcut), .repeatingShortcut(let shortcut): shortcut
        default: nil
        }
    }

    private func chooseCustomShortcut() {
        let shortcut =
            editableShortcut ?? currentAction.flatMap { action in
                switch action {
                case .shortcut(let shortcut), .repeatingShortcut(let shortcut): shortcut
                default: nil
                }
            } ?? .returnKey
        select(.shortcut(shortcut))
    }

    private func select(_ action: MappingAction) {
        if bundleID != nil {
            selectEntry(.action(action))
        } else {
            selectGlobal(action)
        }
    }

    private func selectGlobal(_ action: MappingAction?) {
        environment.setGlobalAction(action, for: trigger)
    }

    private func selectEntry(_ entry: MappingEntry?) {
        guard let bundleID else { return }
        environment.setApplicationEntry(entry, for: trigger, bundleID: bundleID)
    }
}

private struct ActionDropdown: View {
    var triggerTitle: String
    var isApplication: Bool
    var entry: MappingEntry?
    var selectedAction: MappingAction?
    var onInherit: () -> Void
    var onDisabled: () -> Void
    var onUnset: () -> Void
    var onSelect: (MappingAction) -> Void
    var onCustom: () -> Void
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("选择功能")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(triggerTitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondary)
            }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiary)
                TextField("搜索功能…", text: $search)
                    .textFieldStyle(.plain)
                    .font(.callout)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(AppTheme.control, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border))

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if isApplication {
                        DropdownOptionRow(
                            icon: "arrow.uturn.backward",
                            title: "跟随全局",
                            selected: entry == nil,
                            action: onInherit
                        )
                        DropdownOptionRow(
                            icon: "slash.circle",
                            title: "无操作",
                            selected: isDisabled,
                            action: onDisabled
                        )
                    } else {
                        DropdownOptionRow(
                            icon: "minus.circle",
                            title: "未设置",
                            selected: selectedAction == nil,
                            action: onUnset
                        )
                    }
                    divider
                    ForEach(filteredCategories) { category in
                        Text(category.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.secondary)
                            .padding(.horizontal, 9)
                            .padding(.top, 8)
                            .padding(.bottom, 3)
                        ForEach(category.options) { option in
                            DropdownOptionRow(
                                icon: option.action.systemImage,
                                title: option.title,
                                selected: selectedAction == option.action,
                                action: { onSelect(option.action) }
                            )
                        }
                    }
                    if filteredCategories.isEmpty {
                        Text("没有匹配的功能")
                            .font(.callout)
                            .foregroundStyle(AppTheme.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    }
                    divider
                    DropdownOptionRow(
                        icon: "keyboard",
                        title: "自定义快捷键…",
                        selected: isCustomShortcut,
                        action: onCustom
                    )
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(14)
        .frame(width: 400, height: 480)
        .background(AppTheme.content)
    }

    private var filteredCategories: [ActionCategory] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ActionCatalog.categories }
        return ActionCatalog.categories.compactMap { category in
            let options = category.options.filter {
                $0.title.localizedCaseInsensitiveContains(query)
            }
            return options.isEmpty ? nil : ActionCategory(title: category.title, options: options)
        }
    }

    private var isDisabled: Bool {
        if case .disabled = entry { return true }
        return false
    }

    private var isCustomShortcut: Bool {
        switch selectedAction {
        case .shortcut: true
        default: false
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(AppTheme.hairline)
            .frame(height: 1)
            .padding(.vertical, 5)
    }
}

private struct DropdownOptionRow: View {
    var icon: String
    var title: String
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.blue)
                    .frame(width: 20)
                Text(title)
                    .font(.callout)
                    .foregroundStyle(AppTheme.text)
                    .lineLimit(1)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.blue)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(
                hovering ? AppTheme.control : .clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
