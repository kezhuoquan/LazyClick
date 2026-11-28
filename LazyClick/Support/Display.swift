import Foundation
import LazyClickCore

enum AppDisplay {
    static let name: String = {
        if let localized = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String {
            return localized
        }
        if let bundled = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String {
            return bundled
        }
        return Locale.preferredLanguages.first?.hasPrefix("zh-Hans") == true ? "懒人点" : "LazyClick"
    }()
}

extension RemoteControl {
    var title: String {
        switch self {
        case .power: "电源"
        case .ringUp: "方向上"
        case .ringLeft: "方向左"
        case .center: "中间键"
        case .ringRight: "方向右"
        case .ringDown: "方向下"
        case .siri: "Siri"
        case .back: "返回"
        case .tv: "电视"
        case .playPause: "播放/暂停"
        case .mute: "静音"
        case .volumeUp: "音量加"
        case .volumeDown: "音量减"
        }
    }
}

extension FunctionID {
    var title: String {
        switch self {
        case .voiceInput: "语音输入"
        case .leftClick: "鼠标左键"
        case .rightClick: "鼠标右键"
        }
    }
}

extension MouseAction {
    var title: String {
        switch self {
        case .leftClick: "鼠标左键"
        case .rightClick: "鼠标右键"
        case .middleClick: "鼠标中键"
        case .doubleClick: "鼠标左键双击"
        case .scrollUp: "向上滚动"
        case .scrollDown: "向下滚动"
        case .scrollLeft: "向左滚动"
        case .scrollRight: "向右滚动"
        }
    }
}

extension MediaAction {
    var title: String {
        switch self {
        case .playPause: "播放/暂停"
        case .nextTrack: "下一首"
        case .previousTrack: "上一首"
        case .mute: "静音"
        case .volumeUp: "音量增加"
        case .volumeDown: "音量降低"
        case .brightnessUp: "亮度增加"
        case .brightnessDown: "亮度降低"
        }
    }
}

extension KeyboardShortcut {
    var displayName: String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        return result + Self.keyNames[keyCode, default: "键码 \(keyCode)"]
    }

    private static let keyNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "Return", 37: "L",
        38: "J", 39: "’", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "Delete", 53: "Esc", 65: "小键盘 .",
        67: "小键盘 *", 69: "小键盘 +", 75: "小键盘 /", 76: "小键盘 Return", 78: "小键盘 -",
        81: "小键盘 =", 82: "小键盘 0", 83: "小键盘 1", 84: "小键盘 2", 85: "小键盘 3",
        86: "小键盘 4", 87: "小键盘 5", 88: "小键盘 6", 89: "小键盘 7", 91: "小键盘 8",
        92: "小键盘 9", 96: "F5", 97: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        109: "F10", 111: "F12", 113: "F15", 115: "Home", 116: "Page Up", 117: "Forward Delete",
        118: "F4", 119: "End", 120: "F2", 121: "Page Down", 122: "F1", 123: "←", 124: "→",
        125: "↓", 126: "↑",
    ]
}

extension MappingAction {
    var title: String {
        switch self {
        case .mouse(let mouse): mouse.title
        case .shortcut(let shortcut): shortcut.displayName
        case .repeatingShortcut(let shortcut): "\(shortcut.displayName)（可按住）"
        case .media(let media): media.title
        case .voiceInput: "按住语音输入"
        case .surface(let surface):
            switch surface {
            case .move: "移动指针"
            case .scroll: "触摸滚动"
            case .drag: "鼠标拖拽"
            }
        }
    }
}
