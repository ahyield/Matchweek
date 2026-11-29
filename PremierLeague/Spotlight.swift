import SwiftUI

/// The match that matters right now: the live game (switchable when several are on),
/// or the next kickoff with a running countdown.
struct Spotlight: View {
    let model: MatchweekModel
    let matches: [Match]

    @State private var selection = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var match: Match { matches[min(selection, matches.count - 1)] }

    var body: some View {
        VStack(spacing: 0) {
            card
                .id(match.id)
                .transition(.opacity)
            if matches.count > 1 { pager.padding(.top, 8) }
        }
        .animation(.easeOut(duration: 0.2), value: match.id)
        .onChange(of: matches.count) { _, count in selection = min(selection, max(count - 1, 0)) }
    }

    private var card: some View {
        let goal = model.goal(for: match)
        return VStack(spacing: 16) {
            header
            HStack(alignment: .top, spacing: 8) {
                club(match.homeTeam, scorers: model.scorers(for: match)?.home ?? [])
                VStack(spacing: 8) {
                    Scorebug(match: match, size: .spotlight, punch: reduceMotion ? nil : goal?.id)
                    if match.status == .upcoming {
                        CountdownText(kickoff: match.kickoff, style: .clock)
                            .font(Typeface.score(20))
                            .foregroundStyle(Palette.ink)
                    }
                }
                club(match.awayTeam, scorers: model.scorers(for: match)?.away ?? [])
            }
            if let minute = match.minute, match.status.isLive {
                MatchProgress(minute: minute, clock: model.clock(for: match), period: match.period)
            }
        }
        .padding(.horizontal, 44)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background {
            KitField(home: match.homeTeam.kit, away: match.awayTeam.kit,
                     tabWidth: 28, stripeWidth: 6, trimWidth: 3)
        }
        .overlay {
            if let goal {
                GoalBanner(team: goal.side == .home ? match.homeTeam : match.awayTeam,
                           scorer: goal.scorer, large: true)
                    .id(goal.id)
                    .transition(reduceMotion ? .opacity : .goalSweep(from: goal.side))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(match.accessibilityDescription)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if match.status.isLive {
                HStack(spacing: 5) {
                    LiveDot(size: 6)
                    Group {
                        if case .live = match.status, let clock = model.clock(for: match) {
                            LiveMinuteText(clock: clock)
                        } else {
                            Text(match.statusText ?? "Live")
                        }
                    }
                }
                .font(Typeface.label(12))
                .foregroundStyle(Palette.live)
            } else {
                Text("Next up")
                    .font(Typeface.label(12))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 8)
            if let stadium = match.stadium {
                Text(stadium)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
        }
    }

    private func club(_ team: Team, scorers: [ScorerLine]) -> some View {
        VStack(spacing: 8) {
            RemoteCrest(team: team, size: 54)
            HStack(spacing: 5) {
                Text(team.shortName)
                    .font(Typeface.team(14))
                    .foregroundStyle(match.loser?.id == team.id ? Palette.inkSecondary : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let red = team.redCards, red > 0 { RedCards(count: red) }
            }
            if !scorers.isEmpty {
                VStack(spacing: 2) {
                    ForEach(scorers, id: \.self) { line in
                        Text(line.text)
                            .transition(.opacity.combined(with: .offset(y: -4)))
                    }
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .animation(.spring(duration: 0.35, bounce: 0), value: scorers)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    /// Clickable dots, one per live game. No auto-rotation: the menu bar already cycles.
    private var pager: some View {
        HStack(spacing: 6) {
            ForEach(matches.indices, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    Capsule()
                        .fill(index == selection ? Palette.ink : Palette.ink.opacity(0.2))
                        .frame(width: index == selection ? 16 : 6, height: 6)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(matches[index].accessibilityDescription)
                .accessibilityAddTraits(index == selection ? .isSelected : [])
            }
        }
        .animation(.spring(duration: 0.25, bounce: 0), value: selection)
    }
}

/// 90 minutes as a rail: played time fills in, half-time is notched, and the head
/// carries the live dot. Runs on the locally ticking clock between polls.
private struct MatchProgress: View {
    let minute: Int
    let clock: LiveClock?
    let period: String

    var body: some View {
        TimelineView(.periodic(from: clock?.since ?? .now, by: 60)) { context in
            let played = clock?.minute(at: context.date) ?? minute
            let progress = min(Double(played) / 90, 1)
            VStack(spacing: 5) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.ink.opacity(0.1))
                        Capsule().fill(Palette.ink)
                            .frame(width: max(geo.size.width * progress, 4))
                        Rectangle()
                            .fill(Palette.surface)
                            .frame(width: 2)
                            .offset(x: geo.size.width * 0.5 - 1)
                        LiveDot(size: 7)
                            .offset(x: max(geo.size.width * progress - 3.5, 0))
                    }
                    .animation(.spring(duration: 0.6, bounce: 0), value: progress)
                }
                .frame(height: 4)
                HStack {
                    Text("KO")
                    Spacer()
                    Text("HT")
                    Spacer()
                    Text("FT")
                }
                .font(Typeface.label(9))
                .foregroundStyle(Palette.inkTertiary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(minute) of 90 minutes played")
    }
}
