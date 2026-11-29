import SwiftUI

enum FixtureStyle { case regular, compact }

/// One fixture inside a day group. `regular` is the app row; `compact` is the collapsed
/// day, menu bar popover and widget row. Interaction state is owned by the caller.
struct FixtureRow<Crest: View>: View {
    let match: Match
    var style: FixtureStyle = .regular
    var clock: LiveClock? = nil
    var goal: GoalEvent? = nil
    /// Live games show these under the names; finished games list them in the details.
    var scorers: MatchScorers? = nil
    var scorersUnavailable = false
    var favouriteID: String? = nil
    var isHovered = false
    var isExpanded = false
    var isFocused = false
    var isStale = false
    /// Changing this plays the plate's score punch (fired as a goal banner clears).
    var punch: UUID? = nil
    /// Compact sizing: the popover and widgets run smaller.
    var compactNameSize: CGFloat = 12
    var compactStatusWidth: CGFloat = 34
    @ViewBuilder var crest: (Team, CGFloat) -> Crest

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch style {
        case .regular: regular
        case .compact: compact
        }
    }

    // MARK: Regular

    private var regular: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                side(match.homeTeam, leading: true)
                VStack(spacing: 4) {
                    ScorePlate(match: match, size: .regular, punch: punch, isStale: isStale,
                             heldScore: goal.flatMap(Self.held))
                    statusLine
                }
                side(match.awayTeam, leading: false)
            }

            if match.status.isLive, let scorers, !scorers.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    scorerText(scorers.home, alignment: .leading)
                    Color.clear.frame(width: ScorePlateSize.regular.width, height: 1)
                    scorerText(scorers.away, alignment: .trailing)
                }
                .padding(.horizontal, 4)
                .padding(.top, 6)
                .transition(.opacity)
            }

            if isExpanded {
                details
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 11)
        .background(Palette.ink.opacity(isHovered ? 0.025 : 0))
        .background {
            KitEdges(home: match.homeTeam.kit, away: match.awayTeam.kit, width: isHovered ? 8 : 4)
        }
        .overlay {
            if let goal {
                GoalBanner(team: goal.side == .home ? match.homeTeam : match.awayTeam, scorer: goal.scorer)
                    .id(goal.id)
                    .transition(reduceMotion ? .opacity : .goalSweep(from: goal.side))
            }
        }
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Palette.focus.opacity(0.55), lineWidth: 3)
                    .padding(-1)
            }
        }
        .contentShape(Rectangle())
        .animation(.spring(duration: 0.22, bounce: 0), value: isHovered)
        .animation(.spring(duration: 0.35, bounce: 0), value: isExpanded)
        .animation(.spring(duration: 0.35, bounce: 0), value: scorers)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription(favouriteID: favouriteID, stale: isStale))
        .accessibilityValue([scorersDescription, isExpanded ? detailsDescription : ""]
            .filter { !$0.isEmpty }.joined(separator: ". "))
    }

    private static func held(_ goal: GoalEvent) -> (home: Int, away: Int)? {
        guard let home = goal.homeBefore, let away = goal.awayBefore else { return nil }
        return (home, away)
    }

    private func side(_ team: Team, leading: Bool) -> some View {
        let lost = match.loser?.id == team.id
        let name = Text(team.shortName)
            .typeface(Typeface.team(13.5, lost: lost))
            .foregroundStyle(lost ? Palette.inkTertiary : Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
        let extras = HStack(spacing: 4) {
            if favouriteID == team.id { FavouriteStar() }
            if let red = team.redCards, red > 0 { RedCards(count: red) }
        }
        return HStack(spacing: 10) {
            if leading {
                crest(team, 18)
                name
                extras
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                extras
                name
                crest(team, 18)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 5) {
            switch match.status {
            case .live:
                LiveDot(mode: isStale ? .stale : .pulsing)
                Group {
                    if let clock {
                        LiveMinuteText(clock: clock, frozen: isStale)
                    } else {
                        Text(match.statusText ?? "Live")
                    }
                }
                .typeface(Typeface.meta(11, weight: .medium))
                .foregroundStyle(isStale ? Palette.inkTertiary : Palette.live)
            case .halfTime:
                LiveDot(mode: isStale ? .stale : .still)
                Text("Half-time")
                    .typeface(Typeface.meta(11, weight: .medium))
                    .foregroundStyle(isStale ? Palette.inkTertiary : Palette.live)
            case .finished:
                Text("Full time").typeface(Typeface.meta(11)).foregroundStyle(Palette.inkTertiary)
            case .other(let text):
                Text(text).typeface(Typeface.meta(11)).foregroundStyle(Palette.warning)
            case .upcoming:
                if match.isKickoffDue() {
                    Text("Kick-off").typeface(Typeface.meta(11)).foregroundStyle(Palette.inkSecondary)
                } else {
                    CountdownText(kickoff: match.kickoff)
                        .typeface(Typeface.meta(11))
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
        .lineLimit(1)
        .frame(height: 12)
    }

    private func scorerText(_ lines: [ScorerLine], alignment: TextAlignment) -> some View {
        Text(lines.map(\.text).joined(separator: ", "))
            .typeface(Typeface.meta(11.5))
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(alignment)
            .lineSpacing(2)
            .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            Palette.hairline.frame(height: 1)
            if showsRail {
                if let scorers, !scorers.isEmpty {
                    GoalRail(match: match, scorers: scorers, playedFraction: playedFraction)
                        .transition(.opacity)
                } else {
                    Text(scorersUnavailable ? "Scorers unavailable. Open the match again to retry." : "Loading scorers")
                        .typeface(Typeface.meta(11))
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(height: 50)
                        .transition(.opacity)
                }
            }
            HStack(alignment: .top, spacing: 28) {
                detail("Half-time", match.halfTimeText ?? "—")
                detail("Kick-off", match.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                detail("Attendance", match.attendance?.formatted() ?? "—")
                Spacer(minLength: 0)
            }
            if let ground = match.ground {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse").font(.system(size: 11))
                    Text(ground).typeface(Typeface.meta(12))
                }
                .foregroundStyle(Palette.inkSecondary)
            }
        }
        .padding(.top, 14)
    }

    /// The rail shows once a game has goals; live games carry their scorers already,
    /// finished ones load them on first expand.
    private var showsRail: Bool {
        match.status != .upcoming && match.totalGoals > 0
    }

    private var playedFraction: Double {
        switch match.status {
        case .finished: return 1
        case .halfTime: return 0.5
        case .live:
            let minute = clock?.minute(at: .now) ?? match.minute ?? 0
            return min(Double(minute) / 90, 1)
        default: return 0
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).typeface(Typeface.meta(11)).foregroundStyle(Palette.inkTertiary)
            Text(value).typeface(Typeface.meta(12.5, weight: .medium)).foregroundStyle(Palette.ink)
        }
    }

    private var scorersDescription: String {
        guard let scorers, !scorers.isEmpty, match.status.isLive || isExpanded else { return "" }
        let goals = scorers.home.map { "\(match.homeTeam.shortName) \($0.text)" }
            + scorers.away.map { "\(match.awayTeam.shortName) \($0.text)" }
        return "Goals: " + goals.joined(separator: ", ")
    }

    private var detailsDescription: String {
        var parts: [String] = []
        if let halfTime = match.halfTimeText { parts.append("Half-time \(halfTime)") }
        if let attendance = match.attendance { parts.append("Attendance \(attendance.formatted())") }
        if let ground = match.ground { parts.append(ground) }
        return parts.joined(separator: ", ")
    }

    // MARK: Compact

    private var compact: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                crest(match.homeTeam, 12)
                compactName(match.homeTeam)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            ScorePlate(match: match, size: .compact, isStale: isStale)

            HStack(spacing: 7) {
                Spacer(minLength: 0)
                compactName(match.awayTeam)
                crest(match.awayTeam, 12)
            }
            .frame(maxWidth: .infinity)

            Group {
                if case .live = match.status, let clock {
                    LiveMinuteText(clock: clock, frozen: isStale)
                } else {
                    Text(match.compactStatusText)
                }
            }
            .typeface(Typeface.meta(11, weight: match.status.isLive ? .medium : .regular))
            .foregroundStyle(compactStatusColour)
            .lineLimit(1)
            .frame(width: compactStatusWidth, alignment: .trailing)
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .frame(maxHeight: .infinity)
        .background {
            KitEdges(home: match.homeTeam.kit, away: match.awayTeam.kit, width: 3, stripeWidth: 1.5, homeOnly: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription(favouriteID: favouriteID, stale: isStale))
    }

    private var compactStatusColour: Color {
        switch match.status {
        case .live, .halfTime: isStale ? Palette.inkTertiary : Palette.live
        case .other: Palette.warning
        default: Palette.inkTertiary
        }
    }

    private func compactName(_ team: Team) -> some View {
        let lost = match.loser?.id == team.id
        // Compact rows are tight in the popover and widgets: long names ("Nott'm Forest")
        // shrink a little before they truncate.
        return Text(team.shortName)
            .typeface(Typeface.team(compactNameSize, lost: lost))
            .foregroundStyle(lost ? Palette.inkTertiary : Palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.78)
    }
}

// MARK: - Goal rail

/// A 90-minute timeline: home goals above the line, away goals on it with the label
/// underneath, each dot in the scoring club's kit colour.
struct GoalRail: View {
    let match: Match
    let scorers: MatchScorers
    let playedFraction: Double

    private static let trackY: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                Palette.hairlineStrong
                    .frame(width: width, height: 2)
                    .offset(y: Self.trackY - 1)
                Palette.inkTertiary
                    .frame(width: width * playedFraction, height: 2)
                    .offset(y: Self.trackY - 1)
                Palette.inkTertiary
                    .frame(width: 1, height: 10)
                    .offset(x: width / 2, y: Self.trackY - 5)
                ForEach(Array(scorers.home.enumerated()), id: \.offset) { _, line in
                    marker(line, team: match.homeTeam, home: true, width: width)
                }
                ForEach(Array(scorers.away.enumerated()), id: \.offset) { _, line in
                    marker(line, team: match.awayTeam, home: false, width: width)
                }
            }
        }
        .frame(height: 50)
        .padding(.horizontal, 6)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func marker(_ line: ScorerLine, team: Team, home: Bool, width: CGFloat) -> some View {
        let x = width * CGFloat(line.minuteValue) / 90
        let dotY: CGFloat = home ? Self.trackY - 4 : Self.trackY
        let labelY: CGFloat = home ? 7 : 39
        // Near either end the label hugs that edge instead of centring on the dot.
        let edge: HorizontalAlignment = line.minuteValue < 14 ? .leading : line.minuteValue > 76 ? .trailing : .center
        let labelX: CGFloat = edge == .leading ? x - 3 : edge == .trailing ? x + 3 : x

        Circle()
            .fill(team.kit.primary)
            .frame(width: 8, height: 8)
            .padding(1.5)
            .background(Circle().fill(Palette.surface))
            .overlay(Circle().strokeBorder(Palette.hairlineStrong, lineWidth: 1))
            .position(x: x, y: dotY)

        Color.clear
            .frame(width: 0, height: 12)
            .overlay(alignment: Alignment(horizontal: edge, vertical: .center)) {
                Text("\(line.minute) \(line.name ?? "")")
                    .font(Typeface.font(.semibold, 9.5))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize()
            }
            .position(x: labelX, y: labelY)
    }
}
