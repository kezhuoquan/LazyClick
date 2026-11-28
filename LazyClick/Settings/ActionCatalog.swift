import LazyClickCore

struct ActionOption: Identifiable, Hashable {
    var title: String
    var action: MappingAction
    var id: String { title }
}

struct ActionCategory: Identifiable, Hashable {
    var title: String
    var options: [ActionOption]
    var id: String { title }
}

/// The settings menu is data-driven. Adding an action here and in FunctionRunner
/// does not require changing individual trigger editors or the remote drawing.
enum ActionCatalog {
    static let categories = [
        ActionCategory(
            title: "鼠标", options: MouseAction.allCases.map { ActionOption(title: $0.title, action: .mouse($0)) }),
        ActionCategory(title: "键盘", options: keyboard),
        ActionCategory(title: "常用快捷键", options: shortcuts),
        ActionCategory(
            title: "媒体", options: MediaAction.allCases.map { ActionOption(title: $0.title, action: .media($0)) }),
        ActionCategory(title: "语音", options: [ActionOption(title: "按住语音输入", action: .voiceInput)]),
    ]

    private static let keyboard = [
        ActionOption(title: "Return", action: .shortcut(.returnKey)),
        ActionOption(title: "Esc", action: .shortcut(.escape)),
        ActionOption(title: "Tab", action: .shortcut(KeyboardShortcut(keyCode: 48))),
        ActionOption(title: "Delete", action: .repeatingShortcut(.delete)),
        ActionOption(title: "Space", action: .shortcut(KeyboardShortcut(keyCode: 49))),
        ActionOption(title: "方向 ←（可按住）", action: .repeatingShortcut(.leftArrow)),
        ActionOption(title: "方向 →（可按住）", action: .repeatingShortcut(.rightArrow)),
        ActionOption(title: "方向 ↑（可按住）", action: .repeatingShortcut(.upArrow)),
        ActionOption(title: "方向 ↓（可按住）", action: .repeatingShortcut(.downArrow)),
        ActionOption(title: "Page Up", action: .shortcut(KeyboardShortcut(keyCode: 116))),
        ActionOption(title: "Page Down", action: .shortcut(KeyboardShortcut(keyCode: 121))),
        ActionOption(title: "Home", action: .shortcut(KeyboardShortcut(keyCode: 115))),
        ActionOption(title: "End", action: .shortcut(KeyboardShortcut(keyCode: 119))),
    ]

    private static let shortcuts = [
        ActionOption(title: "复制 ⌘C", action: .shortcut(KeyboardShortcut(keyCode: 8, modifiers: [.command]))),
        ActionOption(title: "粘贴 ⌘V", action: .shortcut(KeyboardShortcut(keyCode: 9, modifiers: [.command]))),
        ActionOption(title: "撤销 ⌘Z", action: .shortcut(KeyboardShortcut(keyCode: 6, modifiers: [.command]))),
        ActionOption(title: "聚焦搜索 ⌘Space", action: .shortcut(KeyboardShortcut(keyCode: 49, modifiers: [.command]))),
        ActionOption(title: "切换 App ⌘Tab", action: .shortcut(KeyboardShortcut(keyCode: 48, modifiers: [.command]))),
        ActionOption(title: "关闭窗口 ⌘W", action: .shortcut(KeyboardShortcut(keyCode: 13, modifiers: [.command]))),
        ActionOption(title: "最小化 ⌘M", action: .shortcut(KeyboardShortcut(keyCode: 46, modifiers: [.command]))),
        ActionOption(title: "调度中心 ⌃↑", action: .shortcut(KeyboardShortcut(keyCode: 126, modifiers: [.control]))),
        ActionOption(title: "截屏 ⌘⇧3", action: .shortcut(KeyboardShortcut(keyCode: 20, modifiers: [.command, .shift]))),
        ActionOption(
            title: "区域截屏 ⌘⇧4", action: .shortcut(KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift]))),
        ActionOption(
            title: "锁定屏幕 ⌃⌘Q", action: .shortcut(KeyboardShortcut(keyCode: 12, modifiers: [.control, .command]))),
    ]
}

extension MappingAction {
    var systemImage: String {
        switch self {
        case .mouse(let mouse):
            switch mouse {
            case .leftClick: "cursorarrow"
            case .rightClick, .doubleClick: "cursorarrow.rays"
            case .middleClick: "cursorarrow.square"
            case .scrollUp, .scrollDown, .scrollLeft, .scrollRight: "scroll"
            }
        case .shortcut, .repeatingShortcut: "command"
        case .media(let media):
            switch media {
            case .playPause: "playpause"
            case .nextTrack: "forward.end"
            case .previousTrack: "backward.end"
            case .mute: "speaker.slash"
            case .volumeUp: "speaker.wave.2"
            case .volumeDown: "speaker.wave.1"
            case .brightnessUp, .brightnessDown: "sun.max"
            }
        case .voiceInput: "mic"
        case .surface: "hand.draw"
        }
    }
}
