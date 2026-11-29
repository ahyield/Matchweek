import SwiftUI

enum ScorebugSize {
    case regular, compact, featured, spotlight, notification

    var width: CGFloat {
        switch self { case .regular: 64; case .compact: 44; case .featured: 60; case .spotlight: 132; case .notification: 56 }
    }
    var height: CGFloat {
        switch self { case .regular: 28; case .compact: 20; case .featured: 28; case .spotlight: 60; case .notification: 24 }
    }
    var radius: CGFloat {
        switch self { case .regular, .featured, .notification: 6; case .compact: 5; case .spotlight: 12 }
    }
    var liveStrip: CGFloat {
        switch self { case .compact: 1.5; case .spotlight: 2.5; default: 2 }
    }

    func scoreStyle() -> Typeface.Style {
        switch self {
        case .regular, .featured: Typeface.score(17)
        case .compact: Typeface.score(12)
        case .notification: Typeface.score(15)
        case .spotlight: Typeface.scoreLarge(40)
        }
    }

    func timeStyle() -> Typeface.Style {
        switch self {
        case .regular, .featured: Typeface.score(13)
        case .compact: Typeface.score(10.5)
        case .notification: Typeface.score(12)
        case .spotlight: Typeface.scoreLarge(26)
        }
    }
}

/// The black plate: the one solid shape in the window. State lives on the plate and the
/// line under it; everything around it stays put.
struct Scorebug: View {
    let match: Match
    var size: ScorebugSize = .regular
    /// Changing this plays the score punch.
    var punch: UUID? = nil
    var isStale = false
    /// Shown instead of the feed's score while a goal banner covers the row, so the new
    /// score lands as the banner clears.
    var heldScore: (home: Int, away: Int)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size.radius, style: .continuous) }

    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .background { if !match.isPostponed { shape.fill(Palette.scorebug) } }
            .overlay(alignment: .top) { liveStrip }
            .clipShape(shape)
            .overlay {
                if match.isPostponed {
                    shape.strokeBorder(Palette.hairlineStrong, lineWidth: 1)
                } else {
                    shape.strokeBorder(Palette.scorebugEdge, lineWidth: 1)
                }
            }
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? nil : punch) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                SpringKeyframe(1.12, duration: 0.14, spring: .snappy)
                SpringKeyframe(1.0, duration: 0.56, spring: Spring(duration: 0.5, bounce: 0.3))
            }
    }

    @ViewBuilder
    private var content: some View {
        if match.isPostponed {
            Text("P–P")
                .typeface(Typeface.meta(size == .spotlight ? 26 : size == .compact ? 10.5 : 13))
                .foregroundStyle(Palette.inkTertiary)
        } else if let score = displayedScore {
            HStack(spacing: 0) {
                digit(score.home)
                Rectangle()
                    .fill(Palette.scorebugInk.opacity(0.14))
                    .frame(width: 1, height: size.height * 0.46)
                digit(score.away)
            }
        } else if case .other = match.status {
            Text("–")
                .typeface(size.scoreStyle())
                .foregroundStyle(Palette.scorebugInk.opacity(0.88))
        } else {
            Text(match.kickoff.formatted(date: .omitted, time: .shortened))
                .typeface(size.timeStyle())
                .foregroundStyle(Palette.scorebugInk.opacity(0.88))
        }
    }

    private var displayedScore: (home: Int, away: Int)? {
        if let heldScore { return heldScore }
        guard match.hasScore, let home = match.homeTeam.score, let away = match.awayTeam.score else { return nil }
        return (home, away)
    }

    @ViewBuilder
    private var liveStrip: some View {
        if match.status.isLive {
            (isStale ? Palette.inkTertiary : Palette.live)
                .frame(height: size.liveStrip)
        }
    }

    private func digit(_ value: Int) -> some View {
        Text("\(value)")
            .typeface(size.scoreStyle())
            .foregroundStyle(Palette.scorebugInk)
            .contentTransition(.numericText(value: Double(value)))
            .animation(.spring(duration: 0.4, bounce: 0), value: value)
            .frame(maxWidth: .infinity)
    }
}
