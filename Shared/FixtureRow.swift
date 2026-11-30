import SwiftUI

enum FixtureStyle { case regular, compact }

/// One fixture inside a day group. `regular` is the app row; `compact` is the collapsed
/// day, menu bar popover and widget row. Interaction state is owned by the caller.
struct FixtureRow: View {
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
    /// In the window, compact rows line up with regular ones: the plate centred and the
    /// dots at the same inset. The popover and widgets keep the tighter layout.
    var alignsWithRegular = false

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
        .animation(.easeOut(duration: 0.2), value: isHovered)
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
                ClubDot(team: team, size: 8)
                name
                extras
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                extras
                name
                ClubDot(team: team, size: 8)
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
        // Reserving the status column's width on the home side too keeps the plate centred.
        let reserve = alignsWithRegular ? compactStatusWidth + 10 : 0
        // Names start where the regular row's do (24pt inset + 8pt dot + 10pt gap).
        let nameGap: CGFloat = alignsWithRegular ? 11 : 7
        return HStack(spacing: 10) {
            HStack(spacing: nameGap) {
                ClubDot(team: match.homeTeam, size: 6)
                compactName(match.homeTeam)
                Spacer(minLength: 0)
            }
            .padding(.trailing, reserve)
            .frame(maxWidth: .infinity)

            ScorePlate(match: match, size: .compact, isStale: isStale)

            HStack(spacing: nameGap) {
                Spacer(minLength: 0)
                compactName(match.awayTeam)
                ClubDot(team: match.awayTeam, size: 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.trailing, reserve)
            .overlay(alignment: .trailing) { if alignsWithRegular { compactStatus } }

            if !alignsWithRegular { compactStatus }
        }
        // Dot centres at 28pt in the window, matching the regular row's 8pt dots.
        .padding(.leading, alignsWithRegular ? 25 : 18)
        .padding(.trailing, alignsWithRegular ? 24 : 16)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription(favouriteID: favouriteID, stale: isStale))
    }

    private var compactStatus: some View {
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

/// A 90-minute timeline: home goals above the line as filled dots, away goals below it as
/// open dots. Shape tells the sides apart, so the rail stays grey. Labels that would touch
/// step out to a second tier.
struct GoalRail: View {
    let match: Match
    let scorers: MatchScorers
    let playedFraction: Double

    @State private var width: CGFloat = 0

    private static let tier: CGFloat = 13
    private static let labelFont = NSFont(name: Typeface.Weight.regular.rawValue, size: 10.5)
        ?? .systemFont(ofSize: 10.5)

    private struct Marker {
        let line: ScorerLine
        let home: Bool
        let x: CGFloat
        let edge: HorizontalAlignment
        var tier = 0
    }

    var body: some View {
        let markers = layout()
        let homeTiers = (markers.filter(\.home).map(\.tier).max() ?? 0)
        let awayTiers = (markers.filter { !$0.home }.map(\.tier).max() ?? 0)
        let trackY = 24 + CGFloat(homeTiers) * Self.tier
        ZStack(alignment: .topLeading) {
            Palette.hairlineStrong
                .frame(width: width, height: 1)
                .offset(y: trackY - 0.5)
            Palette.inkTertiary
                .frame(width: width * playedFraction, height: 1)
                .offset(y: trackY - 0.5)
            Palette.inkTertiary
                .frame(width: 1, height: 10)
                .offset(x: width / 2, y: trackY - 5)
            ForEach(Array(markers.enumerated()), id: \.offset) { _, marker in
                view(for: marker, trackY: trackY)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 50 + CGFloat(homeTiers + awayTiers) * Self.tier, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.horizontal, 6)
        .accessibilityHidden(true)
    }

    private static func label(_ line: ScorerLine) -> String { "\(line.minute) \(line.name ?? "")" }

    /// Places each label, then pushes any that would overlap its neighbour out a tier.
    private func layout() -> [Marker] {
        guard width > 0 else { return [] }
        func side(_ lines: [ScorerLine], home: Bool) -> [Marker] {
            var ends: [CGFloat] = [-.infinity, -.infinity]
            return lines.sorted { $0.minuteValue < $1.minuteValue }.map { line in
                let x = width * CGFloat(min(line.minuteValue, 90)) / 90
                // Near either end the label hugs that edge instead of centring on the dot.
                let edge: HorizontalAlignment = line.minuteValue < 14 ? .leading : line.minuteValue > 76 ? .trailing : .center
                let w = (Self.label(line) as NSString).size(withAttributes: [.font: Self.labelFont]).width
                let start = edge == .leading ? x - 3 : edge == .trailing ? x + 3 - w : x - w / 2
                let tier = start > ends[0] + 6 ? 0 : 1
                ends[tier] = max(ends[tier], start + w)
                return Marker(line: line, home: home, x: x, edge: edge, tier: tier)
            }
        }
        return side(scorers.home, home: true) + side(scorers.away, home: false)
    }

    @ViewBuilder
    private func view(for marker: Marker, trackY: CGFloat) -> some View {
        let home = marker.home
        let dotY = home ? trackY - 6 : trackY + 6
        let step = CGFloat(marker.tier) * Self.tier
        let labelY = home ? trackY - 18 - step : trackY + 18 + step
        let labelX = marker.edge == .leading ? marker.x - 3 : marker.edge == .trailing ? marker.x + 3 : marker.x

        Circle()
            .fill(home ? Palette.ink : Palette.surface)
            .overlay { if !home { Circle().strokeBorder(Palette.ink, lineWidth: 1) } }
            .frame(width: 7, height: 7)
            .padding(2)
            .background(Circle().fill(Palette.surface))
            .position(x: marker.x, y: dotY)

        Color.clear
            .frame(width: 0, height: 12)
            .overlay(alignment: Alignment(horizontal: marker.edge, vertical: .center)) {
                Text(Self.label(marker.line))
                    .font(Typeface.font(.regular, 10.5))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize()
            }
            .position(x: labelX, y: labelY)
    }
}
