import AppKit
import SwiftUI

enum AppTheme {
    static let sidebar = adaptive(light: 0xF4F4F6, dark: 0x25262D)
    static let content = adaptive(light: 0xFFFFFF, dark: 0x1F2026)
    static let header = adaptive(light: 0xFFFFFF, dark: 0x1F2026)
    static let card = adaptive(light: 0xFFFFFF, dark: 0x26272D)
    static let control = adaptive(light: 0xF7F7F9, dark: 0x303138)
    static let selected = adaptive(light: 0xFFFFFF, dark: 0x37383F)
    static let text = adaptive(light: 0x1D1D22, dark: 0xF5F5F7)
    static let secondary = adaptive(light: 0x55555C, dark: 0x9B9BA4)
    static let tertiary = adaptive(light: 0x9B9BA3, dark: 0x6D6D76)
    static let border = adaptive(light: 0xE5E5EA, dark: 0x383940)
    static let hairline = adaptive(light: 0xE5E5EA, dark: 0x303137)
    static let blue = adaptive(light: 0x007AFF, dark: 0x0A84FF)

    private static func adaptive(light lightHex: UInt32, dark darkHex: UInt32) -> Color {
        let light = NSColor(rgb: lightHex)
        let dark = NSColor(rgb: darkHex)
        let dynamic = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
        return Color(nsColor: dynamic)
    }
}

extension NSColor {
    fileprivate convenience init(rgb: UInt32) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension View {
    func settingsPanel(cornerRadius: CGFloat = 10) -> some View {
        background(AppTheme.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AppTheme.border, lineWidth: 1)
            }
    }
}

struct SettingsButtonStyle: ButtonStyle {
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .foregroundStyle(destructive ? Color.red.opacity(0.9) : AppTheme.text)
            .padding(.horizontal, 13)
            .frame(minHeight: 32)
            .background(
                configuration.isPressed ? AppTheme.selected : AppTheme.control,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(destructive ? Color.red.opacity(0.22) : AppTheme.border)
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct SettingsBadge: View {
    var text: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .frame(minWidth: 84, minHeight: 24)
        .background(color.opacity(0.10), in: Capsule())
    }
}

struct SettingsSection<Content: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: subtitle == nil ? 8 : 11) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.secondary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondary)
                }
            }
            content
        }
    }
}
