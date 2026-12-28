import AppKit
import SwiftUI

enum Theme: String, CaseIterable {
    case system, light, dark
    var name: String {
        switch self { case .system: t("Mac 따라가기", "Same as Mac"); case .light: t("밝게", "Light"); case .dark: t("어둡게", "Dark") }
    }
    /// 막대와 창을 한꺼번에 바꾼다
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// 밝은 모드와 어두운 모드의 색. 글자 대비는 ./build.sh render 가 잰다.
struct Look {
    let light: Bool
    init(_ scheme: ColorScheme) { light = scheme == .light }

    var ink: Color { light ? Self.rgb(0x15171C) : .white }
    var soft: Color { ink.opacity(light ? 0.78 : 0.84) }
    var good: Color { Self.rgb(light ? 0x0B5D3B : 0x6CF0AE) }
    var warn: Color { Self.rgb(light ? 0x7A3E00 : 0xFFCB6B) }
    /// good, warn 위에 얹는 글자
    var onAccent: Color { light ? .white : Self.rgb(0x15171C) }
    /// 유리 위에 까는 바탕. 뒤에 무엇이 있어도 글자가 읽힐 만큼만 진하다.
    var tint: Color { light ? Self.rgb(0xF7F9FC) : Self.rgb(0x15181F) }
    var card: Color { .white.opacity(light ? 0.6 : 0.09) }
    var button: Color { ink.opacity(light ? 0.10 : 0.14) }

    func color(_ guide: Guide) -> Color {
        switch guide { case .waiting: ink; case .closer: warn; case .good: good }
    }

    static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// 창 뒤가 비치는 유리 바탕. macOS 26부터는 시스템 유리, 그 전에는 흐림 효과.
struct GlassCapsule: View {
    static let tintOpacity = 0.74
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let look = Look(scheme)
        ZStack {
            if !opaque { glass }
            Capsule().fill(look.tint.opacity(opaque ? 1 : Self.tintOpacity))
            Capsule().fill(LinearGradient(colors: [.white.opacity(look.light ? 0.5 : 0.16), .clear], startPoint: .top, endPoint: .center))
            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(look.light ? 0.95 : 0.5), .white.opacity(0.08), .white.opacity(0.25)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
        }
    }

    @ViewBuilder private var glass: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: Capsule())
        } else {
            Blur()
        }
    }

    private struct Blur: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .popover
            view.blendingMode = .behindWindow
            view.state = .active              // 앱이 앞에 없어도 흐림을 유지한다
            let radius = Pill.size.height / 2
            let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2), flipped: false) { rect in
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                return true
            }
            mask.capInsets = NSEdgeInsets(top: 0, left: radius, bottom: 0, right: radius)
            mask.resizingMode = .stretch
            view.maskImage = mask
            return view
        }
        func updateNSView(_: NSVisualEffectView, context: Context) {}
    }
}

/// 메뉴에서 여는 창의 바탕
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let light = scheme == .light
        let sky: [UInt32] = light ? [0xC3DBF7, 0xE7E2F8, 0xFAE6E9] : [0x1B2740, 0x262342, 0x33243A]
        ZStack {
            LinearGradient(colors: sky.map(Look.rgb), startPoint: .topLeading, endPoint: .bottomTrailing)
            glow(light ? 0xA3C6F6 : 0x1F4478, at: UnitPoint(x: 0.12, y: 0.92), radius: 300)
            glow(light ? 0xFFFFFF : 0x4A3F78, at: UnitPoint(x: 0.9, y: 0.1), radius: 240)
        }
        .accessibilityHidden(true)
    }

    private func glow(_ hex: UInt32, at center: UnitPoint, radius: CGFloat) -> some View {
        RadialGradient(colors: [0.9, 0.5, 0.15, 0].map { Look.rgb(hex).opacity($0) }, center: center, startRadius: 0, endRadius: radius)
    }
}

struct SoftButton: ButtonStyle {
    var strong = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, strong: strong) }

    private struct Face: View {
        let configuration: Configuration
        let strong: Bool
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            let look = Look(scheme)
            configuration.label.font(.system(size: 13, weight: .semibold))
                .foregroundStyle(strong ? look.onAccent : look.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(strong ? look.good : look.button))
                .opacity(configuration.isPressed ? 0.7 : 1)
                .fixedSize()
        }
    }
}
