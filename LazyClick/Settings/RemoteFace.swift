import LazyClickCore
import SwiftUI

/// Front view of the A2854. The body is about 35 × 136 mm, so the drawing is tall and narrow.
/// The side Siri button is the only control not on that face; it sits just past the right edge.
/// Drag a control onto a function to bind it. Unbound controls are gray; bound ones are black.
struct RemoteFace: View {
    var active: Set<RemoteControl>
    var map: BindingMap
    var dragModifier: RemoteControl?
    var onDrag: (WireDrag?) -> Void
    var onDrop: (RemoteControl, CGPoint) -> Void

    private let width: CGFloat = 128
    private let height: CGFloat = 500
    private let corner: CGFloat = 32
    private let clickpadCenter = CGPoint(x: 64, y: 108)
    private let orbit: CGFloat = 41

    var body: some View {
        ZStack(alignment: .topLeading) {
            bodyShape
            micHole
            powerButton
            clickpadRing
            ringButton(.ringUp, angle: -90)
            ringButton(.ringRight, angle: 0)
            ringButton(.ringDown, angle: 90)
            ringButton(.ringLeft, angle: 180)
            centerButton
            faceButton(.back, at: CGPoint(x: 36, y: 200), diameter: 32, icon: "chevron.left")
            faceButton(.tv, at: CGPoint(x: 92, y: 200), diameter: 32, icon: "tv")
            faceButton(.playPause, at: CGPoint(x: 36, y: 246), diameter: 32, icon: "playpause")
            faceButton(.mute, at: CGPoint(x: 36, y: 292), diameter: 32, icon: "speaker.slash")
            volumeRocker
            siriNub
        }
        .frame(width: width + 18, height: height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.15), value: map)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Apple TV 遥控器")
    }

    private var bodyShape: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.94, green: 0.94, blue: 0.95), location: 0),
                        .init(color: Color(red: 0.84, green: 0.84, blue: 0.86), location: 0.42),
                        .init(color: Color(red: 0.70, green: 0.70, blue: 0.73), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            }
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Color.white.opacity(0.7), lineWidth: 1)
                    .blur(radius: 0.4)
                    .mask(alignment: .top) {
                        Rectangle().frame(height: 24)
                    }
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }

    private var micHole: some View {
        Capsule()
            .fill(Color.black.opacity(0.78))
            .frame(width: 4, height: 3)
            .position(x: 64, y: 22)
            .accessibilityHidden(true)
    }

    private var powerButton: some View {
        let tone = tone(.power)
        return wireSource(.power) {
            ZStack {
                Circle()
                    .stroke(tone.power, lineWidth: 1.2)
                Image(systemName: "power")
                    .font(.system(size: 9, weight: .regular))
                    .foregroundStyle(tone.power)
            }
            .frame(width: 20, height: 20)
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .position(x: 102, y: 30)
    }

    private var clickpadRing: some View {
        Circle()
            .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
            .frame(width: 104, height: 104)
            .position(clickpadCenter)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func ringButton(_ control: RemoteControl, angle: Double) -> some View {
        let tone = tone(control)
        return wireSource(control) {
            Circle()
                .fill(tone == .hot ? Color.accentColor : tone.fill)
                .overlay {
                    if tone != .hot {
                        Circle().stroke(tone.ringStroke, lineWidth: 1)
                    }
                }
                .frame(width: tone == .hot ? 14 : 12, height: tone == .hot ? 14 : 12)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .position(ringPoint(angle: angle))
    }

    private var centerButton: some View {
        let tone = tone(.center)
        return wireSource(.center) {
            ZStack {
                if tone == .unbound {
                    Circle().fill(tone.fill)
                } else {
                    Circle().fill(centerGradient)
                }
                if tone == .hot {
                    Circle().fill(Color.accentColor.opacity(0.72))
                }
                Circle()
                    .stroke(Color.white.opacity(tone == .unbound ? 0.35 : 0.16), lineWidth: 1)
            }
            .frame(width: 66, height: 66)
            .contentShape(Circle())
        }
        .position(clickpadCenter)
    }

    private var centerGradient: RadialGradient {
        RadialGradient(
            colors: [
                Color(white: 0.16),
                Color(red: 0.05, green: 0.05, blue: 0.06)
            ],
            center: .topLeading,
            startRadius: 4,
            endRadius: 60
        )
    }

    private var volumeRocker: some View {
        VStack(spacing: 0) {
            volumeHalf(.volumeUp, icon: "plus")
            volumeHalf(.volumeDown, icon: "minus")
        }
        .frame(width: 32, height: 78)
        .clipShape(Capsule())
        .overlay {
            Capsule()
                .stroke(Color.black.opacity(0.12), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .position(x: 92, y: 269)
    }

    private func volumeHalf(_ control: RemoteControl, icon: String) -> some View {
        let tone = tone(control)
        return wireSource(control) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tone.icon)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(tone.fill)
                .contentShape(Rectangle())
        }
    }

    private var siriNub: some View {
        let tone = tone(.siri)
        return wireSource(.siri) {
            Capsule()
                .fill(tone.fill)
                .overlay {
                    Capsule().stroke(Color.primary.opacity(0.28), lineWidth: 0.7)
                }
                .frame(width: 12, height: 26)
                .frame(width: 20, height: 36)
                .contentShape(Capsule())
                .shadow(color: .black.opacity(0.18), radius: 1.5, x: 1, y: 0)
        }
        .position(x: 128, y: 116)
    }

    private func faceButton(_ control: RemoteControl, at point: CGPoint, diameter: CGFloat, icon: String) -> some View {
        let tone = tone(control)
        return wireSource(control) {
            ZStack {
                Circle()
                    .fill(tone.fill)
                if tone == .unbound {
                    Circle()
                        .stroke(Color.black.opacity(0.14), lineWidth: 1)
                }
                Image(systemName: icon)
                    .font(.system(size: diameter * 0.34, weight: .regular))
                    .foregroundStyle(tone.icon)
            }
            .frame(width: diameter, height: diameter)
            .padding(4)
            .contentShape(Circle())
        }
        .position(point)
    }

    private func ringPoint(angle: Double) -> CGPoint {
        let radians = angle * .pi / 180
        return CGPoint(
            x: clickpadCenter.x + orbit * cos(radians),
            y: clickpadCenter.y + orbit * sin(radians)
        )
    }

    private func tone(_ control: RemoteControl) -> ControlTone {
        ControlTone(control, active: active, map: map)
    }

    private func hint(for control: RemoteControl) -> String {
        var parts = [control.title]
        if control == dragModifier {
            parts.append("拖拽修饰键")
        }
        if let function = map.function(for: control) {
            parts.append(function.title)
        }
        if parts.count == 1 {
            return "\(control.title)，拖到功能上连线"
        }
        return parts.joined(separator: " · ")
    }

    private func status(for control: RemoteControl) -> String {
        var parts: [String] = []
        if control == dragModifier {
            parts.append("拖拽修饰键")
        }
        if let title = map.function(for: control)?.title {
            parts.append(title)
        }
        return parts.isEmpty ? "未连接" : parts.joined(separator: " · ")
    }

    private func wireSource<V: View>(_ control: RemoteControl, @ViewBuilder content: () -> V) -> some View {
        content().modifier(
            WireSource(
                control: control,
                hint: hint(for: control),
                status: status(for: control),
                onDrag: onDrag,
                onDrop: onDrop
            )
        )
    }
}

private enum ControlTone: Equatable {
    case unbound
    case bound
    case hot

    init(_ control: RemoteControl, active: Set<RemoteControl>, map: BindingMap) {
        if active.contains(control) {
            self = .hot
        } else if map.function(for: control) != nil {
            self = .bound
        } else {
            self = .unbound
        }
    }

    var fill: Color {
        switch self {
        case .unbound: Color(white: 0.52)
        case .bound: Color(red: 0.08, green: 0.08, blue: 0.09)
        case .hot: .accentColor
        }
    }

    var icon: Color {
        switch self {
        case .unbound: Color.white.opacity(0.82)
        case .bound, .hot: Color.white.opacity(0.92)
        }
    }

    /// Power is an outline on the silver body, so gray and black are stroke colors.
    var power: Color {
        switch self {
        case .unbound: Color.black.opacity(0.28)
        case .bound: Color.black.opacity(0.72)
        case .hot: .accentColor
        }
    }

    /// Bound direction buttons sit on the black ring, so they need a light edge.
    var ringStroke: Color {
        switch self {
        case .unbound: Color.white.opacity(0.22)
        case .bound: Color.white.opacity(0.62)
        case .hot: .clear
        }
    }
}

private struct WireSource: ViewModifier {
    var control: RemoteControl
    var hint: String
    var status: String
    var onDrag: (WireDrag?) -> Void
    var onDrop: (RemoteControl, CGPoint) -> Void

    func body(content: Content) -> some View {
        content
            .anchorPreference(key: BoardPreferenceKey.self, value: .center) { anchor in
                BoardPreference(ports: [.control(control): anchor])
            }
            .gesture(drag)
            .help(hint)
            .accessibilityLabel(control.title)
            .accessibilityValue(status)
            .accessibilityHint("拖到功能上连线")
            .accessibilityAddTraits(.isButton)
            .pointerStyle(.grabIdle)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("board"))
            .onChanged { value in
                onDrag(WireDrag(control: control, point: value.location))
            }
            .onEnded { value in
                onDrop(control, value.location)
            }
    }
}
