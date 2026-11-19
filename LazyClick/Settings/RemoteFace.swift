import LazyClickCore
import SwiftUI

/// Front view of the A2854. The body is about 35 × 136 mm, so the drawing is tall and narrow.
/// The side Siri button is the only control not on that face; it sits just past the right edge.
struct RemoteFace: View {
    var active: Set<RemoteControl>

    private let width: CGFloat = 128
    private let height: CGFloat = 500
    private let corner: CGFloat = 32

    var body: some View {
        ZStack(alignment: .topLeading) {
            bodyShape
            micHole
            powerButton
            clickpad
            faceButton(.back, at: CGPoint(x: 36, y: 200), diameter: 32, icon: "chevron.left")
            faceButton(.tv, at: CGPoint(x: 92, y: 200), diameter: 32, icon: "tv")
            faceButton(.playPause, at: CGPoint(x: 36, y: 246), diameter: 32, icon: "playpause")
            faceButton(.mute, at: CGPoint(x: 36, y: 292), diameter: 32, icon: "speaker.slash")
            volumeRocker
            siriNub
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .padding(.trailing, 8)
        .accessibilityElement(children: .ignore)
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
    }

    private var micHole: some View {
        Capsule()
            .fill(Color.black.opacity(0.78))
            .frame(width: 4, height: 3)
            .position(x: 64, y: 22)
    }

    private var powerButton: some View {
        let hot = active.contains(.power)
        return ZStack {
            Circle()
                .stroke(hot ? Color.accentColor : Color.black.opacity(0.55), lineWidth: 1.2)
            Image(systemName: "power")
                .font(.system(size: 9, weight: .regular))
                .foregroundStyle(hot ? Color.accentColor : Color.black.opacity(0.72))
        }
        .frame(width: 20, height: 20)
        .position(x: 102, y: 30)
    }

    private var clickpad: some View {
        let outer: CGFloat = 104
        let inner: CGFloat = 66
        let orbit: CGFloat = 41
        return ZStack {
            Circle()
                .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
                .frame(width: outer, height: outer)
            ringDot(.ringUp, orbit: orbit, angle: -90)
            ringDot(.ringRight, orbit: orbit, angle: 0)
            ringDot(.ringDown, orbit: orbit, angle: 90)
            ringDot(.ringLeft, orbit: orbit, angle: 180)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(white: 0.16),
                            Color(red: 0.05, green: 0.05, blue: 0.06)
                        ],
                        center: .topLeading,
                        startRadius: 4,
                        endRadius: 60
                    )
                )
                .frame(width: inner, height: inner)
                .overlay {
                    Circle()
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                }
                .overlay {
                    if active.contains(.center) {
                        Circle().fill(Color.accentColor.opacity(0.72))
                    }
                }
        }
        .frame(width: outer, height: outer)
        .position(x: 64, y: 108)
    }

    private func ringDot(_ control: RemoteControl, orbit: CGFloat, angle: Double) -> some View {
        let hot = active.contains(control)
        return Circle()
            .fill(hot ? Color.accentColor : Color.white.opacity(0.72))
            .frame(width: hot ? 6 : 4, height: hot ? 6 : 4)
            .offset(x: orbit)
            .rotationEffect(.degrees(angle))
    }

    private var volumeRocker: some View {
        VStack(spacing: 0) {
            volumeHalf(.volumeUp, icon: "plus")
            volumeHalf(.volumeDown, icon: "minus")
        }
        .frame(width: 32, height: 78)
        .background(Color(red: 0.08, green: 0.08, blue: 0.09))
        .clipShape(Capsule())
        .position(x: 92, y: 269)
    }

    private func volumeHalf(_ control: RemoteControl, icon: String) -> some View {
        let hot = active.contains(control)
        return Image(systemName: icon)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.92))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(hot ? Color.accentColor : Color.clear)
    }

    private var siriNub: some View {
        let hot = active.contains(.siri)
        return Capsule()
            .fill(hot ? Color.accentColor : Color(red: 0.10, green: 0.10, blue: 0.11))
            .overlay {
                Capsule().stroke(Color.black.opacity(0.25), lineWidth: 0.5)
            }
            .frame(width: 12, height: 26)
            .shadow(color: .black.opacity(0.18), radius: 1.5, x: 1, y: 0)
            .position(x: 128, y: 116)
    }

    private func faceButton(_ control: RemoteControl, at point: CGPoint, diameter: CGFloat, icon: String) -> some View {
        let hot = active.contains(control)
        return ZStack {
            Circle()
                .fill(hot ? Color.accentColor : Color(red: 0.08, green: 0.08, blue: 0.09))
            Image(systemName: icon)
                .font(.system(size: diameter * 0.34, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.92))
        }
        .frame(width: diameter, height: diameter)
        .position(point)
    }
}
