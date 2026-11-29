import SwiftUI

enum FixtureStyle { case regular, compact }

/// One fixture: each club's kit tab at its outer edge, a dark scorebug in the middle.
/// `regular` is the app row (hover, expand, goal celebration); `compact` is the
/// widget and menu bar table row. Interaction state is owned by the caller.
struct FixtureRow<Crest: View>: View {
    let match: Match
    var style: FixtureStyle = .regular
    var clock: LiveClock? = nil
    var goal: GoalEvent? = nil
    /// Live games show these under each team's name; finished games list them in
    /// the expanded details once fetched.
    var scorers: MatchScorers? = nil
    var scorersUnavailable = false
    var isHovered = false
    var isExpanded = false
    @ViewBuilder var crest: (Team, CGFloat) -> Crest

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch style {
        case .regular: regular
        case .compact: compact
        }
    }

    // MARK: Regular

    private static var restingTab: CGFloat { 16 }
    private static var hoveredTab: CGFloat { 26 }

    private var regular: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 9) {
                    crest(match.homeTeam, 30)
                    teamName(match.homeTeam, size: 14)
                    if let red = match.homeTeam.redCards, red > 0 { RedCards(count: red) }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 5) {
                    Scorebug(match: match, size: .regular, punch: reduceMotion ? nil : goal?.id)
                    statusLine
                }

                HStack(spacing: 9) {
                    Spacer(minLength: 0)
                    if let red = match.awayTeam.redCards, red > 0 { RedCards(count: red) }
                    teamName(match.awayTeam, size: 14)
                    crest(match.awayTeam, 30)
                }
                .frame(maxWidth: .infinity)
            }

            if match.status.isLive, let scorers, !scorers.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    scorerList(scorers.home, alignment: .leading)
                    Color.clear.frame(width: ScorebugSize.regular.width)
                    scorerList(scorers.away, alignment: .trailing)
                }
                .padding(.horizontal, 39) // aligns with the names, past the crests
                .padding(.top, 6)
                .transition(.opacity)
            }

            if isExpanded {
                details
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(.horizontal, 32) // clears the hovered kit tab
        .padding(.vertical, 10)
        .background {
            KitField(home: match.homeTeam.kit, away: match.awayTeam.kit,
                     tabWidth: isHovered ? Self.hoveredTab : Self.restingTab)
                .overlay { if isHovered { clubCodes.transition(.opacity) } }
        }
        .overlay {
            if let goal {
                GoalBanner(team: goal.side == .home ? match.homeTeam : match.awayTeam, scorer: goal.scorer)
                    .id(goal.id)
                    .transition(reduceMotion ? .opacity : .goalSweep(from: goal.side))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isHovered ? Palette.ink.opacity(0.16) : Palette.hairline)
        }
        .shadow(color: .black.opacity(isHovered ? 0.18 : 0), radius: 8, y: 3)
        .offset(y: isHovered && !reduceMotion ? -1 : 0)
        .animation(.spring(duration: 0.22, bounce: 0), value: isHovered)
        .animation(.spring(duration: 0.35, bounce: 0), value: isExpanded)
        .animation(.spring(duration: 0.35, bounce: 0), value: scorers)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription)
        .accessibilityValue([scorersDescription, isExpanded ? detailsDescription : ""]
            .filter { !$0.isEmpty }.joined(separator: ". "))
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 5) {
            if match.status.isLive { LiveDot(size: 5) }
            if case .live = match.status, let clock {
                LiveMinuteText(clock: clock)
            } else if match.status == .upcoming {
                CountdownText(kickoff: match.kickoff)
            } else {
                Text(match.statusText ?? " ")
            }
        }
        .font(Typeface.label(11))
        .foregroundStyle(match.status == .upcoming ? Palette.inkSecondary : match.statusColor)
        .frame(height: 12)
    }

    private func scorerList(_ lines: [ScorerLine], alignment: TextAlignment) -> some View {
        Text(lines.map(\.text).joined(separator: ", "))
            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(alignment)
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }

    /// Club codes printed on the widened kit tabs, read bottom-to-top like a shirt tag.
    private var clubCodes: some View {
        HStack(spacing: 0) {
            codeTag(match.homeTeam, angle: -90)
            Spacer(minLength: 0)
            codeTag(match.awayTeam, angle: 90)
        }
    }

    private func codeTag(_ team: Team, angle: Double) -> some View {
        Text(team.code)
            .font(Typeface.label(9))
            .tracking(0.6)
            .foregroundStyle(Palette.scorebugInk)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Palette.scorebug.opacity(0.85), in: Capsule())
            .fixedSize()
            .rotationEffect(.degrees(angle))
            .frame(width: Self.hoveredTab)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(Palette.hairline)
                .frame(height: 1)
            if showsResultGoals {
                resultGoals
            }
            HStack(alignment: .top, spacing: 16) {
                if let halfTime = match.halfTimeText {
                    detail("Half-time", halfTime)
                }
                detail("Kick-off", match.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                if let attendance = match.attendance {
                    detail("Attendance", attendance.formatted())
                }
                Spacer(minLength: 0)
            }
            if let ground = match.ground {
                Label(ground, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    /// Finished games with goals list their scorers in the details. Live games
    /// already show them under the teams, so they aren't repeated here.
    private var showsResultGoals: Bool {
        !match.status.isLive && match.status != .upcoming
            && (match.homeTeam.score ?? 0) + (match.awayTeam.score ?? 0) > 0
    }

    @ViewBuilder
    private var resultGoals: some View {
        if let scorers {
            HStack(alignment: .top, spacing: 12) {
                goalColumn(scorers.home, alignment: .leading)
                goalColumn(scorers.away, alignment: .trailing)
            }
            .transition(.opacity)
        } else {
            Text(scorersUnavailable ? "Scorers unavailable. Open the match again to retry." : "Loading scorers")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
        }
    }

    private func goalColumn(_ lines: [ScorerLine], alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            ForEach(lines, id: \.self) { line in
                HStack(spacing: 5) {
                    if alignment == .leading { ball }
                    Text(line.text)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if alignment == .trailing { ball }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }

    private var ball: some View {
        Image(systemName: "soccerball")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Palette.inkTertiary)
            .accessibilityHidden(true)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.inkTertiary)
            Text(value)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.ink)
        }
    }

    private var scorersDescription: String {
        guard let scorers, !scorers.isEmpty else { return "" }
        func side(_ team: Team, _ lines: [ScorerLine]) -> String? {
            lines.isEmpty ? nil : "\(team.shortName) scorers: " + lines.map(\.text).joined(separator: ", ")
        }
        return [side(match.homeTeam, scorers.home), side(match.awayTeam, scorers.away)]
            .compactMap { $0 }.joined(separator: ". ")
    }

    private var detailsDescription: String {
        var parts: [String] = []
        if showsResultGoals, let scorers {
            let goals = (scorers.home.map { "\(match.homeTeam.shortName) \($0.text)" }
                + scorers.away.map { "\(match.awayTeam.shortName) \($0.text)" })
            if !goals.isEmpty { parts.append("Goals: " + goals.joined(separator: ", ")) }
        }
        if let halfTime = match.halfTimeText { parts.append("Half-time \(halfTime)") }
        if let attendance = match.attendance { parts.append("Attendance \(attendance.formatted())") }
        if let ground = match.ground { parts.append(ground) }
        return parts.joined(separator: ", ")
    }

    // MARK: Compact

    private var compact: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    crest(match.homeTeam, 14)
                    teamName(match.homeTeam, size: 11)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)

                Scorebug(match: match, size: .compact)

                HStack(spacing: 5) {
                    Spacer(minLength: 0)
                    teamName(match.awayTeam, size: 11)
                    crest(match.awayTeam, 14)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 11) // 5pt kit tab + 6pt
            .frame(maxHeight: .infinity)
            .background {
                KitField(home: match.homeTeam.kit, away: match.awayTeam.kit,
                         tabWidth: 5, stripeWidth: 1.25, trimWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            Group {
                if case .live = match.status, let clock {
                    LiveMinuteText(clock: clock)
                } else {
                    Text(match.compactStatusText)
                }
            }
            .font(Typeface.label(10))
            .foregroundStyle(match.status.isLive ? Palette.live : Palette.inkTertiary)
            .frame(width: 30, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription)
    }

    // MARK: Shared

    private func teamName(_ team: Team, size: CGFloat) -> some View {
        let lost = match.loser?.id == team.id
        return Text(team.shortName)
            .font(Typeface.team(size, emphasised: !lost))
            .foregroundStyle(lost ? Palette.inkSecondary : Palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

enum ScorebugSize {
    case regular, compact, featured, spotlight

    var width: CGFloat { switch self { case .regular: 78; case .compact: 48; case .featured: 64; case .spotlight: 132 } }
    var height: CGFloat { switch self { case .regular: 34; case .compact: 17; case .featured: 30; case .spotlight: 58 } }
    var radius: CGFloat { switch self { case .regular: 8; case .compact: 4; case .featured: 7; case .spotlight: 12 } }
    var scoreSize: CGFloat { switch self { case .regular: 25; case .compact: 14; case .featured: 23; case .spotlight: 46 } }
    var timeSize: CGFloat { switch self { case .regular: 19; case .compact: 12; case .featured: 17; case .spotlight: 30 } }
}

struct Scorebug: View {
    let match: Match
    var size: ScorebugSize = .regular
    /// Changing this plays the goal punch: a quick swell and a springy settle.
    var punch: UUID? = nil

    var body: some View {
        ZStack {
            if match.hasScore, let home = match.homeTeam.score, let away = match.awayTeam.score {
                HStack(spacing: 0) {
                    digit(home)
                    Rectangle()
                        .fill(Palette.scorebugInk.opacity(0.14))
                        .frame(width: 1, height: size.height * 0.48)
                    digit(away)
                }
            } else {
                Text(match.kickoff.formatted(date: .omitted, time: .shortened))
                    .font(Typeface.score(size.timeSize))
                    .foregroundStyle(Palette.scorebugInk.opacity(0.88))
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Palette.scorebug, in: RoundedRectangle(cornerRadius: size.radius, style: .continuous))
        .overlay(alignment: .top) {
            // Broadcast-style live strip along the top edge of the bug.
            if match.status.isLive {
                Palette.live
                    .frame(height: size == .compact ? 1.5 : size == .spotlight ? 3 : 2)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: size.radius,
                                                      topTrailingRadius: size.radius,
                                                      style: .continuous))
            }
        }
        .keyframeAnimator(initialValue: 1.0, trigger: punch) { view, scale in
            view.scaleEffect(scale)
        } keyframes: { _ in
            SpringKeyframe(1.18, duration: 0.14, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.6, spring: Spring(duration: 0.5, bounce: 0.45))
        }
    }

    private func digit(_ value: Int) -> some View {
        Text("\(value)")
            .font(Typeface.score(size.scoreSize))
            .foregroundStyle(Palette.scorebugInk)
            .contentTransition(.numericText(value: Double(value)))
            .animation(.spring(duration: 0.45, bounce: 0), value: value)
            .frame(maxWidth: .infinity)
    }
}
