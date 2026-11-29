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

    /// Stoppage time reads as broadcasters show it: 45+2', 90+4'.
    static func format(minute: Int, period: String) -> String {
        if period == "FirstHalf", minute > 45 { return "45+\(minute - 45)'" }
        if minute > 90 { return "90+\(minute - 90)'" }
        return "\(minute)'"
    }
}

/// A live minute that ticks on its own between polls.
struct LiveMinuteText: View {
    let clock: LiveClock

    var body: some View {
        TimelineView(.periodic(from: clock.since, by: 60)) { context in
            let label = clock.label(at: context.date)
            Text(label)
                .contentTransition(.numericText())
                .animation(.spring(duration: 0.4, bounce: 0), value: label)
        }
    }
}

// MARK: - Countdown

struct CountdownText: View {
    enum Style {
        /// "in 2h 14m", "in 12:41"
        case inline
        /// "2:14:09", "12:41"
        case clock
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
    static func text(until kickoff: Date, now: Date, style: Style) -> String? {
        let seconds = Int(kickoff.timeIntervalSince(now).rounded(.up))
        if seconds <= 0 { return "Kick-off" }
        if seconds >= 24 * 3600, style == .inline { return nil }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        switch style {
        case .inline:
            return h > 0 ? "in \(h)h \(m)m" : String(format: "in %d:%02d", m, s)
        case .clock:
            return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        }
    }
}

// MARK: - Goal

/// The scoring club's kit fills the fixture, with a scorebug-black plate for legibility.
struct GoalBanner: View {
    let team: Team
    /// Named once the events feed has the goal; the club name stands in until then.
    var scorer: ScorerLine? = nil
    var large = false

    var body: some View {
        ZStack {
            KitSwatch(kit: team.kit, stripeWidth: large ? 12 : 8)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(scorer?.isOwnGoal == true ? "Own goal" : "Goal")
                    .font(Typeface.display(large ? 34 : 22))
                    .tracking(0.5)
                Text(scorer?.name ?? team.shortName)
                    .font(Typeface.team(large ? 15 : 13))
                    .opacity(0.8)
            }
            .foregroundStyle(Palette.scorebugInk)
            .padding(.horizontal, large ? 20 : 14)
            .padding(.vertical, large ? 8 : 5)
            .background(Palette.scorebug, in: Capsule())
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
    /// Sweeps in from the scoring side, sweeps out across the pitch.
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

struct RedCards: View {
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Palette.live)
                    .frame(width: 7, height: 10)
            }
        }
        .accessibilityLabel(count == 1 ? "1 red card" : "\(count) red cards")
    }
}
