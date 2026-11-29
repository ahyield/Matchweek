import AppKit
import CoreText
import SwiftUI

// Scorebug v2: clean, minimal, elegant. One typeface (Geist), one accent (live red),
// one black plate. Apple owns the chrome; the scoreboard owns the canvas.

// MARK: - Palette

enum Palette {
    static let background = Color(light: 0xF5F5F3, dark: 0x161617)
    static let surface = Color(light: 0xFFFFFF, dark: 0x1F1F21)
    static let surfaceRaised = Color(light: 0xFAFAF9, dark: 0x27272A)
    static let scorebug = Color(light: 0x111113, dark: 0x000000)
    static let scorebugInk = Color(light: 0xF5F5F3, dark: 0xF5F5F3)
    /// 1pt inner stroke on the plate in dark mode; invisible in light.
    static let scorebugEdge = Color.dynamic(light: .clear, dark: .white.withAlphaComponent(0.08),
                                            contrastDark: .white.withAlphaComponent(0.20))
    static let ink = Color(light: 0x111113, dark: 0xF4F4F2)
    static let inkSecondary = Color(light: 0x5E5E63, dark: 0xA1A1A6)
    /// Lifted in dark to #8E8E92 so it clears 4.5:1 on `surface` (spec §5).
    static let inkTertiary = Color(light: 0x737378, dark: 0x8E8E92)
    static let hairline = Color.dynamic(light: NSColor(hex: 0x111113, alpha: 0.07), dark: .white.withAlphaComponent(0.06),
                                        contrastLight: NSColor(hex: 0x111113, alpha: 0.14),
                                        contrastDark: .white.withAlphaComponent(0.14))
    static let hairlineStrong = Color.dynamic(light: NSColor(hex: 0x111113, alpha: 0.13), dark: .white.withAlphaComponent(0.13))
    static let segmentTrack = Color.dynamic(light: NSColor(hex: 0x111113, alpha: 0.05), dark: .white.withAlphaComponent(0.06))
    static let segmentSelected = Color(light: 0xFFFFFF, dark: 0x3A3A3D)
    /// Only live play (including half-time) and red cards.
    static let live = Color(light: 0xD70015, dark: 0xFF453A)
    /// Only postponed, abandoned and offline.
    static let warning = Color(light: 0xA85A00, dark: 0xFF9F0A)
    static let focus = Color.accentColor
}

// MARK: - Type

/// Geist for the canvas, registered from the bundle at first use so the app and the
/// widget share one code path. Falls back to SF Pro at the same weights.
enum Typeface {
    enum Weight: String {
        case light = "Geist-Light"
        case regular = "Geist-Regular"
        case medium = "Geist-Medium"
        case semibold = "Geist-SemiBold"

        var system: Font.Weight {
            switch self {
            case .light: .light
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            }
        }
    }

    struct Style {
        let font: Font
        let tracking: CGFloat
    }

    private static let registered: Bool = {
        let urls = (Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: "Fonts") ?? [])
        for url in urls where url.lastPathComponent.hasPrefix("Geist-") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: Weight.regular.rawValue, size: 12) != nil
    }()

    static func font(_ weight: Weight, _ size: CGFloat) -> Font {
        let base: Font = registered ? .custom(weight.rawValue, fixedSize: size) : .system(size: size, weight: weight.system)
        return base.monospacedDigit()
    }

    /// Plate numerals: Medium, −2%. Row 17, compact 12, small widget 17.
    static func score(_ size: CGFloat) -> Style { Style(font: font(.medium, size), tracking: -0.02 * size) }
    /// Spotlight numerals: Light, −2%. Plate 40, kickoff time 26.
    static func scoreLarge(_ size: CGFloat) -> Style { Style(font: font(.light, size), tracking: -0.02 * size) }
    /// "Matchweek 13" 26, popover 15, widget 13, sheet 20, empty state 17.
    static func title(_ size: CGFloat) -> Style { Style(font: font(.semibold, size), tracking: -0.03 * size) }
    /// Club names: Medium −1%, or Regular when the club lost (colour handled by caller).
    static func team(_ size: CGFloat, lost: Bool = false) -> Style {
        Style(font: font(lost ? .regular : .medium, size), tracking: lost ? 0 : -0.01 * size)
    }
    /// Status line 11, day header date 13, scorers 11.5, captions 11–12.5.
    static func meta(_ size: CGFloat, weight: Weight = .regular) -> Style { Style(font: font(weight, size), tracking: 0) }
}

extension View {
    func typeface(_ style: Typeface.Style) -> some View {
        font(style.font).tracking(style.tracking)
    }
}

// MARK: - Kits

struct Kit {
    enum Pattern { case solid, stripes }

    let primary: Color
    /// The second stripe colour on striped kits.
    let secondary: Color
    var pattern: Pattern = .solid
    /// White kits get a faint inset so they don't vanish on a white surface.
    var isWhite = false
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

    /// Home kits at their real colours, never tinted for dark mode.
    private static let identities: [String: ClubIdentity] = [
        "1": .init(code: "MUN", kit: Kit(primary: Color(hex: 0xDA291C), secondary: .white)),
        "2": .init(code: "LEE", kit: Kit(primary: .white, secondary: Color(hex: 0x1D428A), isWhite: true)),
        "3": .init(code: "ARS", kit: Kit(primary: Color(hex: 0xEF0107), secondary: .white)),
        "4": .init(code: "NEW", kit: Kit(primary: Color(hex: 0x241F20), secondary: .white, pattern: .stripes)),
        "6": .init(code: "TOT", kit: Kit(primary: .white, secondary: Color(hex: 0x132257), isWhite: true)),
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
        "54": .init(code: "FUL", kit: Kit(primary: .white, secondary: Color(hex: 0x111111), isWhite: true)),
        "56": .init(code: "SUN", kit: Kit(primary: Color(hex: 0xEB172B), secondary: .white, pattern: .stripes)),
        "88": .init(code: "HUL", kit: Kit(primary: Color(hex: 0xF5A12D), secondary: Color(hex: 0x111111), pattern: .stripes)),
        "91": .init(code: "BOU", kit: Kit(primary: Color(hex: 0xDA291C), secondary: Color(hex: 0x111111), pattern: .stripes)),
        "94": .init(code: "BRE", kit: Kit(primary: Color(hex: 0xE30613), secondary: .white, pattern: .stripes)),
    ]
}

/// A thin, flat piece of kit: vertical stripes, or the solid body colour.
struct KitFill: View {
    let kit: Kit
    var stripeWidth: CGFloat = 2

    var body: some View {
        switch kit.pattern {
        case .stripes:
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(kit.primary))
                var x = stripeWidth
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: 0, width: stripeWidth, height: size.height)),
                                 with: .color(kit.secondary))
                    x += stripeWidth * 2
                }
            }
        case .solid:
            kit.primary
                .overlay {
                    if kit.isWhite { Rectangle().strokeBorder(Color.black.opacity(0.14), lineWidth: 1) }
                }
        }
    }
}

/// Kit edges at a container's outer sides. `homeOnly` for compact rows.
struct KitEdges: View {
    let home: Kit
    let away: Kit
    var width: CGFloat = 4
    var stripeWidth: CGFloat = 2
    var homeOnly = false

    var body: some View {
        HStack(spacing: 0) {
            KitFill(kit: home, stripeWidth: stripeWidth).frame(width: width)
            Spacer(minLength: 0)
            if !homeOnly {
                KitFill(kit: away, stripeWidth: stripeWidth).frame(width: width)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Crest stand-in while loading: a disc in the club's kit.
struct KitDisc: View {
    let kit: Kit
    let size: CGFloat

    var body: some View {
        KitFill(kit: kit, stripeWidth: max(1.5, size / 8))
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.black.opacity(0.16), lineWidth: 0.5))
    }
}

// MARK: - Surfaces

extension View {
    /// A grouped list: `surface`, continuous radius, a 0.5pt edge and (light only) a 1pt lift.
    func groupSurface(radius: CGFloat = 12) -> some View {
        modifier(GroupSurface(radius: radius, raised: false))
    }

    /// The spotlight: the only element in the canvas that casts a real shadow.
    func spotlightSurface() -> some View {
        modifier(GroupSurface(radius: 14, raised: true))
    }
}

private struct GroupSurface: ViewModifier {
    let radius: CGFloat
    let raised: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(Palette.surface, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(scheme == .dark ? Color.white.opacity(0.06) : Color(hex: 0x111113).opacity(0.06), lineWidth: 0.5))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.04), radius: 1, y: 1)
            .shadow(color: .black.opacity(raised ? 0.05 : 0), radius: 15, y: 10)
    }
}

/// 1pt separator inset 20pt each side, for rows inside a group.
struct GroupSeparator: View {
    var leading: CGFloat = 20
    var trailing: CGFloat = 20

    var body: some View {
        Palette.hairline
            .frame(height: 1)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .accessibilityHidden(true)
    }
}

// MARK: - Live dot

/// 5pt dot. Pulses during live play; holds still at half-time; goes grey when stale.
struct LiveDot: View {
    enum Mode { case pulsing, still, stale }

    var mode: Mode = .pulsing
    var size: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let colour = mode == .stale ? Palette.inkTertiary : Palette.live
        Circle()
            .fill(colour)
            .frame(width: size, height: size)
            .background {
                if mode == .pulsing && !reduceMotion {
                    Circle()
                        .fill(colour.opacity(0.3))
                        .scaleEffect(pulse ? 2.6 : 1)
                        .opacity(pulse ? 0 : 1)
                }
            }
            .onAppear {
                guard mode == .pulsing, !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
            }
            .accessibilityHidden(true)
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
        self = .dynamic(light: NSColor(hex: light), dark: NSColor(hex: dark))
    }

    /// Resolves per appearance, including the Increase Contrast variants.
    static func dynamic(light: NSColor, dark: NSColor,
                        contrastLight: NSColor? = nil, contrastDark: NSColor? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua,
                                               .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua?: dark
            case .accessibilityHighContrastDarkAqua?: contrastDark ?? dark
            case .accessibilityHighContrastAqua?: contrastLight ?? light
            default: light
            }
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}
