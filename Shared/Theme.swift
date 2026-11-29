import AppKit
import SwiftUI

// Neutral graphite surfaces; the only saturated colour is the clubs' own kit, shown as
// flat, hard-edged swatches with their real pattern. The scorebug stays dark in both
// appearances.

enum Palette {
    static let background = Color(light: 0xEFEFED, dark: 0x1A1A1B)
    static let surface = Color(light: 0xFFFFFF, dark: 0x252526)
    static let scorebug = Color(light: 0x141414, dark: 0x000000)
    static let scorebugInk = Color(light: 0xF4F4F2, dark: 0xF4F4F2)
    static let ink = Color(light: 0x141414, dark: 0xF2F2F0)
    static let inkSecondary = Color(light: 0x48484B, dark: 0xA3A3A6)
    static let inkTertiary = Color(light: 0x69696D, dark: 0x86868A)
    static let hairline = Color(light: 0x000000, dark: 0xFFFFFF).opacity(0.09)
    static let live = Color(light: 0xD70015, dark: 0xFF453A)
    static let warning = Color(light: 0xB25E00, dark: 0xFF9F0A)
}

enum Typeface {
    /// Condensed heavy numerals, the scoreboard voice.
    static func score(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.compressed).monospacedDigit()
    }

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.condensed)
    }

    static func team(_ size: CGFloat, emphasised: Bool = true) -> Font {
        .system(size: size, weight: emphasised ? .semibold : .medium)
    }

    static func label(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold).width(.condensed).monospacedDigit()
    }
}

// MARK: - Kits

struct Kit {
    enum Pattern { case solid, stripes }

    let primary: Color
    /// Trim on solid kits, the second stripe colour on striped ones.
    let secondary: Color
    var pattern: Pattern = .solid
}

struct ClubIdentity {
    let code: String
    let kit: Kit
}

extension Team {
    var identity: ClubIdentity {
        Self.identities[id] ?? ClubIdentity(code: String(shortName.prefix(3)).uppercased(),
                                            kit: Kit(primary: Color(hex: 0x8A8A8E), secondary: .white))
    }

    var kit: Kit { identity.kit }
    var code: String { identity.code }

    // Home kits, at their real colours. Swatches sit on neutral graphite, so nothing
    // needs lifting for dark mode; white kits are edged by their trim.
    private static let identities: [String: ClubIdentity] = [
        "1": .init(code: "MUN", kit: Kit(primary: Color(hex: 0xDA291C), secondary: .white)),
        "2": .init(code: "LEE", kit: Kit(primary: .white, secondary: Color(hex: 0x1D428A))),
        "3": .init(code: "ARS", kit: Kit(primary: Color(hex: 0xEF0107), secondary: .white)),
        "4": .init(code: "NEW", kit: Kit(primary: Color(hex: 0x241F20), secondary: .white, pattern: .stripes)),
        "6": .init(code: "TOT", kit: Kit(primary: .white, secondary: Color(hex: 0x132257))),
        "7": .init(code: "AVL", kit: Kit(primary: Color(hex: 0x670E36), secondary: Color(hex: 0x95BFE5))),
        "8": .init(code: "CHE", kit: Kit(primary: Color(hex: 0x034694), secondary: .white)),
        "9": .init(code: "COV", kit: Kit(primary: Color(hex: 0x59CBE8), secondary: .white)),
        "11": .init(code: "EVE", kit: Kit(primary: Color(hex: 0x003399), secondary: .white)),
        "14": .init(code: "LIV", kit: Kit(primary: Color(hex: 0xC8102E), secondary: .white)),
        "17": .init(code: "NFO", kit: Kit(primary: Color(hex: 0xDD0000), secondary: .white)),
        "31": .init(code: "CRY", kit: Kit(primary: Color(hex: 0x1B458F), secondary: Color(hex: 0xC4122E), pattern: .stripes)),
        "36": .init(code: "BHA", kit: Kit(primary: Color(hex: 0x0057B8), secondary: .white, pattern: .stripes)),
        "40": .init(code: "IPS", kit: Kit(primary: Color(hex: 0x3A64A3), secondary: .white)),
        "43": .init(code: "MCI", kit: Kit(primary: Color(hex: 0x6CABDD), secondary: .white)),
        "54": .init(code: "FUL", kit: Kit(primary: .white, secondary: Color(hex: 0x111111))),
        "56": .init(code: "SUN", kit: Kit(primary: Color(hex: 0xEB172B), secondary: .white, pattern: .stripes)),
        "88": .init(code: "HUL", kit: Kit(primary: Color(hex: 0xF5A12D), secondary: Color(hex: 0x111111), pattern: .stripes)),
        "91": .init(code: "BOU", kit: Kit(primary: Color(hex: 0xDA291C), secondary: Color(hex: 0x111111), pattern: .stripes)),
        "94": .init(code: "BRE", kit: Kit(primary: Color(hex: 0xE30613), secondary: .white, pattern: .stripes)),
    ]
}

/// A flat piece of kit: vertical stripes, or a solid body with a trim on the inner edge.
struct KitSwatch: View {
    let kit: Kit
    /// Which side faces the scorebug; solid kits carry their trim there.
    var trimEdge: HorizontalEdge = .trailing
    var stripeWidth: CGFloat = 4
    var trimWidth: CGFloat = 2

    var body: some View {
        switch kit.pattern {
        case .stripes:
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(kit.primary))
                var x: CGFloat = stripeWidth
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: 0, width: stripeWidth, height: size.height)),
                                 with: .color(kit.secondary))
                    x += stripeWidth * 2
                }
            }
        case .solid:
            HStack(spacing: 0) {
                if trimEdge == .leading { kit.secondary.frame(width: trimWidth) }
                kit.primary
                if trimEdge == .trailing { kit.secondary.frame(width: trimWidth) }
            }
        }
    }
}

/// A fixture's surface: flat graphite with each club's kit tab at its outer edge.
struct KitField: View {
    let home: Kit
    let away: Kit
    var tabWidth: CGFloat = 16
    var stripeWidth: CGFloat = 4
    var trimWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Palette.surface
            HStack(spacing: 0) {
                KitSwatch(kit: home, trimEdge: .trailing, stripeWidth: stripeWidth, trimWidth: trimWidth)
                    .frame(width: tabWidth)
                Spacer(minLength: 0)
                KitSwatch(kit: away, trimEdge: .leading, stripeWidth: stripeWidth, trimWidth: trimWidth)
                    .frame(width: tabWidth)
            }
        }
    }
}

// MARK: - Controls

/// Instant press feedback: a small scale on mouse-down, critically damped release.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
    }
}

/// Pulsing live dot. Holds still when Reduce Motion is on.
struct LiveDot: View {
    var size: CGFloat = 6
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(Palette.live)
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(Palette.live.opacity(0.35))
                    .scaleEffect(pulse ? 2.4 : 1)
                    .opacity(pulse ? 0 : 1)
            }
            .onAppear {
                guard animated, !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}

// MARK: - Helpers

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
