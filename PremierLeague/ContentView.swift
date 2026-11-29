import SwiftUI

struct ContentView: View {
    let model: MatchweekModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The viewer's pick, remembered with the week it was made in. Anything else
    /// (another week, a day that no longer exists, no pick yet) falls back to the
    /// focus day, so midnight rollover and week changes need no bookkeeping.
    @State private var picked: (week: Int, filter: DayFilter)?

    private var filter: DayFilter {
        guard let week = model.matchweek else { return .week }
        if let picked, picked.week == week.number, Self.isValid(picked.filter, in: week) {
            return picked.filter
        }
        return defaultFilter(for: week)
    }

    var body: some View {
        VStack(spacing: 0) {
            MatchweekHeader(model: model, filter: filter, select: choose)
            content
        }
        .background(Palette.background.ignoresSafeArea())
        .background {
            // Cmd-T: back to the focus day. A zero-size button keeps the shortcut live.
            Button("Show Today") { resetToFocusDay() }
                .keyboardShortcut("t", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let week = model.matchweek {
            ScrollView {
                MatchweekList(model: model, week: week, filter: filter)
                    .id(ContentID(week: week.number, filter: filter))
                    .transition(slideTransition)
            }
            .scrollContentBackground(.hidden)
            .animation(.easeOut(duration: 0.18), value: ContentID(week: week.number, filter: filter))
        } else if let error = model.error {
            LoadFailedView(message: error) { Task { await model.loadCurrent() } }
        } else {
            ScrollView { SkeletonList() }
                .scrollDisabled(true)
        }
    }

    private struct ContentID: Hashable {
        let week: Int
        let filter: DayFilter
    }

    /// The incoming day or week drifts in from the side it lives on. Kept short
    /// because these changes are often keyboard-driven.
    private var slideTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let shift: CGFloat = model.direction == .trailing ? 14 : -14
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: shift)),
                           removal: .opacity.combined(with: .offset(x: -shift)))
    }

    private func choose(_ next: DayFilter) {
        guard next != filter, let week = model.matchweek else { return }
        slide(from: filter, to: next, in: week)
        picked = (week.number, next)
    }

    private func resetToFocusDay() {
        guard let week = model.matchweek else { return }
        let target = defaultFilter(for: week)
        if target != filter { slide(from: filter, to: target, in: week) }
        picked = nil
    }

    private func slide(from old: DayFilter, to new: DayFilter, in week: Matchweek) {
        model.setSlideDirection(Self.order(of: new, in: week) > Self.order(of: old, in: week) ? .trailing : .leading)
    }

    /// Current week opens on its focus day; other weeks open on the whole week.
    private func defaultFilter(for week: Matchweek) -> DayFilter {
        guard week.number == model.currentWeek, let day = week.focusDay() else { return .week }
        return .day(day)
    }

    private static func isValid(_ filter: DayFilter, in week: Matchweek) -> Bool {
        guard case .day(let day) = filter else { return true }
        return week.days.contains { $0.day == day }
    }

    /// Segment position, for slide direction. "Week" sits after every day.
    private static func order(of filter: DayFilter, in week: Matchweek) -> Int {
        guard case .day(let day) = filter else { return Int.max }
        return week.days.firstIndex { $0.day == day } ?? 0
    }
}

// MARK: - Header

private struct MatchweekHeader: View {
    let model: MatchweekModel
    let filter: DayFilter
    let select: (DayFilter) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Text(model.weekNumber.map { "Matchweek \($0)" } ?? "Matchweek")
                    .font(Typeface.display(30))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText(value: Double(model.weekNumber ?? 0)))
                    .animation(.spring(duration: 0.35, bounce: 0), value: model.weekNumber)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    CircleButton(systemImage: "chevron.left", label: "Previous matchweek") {
                        Task { await model.show(week: (model.weekNumber ?? 2) - 1) }
                    }
                    .disabled((model.weekNumber ?? 1) <= PremierLeagueAPI.weeks.lowerBound)
                    .keyboardShortcut("[", modifiers: .command)

                    CircleButton(systemImage: "chevron.right", label: "Next matchweek") {
                        Task { await model.show(week: (model.weekNumber ?? 0) + 1) }
                    }
                    .disabled((model.weekNumber ?? 38) >= PremierLeagueAPI.weeks.upperBound)
                    .keyboardShortcut("]", modifiers: .command)

                    CircleButton(systemImage: "arrow.clockwise", label: "Refresh", spinning: model.isLoading) {
                        Task { await model.refresh() }
                    }
                    .keyboardShortcut("r", modifiers: .command)
                }
            }

            HStack(spacing: 10) {
                if let range = model.matchweek?.dateRange {
                    Text(range)
                        .foregroundStyle(Palette.inkSecondary)
                }
                if let live = model.matchweek?.liveCount, live > 0 {
                    LivePill(count: live)
                }
                Spacer(minLength: 0)
                if let current = model.currentWeek, current != model.weekNumber {
                    Button("Back to this week") { Task { await model.show(week: current) } }
                        .buttonStyle(PressableButtonStyle())
                        .foregroundStyle(Palette.ink)
                        .font(.system(size: 12, weight: .semibold))
                } else if model.error != nil, model.matchweek != nil {
                    Label("Offline", systemImage: "wifi.slash")
                        .foregroundStyle(Palette.warning)
                } else if let updated = model.lastUpdated {
                    Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .frame(height: 18)

            if let week = model.matchweek, !week.matches.isEmpty {
                DayStrip(week: week, selection: filter, select: select)
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 34) // clears the traffic lights in the hidden title bar
        .padding(.bottom, 14)
    }
}

private struct LivePill: View {
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            LiveDot(size: 5)
            Text("\(count) live")
                .contentTransition(.numericText(value: Double(count)))
        }
        .font(Typeface.label(11))
        .foregroundStyle(Palette.live)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Palette.live.opacity(0.12), in: Capsule())
    }
}

private struct CircleButton: View {
    let systemImage: String
    let label: String
    var spinning = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .bold))
                .symbolEffect(.rotate, isActive: spinning)
                .frame(width: 28, height: 28)
                .foregroundStyle(isEnabled ? Palette.ink : Palette.inkTertiary)
                .background(Palette.surface.opacity(0.9), in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - List

private struct MatchweekList: View {
    let model: MatchweekModel
    let week: Matchweek
    let filter: DayFilter

    @State private var expanded: Set<String> = []

    private var days: [(day: Date, matches: [Match])] {
        guard case .day(let selected) = filter else { return week.days }
        return week.days.filter { $0.day == selected }
    }

    /// Live games, else the next kickoff (or one the feed hasn't started yet), from
    /// the days on screen. Only on the current week; history doesn't need a spotlight.
    private var spotlight: [Match] {
        guard week.number == model.currentWeek else { return [] }
        let shown = days.flatMap(\.matches)
        let live = shown.filter { $0.status.isLive }
        if !live.isEmpty { return live }
        let cutoff = Date.now.addingTimeInterval(-3 * 3600)
        return shown.first { $0.status == .upcoming && $0.kickoff > cutoff }.map { [$0] } ?? []
    }

    /// "No games today" when the current week's focus has moved on to a later day.
    private var noGamesTodayNote: String? {
        guard week.number == model.currentWeek, case .day(let day) = filter,
              !Calendar.current.isDateInToday(day), day > .now,
              week.focusDay() == day else { return nil }
        return "No games today. Next matchday is \(day.formatted(.dateTime.weekday(.wide)))."
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            if let note = noGamesTodayNote {
                Text(note)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.leading, 4)
                    .padding(.top, 2)
            }
            if !spotlight.isEmpty {
                Spotlight(model: model, matches: spotlight)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
            }
            if week.matches.isEmpty {
                Text("No fixtures scheduled for this matchweek yet.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
            }
            ForEach(days, id: \.day) { day in
                // One day on screen: the strip already says which, so skip its header.
                if filter == .week { DayHeader(day: day.day) }
                ForEach(day.matches) { match in
                    InteractiveFixtureRow(match: match,
                                          clock: model.clock(for: match),
                                          goal: model.goal(for: match),
                                          scorers: model.scorers(for: match),
                                          scorersUnavailable: model.scorersUnavailable(for: match),
                                          isExpanded: expanded.contains(match.id)) {
                        if expanded.contains(match.id) {
                            expanded.remove(match.id)
                        } else {
                            expanded.insert(match.id)
                            Task { await model.loadScorers(for: match) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }
}

/// Hover lifts the row and widens its kit tabs; click expands the match details.
private struct InteractiveFixtureRow: View {
    let match: Match
    let clock: LiveClock?
    let goal: GoalEvent?
    let scorers: MatchScorers?
    let scorersUnavailable: Bool
    let isExpanded: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: toggle) {
            FixtureRow(match: match, clock: clock, goal: goal, scorers: scorers,
                       scorersUnavailable: scorersUnavailable,
                       isHovered: isHovered, isExpanded: isExpanded) { team, size in
                RemoteCrest(team: team, size: size)
            }
        }
        .buttonStyle(RowPressStyle())
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .accessibilityHint(isExpanded ? "Hides match details" : "Shows match details")
    }
}

private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(duration: 0.18, bounce: 0), value: configuration.isPressed)
    }
}

private struct DayHeader: View {
    let day: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(day.weekdayTitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.ink)
            Text(day.dayMonthTitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
            if Calendar.current.isDateInToday(day) {
                Text("Today")
                    .font(Typeface.label(10))
                    .foregroundStyle(Palette.background)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Palette.ink, in: Capsule())
            }
        }
        .padding(.leading, 4)
        .padding(.top, 14)
        .padding(.bottom, 2)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Loading and failure

/// Same footprint as real rows, so nothing jumps when fixtures arrive.
private struct SkeletonList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Palette.ink.opacity(0.08))
                .frame(width: 140, height: 12)
                .padding(.leading, 4)
                .padding(.top, 18)
                .padding(.bottom, 6)
            ForEach(0..<7, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.surface.opacity(0.6))
                    .frame(height: 71)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Palette.scorebug.opacity(0.5))
                            .frame(width: 78, height: 34)
                            .offset(y: -8)
                    }
            }
        }
        .padding(.horizontal, 16)
        .accessibilityLabel("Loading fixtures")
    }
}

private struct LoadFailedView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Palette.inkTertiary)
            Text("Fixtures didn't load")
                .font(Typeface.display(20))
                .foregroundStyle(Palette.ink)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            Button("Try again", action: retry)
                .buttonStyle(PressableButtonStyle())
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.scorebugInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Palette.scorebug, in: Capsule())
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 40)
    }
}
