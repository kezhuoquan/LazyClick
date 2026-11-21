import LazyClickCore

extension RemoteControl {
    var title: String {
        switch self {
        case .power: "电源"
        case .ringUp: "方向上"
        case .ringLeft: "方向左"
        case .center: "中心"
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

    var subtitle: String {
        switch self {
        case .voiceInput: "按住开始系统听写，松开切回原声卡"
        case .leftClick: "按下按住，松开抬起。按下时触摸面不会移动指针"
        case .rightClick: "按下按住，松开抬起。按下时触摸面不会移动指针"
        }
    }

    var systemImage: String {
        switch self {
        case .voiceInput: "waveform"
        case .leftClick: "cursorarrow"
        case .rightClick: "cursorarrow.rays"
        }
    }
}
