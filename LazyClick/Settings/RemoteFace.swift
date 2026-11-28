import LazyClickCore
import SwiftUI

/// A2854 drawing based on the design source's 150 × 583 pt geometry.
struct RemoteFace: View {
    var active: Set<RemoteControl>
    var selected: RemoteControl
    var modifier: RemoteControl?
    var configured: Set<RemoteControl>
    var onSelect: (RemoteControl) -> Void

    private let clickpadCenter = CGPoint(x: 75, y: 116)
    private let orbit = 52.0
    private let keyBlack = Color(.sRGB, red: 0.086, green: 0.086, blue: 0.102)
    private let keyBlack2 = Color(.sRGB, red: 0.129, green: 0.129, blue: 0.149)

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 29, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(.sRGB, red: 0.957, green: 0.961, blue: 0.969),
                            Color(.sRGB, red: 0.827, green: 0.835, blue: 0.859),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.45)).padding(1))
                .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
                .frame(width: 150, height: 583)

            Capsule()
                .fill(Color.black)
                .frame(width: 10, height: 3)
                .position(x: 67, y: 15.5)

            Circle()
                .fill(keyBlack)
                .frame(width: 124, height: 124)
                .position(clickpadCenter)

            controlButton(
                .power, at: CGPoint(x: 123, y: 25), size: 30, icon: "power", iconSize: 12, color: Color(white: 0.11))
            ringButton(.ringUp, angle: -90)
            ringButton(.ringRight, angle: 0)
            ringButton(.ringDown, angle: 90)
            ringButton(.ringLeft, angle: 180)
            controlButton(.center, at: clickpadCenter, size: 78, icon: "", color: keyBlack2)
            controlButton(.back, at: CGPoint(x: 41, y: 225), size: 54, icon: "chevron.left", iconSize: 17)
            controlButton(.tv, at: CGPoint(x: 109, y: 225), size: 54, icon: "tv", iconSize: 19)
            controlButton(.playPause, at: CGPoint(x: 41, y: 289), size: 54, icon: "playpause", iconSize: 17)
            controlButton(.mute, at: CGPoint(x: 41, y: 353), size: 54, icon: "speaker.slash", iconSize: 20)
            volumeRocker
            siriButton
        }
        .frame(width: 166, height: 583, alignment: .topLeading)
        .animation(.easeOut(duration: 0.14), value: selected)
        .animation(.easeOut(duration: 0.14), value: active)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Apple TV 遥控器")
    }

    private func ringButton(_ control: RemoteControl, angle: Double) -> some View {
        let radians = angle * .pi / 180
        let point = CGPoint(
            x: clickpadCenter.x + orbit * cos(radians),
            y: clickpadCenter.y + orbit * sin(radians)
        )
        let color: Color =
            active.contains(control) ? .orange : selected == control ? AppTheme.blue : Color.white.opacity(0.20)
        return Button {
            onSelect(control)
        } label: {
            Circle()
                .fill(color)
                .frame(width: selected == control ? 7 : 4, height: selected == control ? 7 : 4)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .position(point)
        .help(control.title)
        .accessibilityLabel(control.title)
    }

    private var volumeRocker: some View {
        ZStack {
            Capsule().fill(keyBlack2)
            if selected == .volumeUp || active.contains(.volumeUp) {
                Circle()
                    .fill(active.contains(.volumeUp) ? .orange : AppTheme.blue)
                    .frame(width: 54, height: 54)
                    .position(x: 27, y: 29)
            }
            if selected == .volumeDown || active.contains(.volumeDown) {
                Circle()
                    .fill(active.contains(.volumeDown) ? .orange : AppTheme.blue)
                    .frame(width: 54, height: 54)
                    .position(x: 27, y: 91)
            }
            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(width: 34, height: 1)
                .position(x: 27, y: 58)
            VStack(spacing: 0) {
                volumeHalf(.volumeUp, icon: "plus")
                volumeHalf(.volumeDown, icon: "minus")
            }
        }
        .frame(width: 54, height: 118)
        .clipShape(Capsule())
        .position(x: 109, y: 321)
    }

    private func volumeHalf(_ control: RemoteControl, icon: String) -> some View {
        Button {
            onSelect(control)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 54, height: 59)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(control.title)
        .accessibilityLabel(control.title)
    }

    private var siriButton: some View {
        Button {
            onSelect(.siri)
        } label: {
            Capsule()
                .fill(
                    active.contains(.siri)
                        ? Color.orange
                        : selected == .siri ? AppTheme.blue : Color(.sRGB, red: 0.718, green: 0.725, blue: 0.749)
                )
                .frame(width: 7, height: 42)
                .overlay(Capsule().stroke(.black.opacity(0.10)))
                .frame(width: 18, height: 48)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .position(x: 149.5, y: 117)
        .help("Siri")
        .accessibilityLabel("Siri")
    }

    private func controlButton(
        _ control: RemoteControl,
        at point: CGPoint,
        size: CGFloat,
        icon: String,
        iconSize: CGFloat = 16,
        color: Color? = nil
    ) -> some View {
        let fill: Color = active.contains(control) ? .orange : selected == control ? AppTheme.blue : color ?? keyBlack2
        return Button {
            onSelect(control)
        } label: {
            ZStack {
                Circle().fill(fill)
                if !icon.isEmpty {
                    Image(systemName: icon)
                        .font(.system(size: iconSize, weight: .regular))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .position(point)
        .help(control == modifier ? "\(control.title) · 当前修饰键" : control.title)
        .accessibilityLabel(control.title)
        .accessibilityAddTraits(selected == control ? .isSelected : [])
    }
}
