import SwiftUI

// MARK: - Live clock

/// The feed's clock only moves when a fresh (30s-cached) response lands, and often lags.
/// Like a broadcast clock, we anchor the last minute the feed reported and run it
/// forward locally, capped so a stalled feed can't drift more than a few minutes.
struct LiveClock: Hashable {
    let minute: Int
    let since: Date
    let period: String

    private static let maxDrift = 3

    func minute(at now: Date) -> Int {
        let elapsed = Int(now.timeIntervalSince(since) / 60)
        return minute + min(max(elapsed, 0), Self.maxDrift)
    }

    func label(at now: Date) -> String {
        Self.format(minute: minute(at: now), period: period)
    }

    /// Stoppage time reads as broadcasters show it: 45+2′, 90+4′.
    static func format(minute: Int, period: String) -> String {
        if period == "FirstHalf", minute > 45 { return "45+\(minute - 45)′" }
        if minute > 90 { return "90+\(minute - 90)′" }
        return "\(minute)′"
    }
}

/// A live minute that ticks on its own between polls, and freezes when data is stale.
struct LiveMinuteText: View {
    let clock: LiveClock
    var frozen = false

    var body: some View {
        if frozen {
            Text(clock.label(at: clock.since))
        } else {
            TimelineView(.periodic(from: clock.since, by: 60)) { context in
                let label = clock.label(at: context.date)
                Text(label)
                    .contentTransition(.numericText())
                    .animation(.spring(duration: 0.4, bounce: 0), value: label)
            }
        }
    }
}

// MARK: - Countdown

struct CountdownText: View {
    enum Style {
        /// Rows: "in 2h 14m", "in 12m 41s"
        case inline
        /// Spotlight and widget: "Kick-off in 2h 14m"
        case kickoff
    }

    let kickoff: Date
    var style: Style = .inline

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let text = Self.text(until: kickoff, now: context.date, style: style) ?? " "
            Text(text)
                .contentTransition(.numericText(countsDown: true))
                .animation(.spring(duration: 0.3, bounce: 0), value: text)
        }
    }

    /// Nil when kickoff is more than a day away; a countdown that far out is noise.
    /// Always with units, so it never reads as a time of day.
    static func text(until kickoff: Date, now: Date, style: Style) -> String? {
        let seconds = Int(kickoff.timeIntervalSince(now).rounded(.up))
        if seconds <= 0 { return "Kick-off" }
        if seconds >= 24 * 3600 { return nil }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        let span = h > 0 ? "\(h)h \(m)m" : String(format: "%dm %02ds", m, s)
        return style == .inline ? "in \(span)" : "Kick-off in \(span)"
    }
}

// MARK: - Goal

/// The scoring club's kit fills the fixture; a black capsule carries "Goal" and the scorer.
struct GoalBanner: View {
    let team: Team
    var scorer: ScorerLine? = nil

    var body: some View {
        ZStack {
            KitFill(kit: team.kit, stripeWidth: 8)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(scorer?.isOwnGoal == true ? "Own goal" : "Goal")
                    .typeface(Typeface.meta(15, weight: .semibold))
                Text(scorer?.name ?? team.shortName)
                    .typeface(Typeface.meta(13))
                    .opacity(0.7)
            }
            .foregroundStyle(Palette.scorebugInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Palette.scorebug, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 9, y: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal, \(scorer?.fullName.map { "\($0), " } ?? "")\(team.name)")
    }
}

/// Reveals or hides content with a hard-edged wipe from one side.
private struct SweepMask: ViewModifier {
    let progress: CGFloat
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content.mask {
            Rectangle().scaleEffect(x: progress, y: 1, anchor: anchor)
        }
    }
}

extension AnyTransition {
    /// Wipes in from the scoring side, wipes out across the pitch.
    static func goalSweep(from side: GoalSide) -> AnyTransition {
        let start: UnitPoint = side == .home ? .leading : .trailing
        let end: UnitPoint = side == .home ? .trailing : .leading
        return .asymmetric(
            insertion: .modifier(active: SweepMask(progress: 0, anchor: start),
                                 identity: SweepMask(progress: 1, anchor: start)),
            removal: .modifier(active: SweepMask(progress: 0, anchor: end),
                               identity: SweepMask(progress: 1, anchor: end))
        )
    }
}

// MARK: - Red cards

/// Small inline cards beside the club name, one per sending-off.
struct RedCards: View {
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<min(count, 3), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Palette.live)
                    .frame(width: 6, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count == 1 ? "1 red card" : "\(count) red cards")
    }
}

/// The favourite club's star: small, tertiary ink, nothing louder.
struct FavouriteStar: View {
    var size: CGFloat = 9

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: size))
            .foregroundStyle(Palette.inkTertiary)
            .accessibilityLabel("Your club")
    }
}
