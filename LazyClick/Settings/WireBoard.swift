import LazyClickCore
import SwiftUI

enum PortID: Hashable {
    case control(RemoteControl)
    case function(FunctionID)
}

struct BoardPreference {
    var ports: [PortID: Anchor<CGPoint>] = [:]
    var cards: [FunctionID: Anchor<CGRect>] = [:]
}

struct BoardPreferenceKey: PreferenceKey {
    static var defaultValue = BoardPreference()

    static func reduce(value: inout BoardPreference, nextValue: () -> BoardPreference) {
        let next = nextValue()
        value.ports.merge(next.ports, uniquingKeysWith: { $1 })
        value.cards.merge(next.cards, uniquingKeysWith: { $1 })
    }
}

struct WireDrag: Equatable {
    var control: RemoteControl
    var point: CGPoint
}

struct BoardMetrics {
    var ports: [PortID: CGPoint] = [:]
    var cards: [FunctionID: CGRect] = [:]

    func function(at point: CGPoint) -> FunctionID? {
        for function in FunctionID.allCases {
            if let frame = cards[function], frame.insetBy(dx: -8, dy: -6).contains(point) {
                return function
            }
        }
        var best: (FunctionID, CGFloat)?
        for function in FunctionID.allCases {
            guard let center = ports[.function(function)] else { continue }
            let dx = center.x - point.x
            let dy = center.y - point.y
            let distance = (dx * dx + dy * dy).squareRoot()
            if distance < 28, best == nil || distance < best!.1 {
                best = (function, distance)
            }
        }
        return best?.0
    }
}

struct WireBoard: View {
    var environment: AppEnvironment
    @State private var drag: WireDrag?
    @State private var metrics = BoardMetrics()

    var body: some View {
        HStack(alignment: .center, spacing: 36) {
            VStack(spacing: 10) {
                RemoteFace(active: highlighted)
                Text("触摸面固定为鼠标移动")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            PortRail(
                pressed: environment.model.pressed,
                map: environment.model.map,
                dragging: drag?.control,
                onDrag: { drag = $0 },
                onDrop: drop
            )
            FunctionColumn(
                environment: environment,
                targeted: targetedFunction
            )
            .frame(width: 320)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named("board"))
        .overlayPreferenceValue(BoardPreferenceKey.self) { preference in
            GeometryReader { proxy in
                let resolved = BoardMetrics(
                    ports: preference.ports.mapValues { proxy[$0] },
                    cards: preference.cards.mapValues { proxy[$0] }
                )
                WireCanvas(map: environment.model.map, ports: resolved.ports, drag: drag)
                Color.clear
                    .onAppear { metrics = resolved }
                    .onChange(of: drag) { _, _ in metrics = resolved }
                    .onChange(of: proxy.size) { _, _ in metrics = resolved }
            }
            .allowsHitTesting(false)
        }
    }

    private var highlighted: Set<RemoteControl> {
        var set = environment.model.pressed
        if let control = drag?.control { set.insert(control) }
        return set
    }

    private var targetedFunction: FunctionID? {
        guard let drag else { return nil }
        return metrics.function(at: drag.point)
    }

    private func drop(_ control: RemoteControl, _ point: CGPoint) {
        if let function = metrics.function(at: point) {
            environment.bind(control, to: function)
        }
        drag = nil
    }
}

struct PortRail: View {
    var pressed: Set<RemoteControl>
    var map: BindingMap
    var dragging: RemoteControl?
    var onDrag: (WireDrag?) -> Void
    var onDrop: (RemoteControl, CGPoint) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(RemoteControl.railOrder, id: \.self) { control in
                railRow(control)
            }
        }
        .padding(.vertical, 8)
        .padding(.trailing, 8)
    }

    private func railRow(_ control: RemoteControl) -> some View {
        let hot = pressed.contains(control) || dragging == control
        let connected = map.function(for: control) != nil
        return HStack(spacing: 8) {
            PortDot(connected: connected, hot: hot)
                .anchorPreference(key: BoardPreferenceKey.self, value: .center) { anchor in
                    BoardPreference(ports: [.control(control): anchor])
                }
            Text(control.title)
                .font(.callout)
                .foregroundStyle(hot ? Color.accentColor : Color.primary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 8)
        .frame(width: 148)
        .background(hot ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .named("board"))
                .onChanged { value in
                    onDrag(WireDrag(control: control, point: value.location))
                }
                .onEnded { value in
                    onDrop(control, value.location)
                }
        )
    }
}

struct PortDot: View {
    var connected: Bool
    var hot: Bool

    var body: some View {
        Circle()
            .fill(connected || hot ? Color.accentColor : Color.white)
            .overlay {
                Circle().stroke(Color.accentColor, lineWidth: 2)
            }
            .frame(width: 12, height: 12)
            .shadow(color: connected ? Color.accentColor.opacity(0.45) : .clear, radius: 4)
    }
}

struct WireCanvas: View {
    var map: BindingMap
    var ports: [PortID: CGPoint]
    var drag: WireDrag?

    var body: some View {
        Canvas { context, _ in
            for (control, function) in map.assignments {
                guard let start = ports[.control(control)], let end = ports[.function(function)] else { continue }
                let dimmed = drag?.control == control
                stroke(curve(from: start, to: end), in: &context, opacity: dimmed ? 0.25 : 1)
            }
            if let drag, let start = ports[.control(drag.control)] {
                stroke(curve(from: start, to: drag.point), in: &context, dashed: true)
            }
        }
    }

    private func stroke(_ path: Path, in context: inout GraphicsContext, opacity: Double = 1, dashed: Bool = false) {
        let style = StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: dashed ? [7, 5] : [])
        context.stroke(path, with: .color(Color.accentColor.opacity(0.22 * opacity)), lineWidth: 7)
        context.stroke(path, with: .color(Color.accentColor.opacity(opacity)), style: style)
    }

    private func curve(from start: CGPoint, to end: CGPoint) -> Path {
        var path = Path()
        path.move(to: start)
        let bend = max(42, abs(end.x - start.x) * 0.45)
        path.addCurve(
            to: end,
            control1: CGPoint(x: start.x + bend, y: start.y),
            control2: CGPoint(x: end.x - bend, y: end.y)
        )
        return path
    }
}
