import SwiftUI

/// The match that matters right now, promoted out of its day group into the one raised
/// card in the window. It replaces that match's row, so nothing appears twice.
struct SpotlightCard: View {
    let model: MatchweekModel
    let match: Match

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stale: Bool { model.isStale(match) }

    var body: some View {
        let goal = model.goal(for: match)
        let scorers = model.scorers(for: match)
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 12) {
                club(match.homeTeam, lines: scorers?.home ?? [])
                VStack(spacing: 10) {
                    ScorePlate(match: match, size: .spotlight, punch: model.punch(for: match), isStale: stale,
                             heldScore: goal.flatMap { g in g.homeBefore.flatMap { h in g.awayBefore.map { (h, $0) } } })
                    if match.status == .upcoming {
                        Group {
                            if match.isKickoffDue() {
                                Text("Kick-off")
                            } else {
                                CountdownText(kickoff: match.kickoff, style: .kickoff)
                            }
                        }
                        .typeface(Typeface.meta(13))
                        .foregroundStyle(Palette.inkSecondary)
                    }
                }
                club(match.awayTeam, lines: scorers?.away ?? [])
            }
            .padding(.top, 18)
            if match.status.isLive {
                MatchProgress(match: match, clock: model.clock(for: match), scorers: scorers, stale: stale)
                    .padding(.top, 20)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .background {
            KitEdges(home: match.homeTeam.kit, away: match.awayTeam.kit, width: 5, stripeWidth: 3)
        }
        .overlay {
            if let goal {
                GoalBanner(team: goal.side == .home ? match.homeTeam : match.awayTeam, scorer: goal.scorer)
                    .id(goal.id)
                    .transition(reduceMotion ? .opacity : .goalSweep(from: goal.side))
            }
        }
        .spotlightSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Featured, " + match.accessibilityDescription(favouriteID: model.favouriteID, stale: stale))
    }

    private var header: some View {
        HStack(spacing: 8) {
            switch match.status {
            case .live:
                HStack(spacing: 6) {
                    LiveDot(mode: stale ? .stale : .pulsing)
                    if let clock = model.clock(for: match) {
                        LiveMinuteText(clock: clock, frozen: stale)
                    } else {
                        Text(match.statusText ?? "Live")
                    }
                }
                .foregroundStyle(stale ? Palette.inkTertiary : Palette.live)
            case .halfTime:
                HStack(spacing: 6) {
                    LiveDot(mode: stale ? .stale : .still)
                    Text("Half-time")
                }
                .foregroundStyle(stale ? Palette.inkTertiary : Palette.live)
            default:
                Text("Next up").foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 8)
            if let stadium = match.stadium {
                Text(stadium).foregroundStyle(Palette.inkTertiary).lineLimit(1)
            }
        }
        .typeface(Typeface.meta(12))
    }

    private func club(_ team: Team, lines: [ScorerLine]) -> some View {
        let lost = match.loser?.id == team.id
        return VStack(spacing: 10) {
            RemoteCrest(team: team, size: 34)
            HStack(spacing: 6) {
                Text(team.shortName)
                    .typeface(Typeface.team(14, lost: lost))
                    .foregroundStyle(lost ? Palette.inkTertiary : Palette.ink)
                    .lineLimit(1)
                if model.favouriteID == team.id { FavouriteStar() }
                if let red = team.redCards, red > 0 { RedCards(count: red) }
            }
            if !lines.isEmpty {
                VStack(spacing: 2) {
                    ForEach(lines, id: \.self) { line in
                        Text(line.text).transition(.opacity)
                    }
                }
                .typeface(Typeface.meta(11.5))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .padding(.top, -2)
                .animation(.spring(duration: 0.35, bounce: 0), value: lines)
            }
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
    }
}

/// 90 minutes as a rail: played time fills in, half-time is notched, and each goal is a
/// tick in the scoring club's colour. Runs on the locally ticking clock between polls.
private struct MatchProgress: View {
    let match: Match
    let clock: LiveClock?
    let scorers: MatchScorers?
    let stale: Bool

    var body: some View {
        TimelineView(.periodic(from: clock?.since ?? .now, by: 60)) { context in
            let played: Double = {
                if match.status == .halfTime { return 0.5 }
                // A stale clock arrives already frozen at the last good update.
                let minute = clock?.minute(at: context.date)
                return min(Double(minute ?? match.minute ?? 0) / 90, 1)
            }()
            VStack(spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.hairlineStrong).frame(height: 2)
                        Capsule().fill(stale ? Palette.inkTertiary : Palette.ink)
                            .frame(width: geo.size.width * played, height: 2)
                        Palette.inkTertiary
                            .frame(width: 1, height: 8)
                            .offset(x: geo.size.width / 2)
                        ForEach(ticks, id: \.offset) { tick in
                            Circle()
                                .fill(tick.colour)
                                .overlay(Circle().strokeBorder(Palette.hairlineStrong, lineWidth: 0.5))
                                .frame(width: 5, height: 5)
                                .offset(x: geo.size.width * tick.position - 2.5, y: -6.5)
                        }
                    }
                    .frame(height: 8)
                    .animation(.spring(duration: 0.6, bounce: 0), value: played)
                }
                .frame(height: 8)
                HStack {
                    Text("0′")
                    Spacer()
                    Text("45′")
                    Spacer()
                    Text("90′")
                }
                .typeface(Typeface.meta(10.5))
                .foregroundStyle(Palette.inkTertiary)
            }
        }
        .accessibilityHidden(true)
    }

    private var ticks: [(offset: Int, position: CGFloat, colour: Color)] {
        guard let scorers else { return [] }
        let home = scorers.home.map { (CGFloat($0.minuteValue) / 90, match.homeTeam.kit.primary) }
        let away = scorers.away.map { (CGFloat($0.minuteValue) / 90, match.awayTeam.kit.primary) }
        return (home + away).enumerated().map { ($0.offset, $0.element.0, $0.element.1) }
    }
}
