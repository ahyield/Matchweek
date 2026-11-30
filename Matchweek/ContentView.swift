import AppKit
import SwiftUI

struct ContentView: View {
    let model: MatchweekModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKey.hasSeenClubPicker, store: AppGroup.defaults) private var hasSeenClubPicker = false

    @State private var titleInToolbar = false
    /// Content has scrolled under the toolbar, so the soft edge shows.
    @State private var scrolled = false
    /// The day picked in the day bar. Only a click or arrow key changes it; scrolling
    /// leaves it alone. Opening the current week picks today (or the next matchday).
    @State private var selectedDay: Date?
    /// The day just jumped to, briefly highlighted so the jump is visible either way.
    @State private var flashDay: Date?
    /// Launch-time fit: the window grows (once) to show the whole matchweek.
    @State private var window: NSWindow?
    @State private var contentHeight: CGFloat = 0
    @State private var didFitWindow = false
    @State private var showWeekPicker = false
    @State private var showClubPicker = false
    @State private var expanded: Set<String> = []
    /// The row ↑↓ move between. A plain selection rather than SwiftUI focus, because rows
    /// can't take focus on macOS unless the system-wide Keyboard Navigation setting is on.
    @State private var selectedMatch: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content(proxy: proxy)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    // Room for the floating day bar below the last game.
                    .padding(.bottom, hasDayBar ? 84 : 28)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        contentHeight = height
                        fitWindowOnce()
                    }
            }
            .scrollContentBackground(.hidden)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 12 } action: { _, past in
                withAnimation(.easeOut(duration: 0.2)) { scrolled = past }
            }
            .overlay(alignment: .top) { ScrollEdgeFade().opacity(scrolled ? 1 : 0) }
            .overlay(alignment: .bottom) {
                if hasDayBar, let week = model.matchweek {
                    DayStrip(week: week, selection: selection(in: week)) { day in
                        jump(to: day, proxy: proxy)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                    .transition(.opacity)
                }
            }
            .coordinateSpace(.named(Self.scrollSpace))
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 46 } action: { _, past in
                withAnimation(.easeOut(duration: 0.2)) { titleInToolbar = past }
            }
            .onChange(of: model.weekNumber) { _, _ in
                selectedDay = nil
                selectedMatch = nil
                if model.pendingFocusMatchID != nil { revealPendingMatch(proxy) } else { scrollToFocusDay(proxy) }
            }
            // A widget tap: the link can land before the week has loaded, so it waits.
            .onChange(of: model.pendingFocusMatchID, initial: true) { _, _ in revealPendingMatch(proxy) }
            .onChange(of: model.matchweek?.matches.map(\.id)) { _, _ in revealPendingMatch(proxy) }
            .background { dayShortcuts(proxy) }
        }
        .background(Palette.background.ignoresSafeArea())
        .background(WindowAccessor { found in
            window = found
            // The soft scroll edge replaces the titlebar's hairline.
            found.titlebarSeparatorStyle = .none
        })
        .toolbar { toolbar }
        // No toolbar strip: the controls float as glass and the list fades under them.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle("")
        .sheet(isPresented: $showClubPicker) {
            ClubPicker(model: model) { showClubPicker = false }
        }
        .onChange(of: model.current?.number) { _, week in
            // First launch, once the clubs are known: offer the club picker one time.
            if week != nil, !hasSeenClubPicker, model.favouriteID == nil {
                hasSeenClubPicker = true
                showClubPicker = true
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(proxy: ScrollViewProxy) -> some View {
        if let week = model.matchweek {
            LazyVStack(alignment: .leading, spacing: 0) {
                WeekHeader(model: model, week: week)
                    .id("header")
                Section {
                    if model.error != nil {
                        OfflineNote(lastUpdated: model.lastUpdated)
                    }
                    if week.matches.isEmpty {
                        EmptyWeek(model: model, week: week)
                    }
                    ForEach(week.days, id: \.day) { day in
                        DayGroup(model: model, week: week, day: day,
                                 expanded: $expanded, selectedMatch: $selectedMatch)
                            .overlay(alignment: .top) {
                                // A marker a little above the day, so a jump leaves it some
                                // room under the floating toolbar.
                                Color.clear
                                    .frame(height: 12)
                                    .alignmentGuide(.top) { $0[.bottom] }
                                    .id(Self.anchorID(day.day))
                                    .accessibilityHidden(true)
                            }
                            .background {
                                // A soft wash behind the day's header and games: always on for
                                // today, and briefly on any day just jumped to.
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Palette.ink.opacity(dayWash(day.day)))
                                    .padding(.horizontal, -8)
                                    .padding(.top, 12)
                                    .padding(.bottom, -8)
                                    .allowsHitTesting(false)
                            }
                            .transition(weekTransition)
                    }
                }
            }
            .id(week.number)
            .transition(weekTransition)
            .animation(.easeOut(duration: 0.18), value: week.number)
        } else if model.error != nil {
            LoadFailed { Task { await model.loadCurrent() } }
        } else {
            LoadingSkeleton()
        }
    }

    /// The incoming week drifts 14pt in from the side it lives on.
    private var weekTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let shift: CGFloat = model.direction == .trailing ? 14 : -14
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: shift)),
                           removal: .opacity.combined(with: .offset(x: -shift)))
    }

    private static let scrollSpace = "matchweekScroll"

    /// Today rests at a faint wash; a jump lifts the target day briefly, then it settles
    /// back (to the resting wash for today, to nothing for other days).
    private func dayWash(_ day: Date) -> Double {
        if flashDay == day { return 0.065 }
        return Calendar.current.isDateInToday(day) ? 0.035 : 0
    }

    /// Once per launch, when the first matchweek has laid out, size the window to show
    /// all of it: 680pt wide (the content's max width plus margins) and as tall as the
    /// content, keeping the top edge in place and staying within the visible screen.
    private func fitWindowOnce() {
        guard !didFitWindow, model.matchweek != nil, contentHeight > 200, window != nil else { return }
        didFitWindow = true
        // Let crests, scorers and the spotlight settle before measuring for real.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard let window, let screen = window.screen ?? NSScreen.main else { return }
            let visible = screen.visibleFrame
            let chrome = window.frame.height - window.contentLayoutRect.height
            let size = CGSize(width: min(680, visible.width), height: min(contentHeight + chrome, visible.height))
            var frame = window.frame
            frame.origin.y += frame.height - size.height
            frame.size = size
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - size.height }
            if frame.maxX > visible.maxX { frame.origin.x = max(visible.minX, visible.maxX - size.width) }
            window.setFrame(frame, display: true, animate: !reduceMotion)
        }
    }

    private var hasDayBar: Bool { model.matchweek.map { !$0.matches.isEmpty } ?? false }

    private static func anchorID(_ day: Date) -> String { "day-\(Int(day.timeIntervalSince1970))" }

    /// The picked day, else today (or the next matchday) for the current week, else the
    /// first day.
    private func selection(in week: Matchweek) -> Date? {
        let days = week.days.map(\.day)
        if let selectedDay, days.contains(selectedDay) { return selectedDay }
        if week.number == model.currentWeek, let focus = week.focusDay() { return focus }
        return days.first
    }

    private func jump(to day: Date, proxy: ScrollViewProxy) {
        selectedDay = day
        withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0)) {
            proxy.scrollTo(Self.anchorID(day), anchor: .top)
        }
        // Show where the day is, even when there's nothing to scroll.
        withAnimation(.easeOut(duration: 0.18)) { flashDay = day }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            guard flashDay == day else { return }
            withAnimation(.easeOut(duration: 0.7)) { flashDay = nil }
        }
    }

    /// Opening the current week scrolls today (or the next matchday) into view; the day
    /// bar selects it through `selection(in:)`.
    /// Opens the match a widget tap asked for: expands its day if it was folded away,
    /// opens its details, and scrolls it into the middle of the window.
    private func revealPendingMatch(_ proxy: ScrollViewProxy) {
        guard let id = model.pendingFocusMatchID, let week = model.matchweek,
              let day = week.days.first(where: { $0.matches.contains { $0.id == id } }),
              let match = day.matches.first(where: { $0.id == id }) else { return }
        model.pendingFocusMatchID = nil
        if model.isCollapsible(day, in: week), !model.isExpanded(day: day.day, in: week) {
            model.toggleDay(day.day, in: week)
        }
        expanded.insert(id)
        selectedMatch = id
        Task { await model.loadScorers(for: match) }
        // The day first, so its lazy rows exist, then the match itself.
        jump(to: day.day, proxy: proxy)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0)) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private func scrollToFocusDay(_ proxy: ScrollViewProxy) {
        guard let week = model.matchweek, week.number == model.currentWeek,
              let focus = week.focusDay(), focus != week.days.first?.day else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            proxy.scrollTo(Self.anchorID(focus), anchor: .top)
        }
    }

    /// ⌘1…⌘7 jump to the nth day. Zero-size buttons keep the shortcuts live.
    private func dayShortcuts(_ proxy: ScrollViewProxy) -> some View {
        ZStack {
            ForEach(1...7, id: \.self) { n in
                Button("Day \(n)") {
                    guard let days = model.matchweek?.days, days.indices.contains(n - 1) else { return }
                    jump(to: days[n - 1].day, proxy: proxy)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(n))), modifiers: .command)
            }
            Button("Previous Game") { moveSelection(-1, proxy: proxy) }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button("Next Game") { moveSelection(1, proxy: proxy) }
                .keyboardShortcut(.downArrow, modifiers: [])
            // Only live with a selection, so the keys behave normally otherwise.
            Group {
                Button("Open Game") { toggleSelected() }
                    .keyboardShortcut(.return, modifiers: [])
                Button("Open Game") { toggleSelected() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Clear Selection") { selectedMatch = nil }
                    .keyboardShortcut(.escape, modifiers: [])
                Button("Copy Score") { copySelected() }
                    .keyboardShortcut("c", modifiers: .command)
            }
            .disabled(selectedMatch == nil)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// Order the rows appear in, for ↑↓. Collapsed days and the spotlight (which always
    /// shows its details) are skipped.
    private func selectionOrder(in week: Matchweek) -> [String] {
        let spotlight = model.spotlight(in: week)?.id
        return week.days.flatMap { day -> [String] in
            let collapsed = model.isCollapsible(day, in: week) && !model.isExpanded(day: day.day, in: week)
            return collapsed ? [] : day.matches.map(\.id).filter { $0 != spotlight }
        }
    }

    private func moveSelection(_ delta: Int, proxy: ScrollViewProxy) {
        guard let week = model.matchweek else { return }
        let order = selectionOrder(in: week)
        guard !order.isEmpty else { return }
        let index = selectedMatch.flatMap { order.firstIndex(of: $0) } ?? (delta > 0 ? -1 : order.count)
        let next = order[min(max(index + delta, 0), order.count - 1)]
        selectedMatch = next
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { proxy.scrollTo(next) }
    }

    private func copySelected() {
        guard let id = selectedMatch, let match = model.matchweek?.matches.first(where: { $0.id == id }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(match.tickerText, forType: .string)
    }

    private func toggleSelected() {
        guard let id = selectedMatch, let match = model.matchweek?.matches.first(where: { $0.id == id }) else { return }
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
            Task { await model.loadScorers(for: match) }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // The title is text, not a control: no glass capsule around it on macOS 26.
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .navigation) { toolbarTitle }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) { toolbarTitle }
        }
        // Title on the left, then a flexible space, so the week controls and refresh sit
        // at the trailing edge and stay put whether or not the title is showing.
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible)
        } else {
            ToolbarItem { Spacer() }
        }
        ToolbarItemGroup(placement: .automatic) {
            ControlGroup {
                Button {
                    Task { await model.show(week: (model.weekNumber ?? 2) - 1) }
                } label: {
                    Label("Previous Week", systemImage: "chevron.left")
                }
                .disabled((model.weekNumber ?? 1) <= PremierLeagueAPI.weeks.lowerBound)
                .help("Previous week")

                Button {
                    showWeekPicker.toggle()
                } label: {
                    Label("Choose Week", systemImage: "square.grid.2x2")
                }
                .help("Choose a week")
                .popover(isPresented: $showWeekPicker, arrowEdge: .bottom) {
                    WeekPicker(model: model) { showWeekPicker = false }
                }

                Button {
                    Task { await model.show(week: (model.weekNumber ?? 0) + 1) }
                } label: {
                    Label("Next Week", systemImage: "chevron.right")
                }
                .disabled((model.weekNumber ?? 38) >= PremierLeagueAPI.weeks.upperBound)
                .help("Next week")
            }

            Button {
                Task { await model.refresh() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: model.isLoading)
            }
            .help(model.lastUpdated.map { "Updated \($0.formatted(date: .omitted, time: .shortened))" } ?? "Refresh")
        }
    }

    private var toolbarTitle: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(model.weekNumber.map { "Matchweek \($0)" } ?? "Matchweek")
                .font(.system(size: 13, weight: .semibold))
            Text(toolbarSubtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .padding(.leading, 4)
        .opacity(titleInToolbar ? 1 : 0)
        .accessibilityHidden(!titleInToolbar)
    }

    private var toolbarSubtitle: String {
        var parts: [String] = []
        if let range = model.matchweek?.shortDateRange { parts.append(range) }
        if let live = model.matchweek?.liveCount, live > 0 { parts.append("\(live) live") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Header

private struct WeekHeader: View {
    let model: MatchweekModel
    let week: Matchweek

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Matchweek \(week.number)")
                .typeface(Typeface.title(26))
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText(value: Double(week.number)))
                .animation(.spring(duration: 0.35, bounce: 0), value: week.number)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 8) {
                if let range = week.dateRange {
                    Text(range).foregroundStyle(Palette.inkSecondary)
                }
                if model.error != nil {
                    separator
                    HStack(spacing: 5) {
                        Image(systemName: "wifi.slash").font(.system(size: 10, weight: .semibold))
                        Text("Offline")
                    }
                    .foregroundStyle(Palette.warning)
                } else if week.liveCount > 0 {
                    separator
                    HStack(spacing: 6) {
                        LiveDot()
                        Text("\(week.liveCount) live")
                            .contentTransition(.numericText(value: Double(week.liveCount)))
                    }
                    .foregroundStyle(Palette.live)
                }
                Spacer(minLength: 8)
                if model.isBrowsing {
                    Button("Back to This Week") { Task { await model.showCurrentWeek() } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("⌘T")
                } else if let updated = model.lastUpdated {
                    Text(model.error != nil ? "Last updated \(time(updated))" : "Updated \(time(updated))")
                        .foregroundStyle(Palette.inkTertiary)
                }
            }
            .typeface(Typeface.meta(12.5))
            .frame(minHeight: 17)
        }
        .padding(.top, 10)
        .padding(.bottom, 20)
    }

    private var separator: some View {
        Text("·").foregroundStyle(Palette.inkTertiary).accessibilityHidden(true)
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// Inline, above the list: the feed is unreachable and these scores are from a while ago.
private struct OfflineNote: View {
    let lastUpdated: Date?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.warning)
                Text("Can't reach the scores feed.\(lastUpdated.map { " Showing \($0.formatted(date: .omitted, time: .shortened))." } ?? "")")
                    .foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: 8)
                Text("Retrying").foregroundStyle(Palette.inkTertiary)
            }
            .typeface(Typeface.meta(12.5))
            .padding(.vertical, 10)
            .padding(.horizontal, 2)
            Palette.hairline.frame(height: 1)
        }
        .padding(.top, 8)
    }
}

// MARK: - Day groups

private struct DayGroup: View {
    let model: MatchweekModel
    let week: Matchweek
    let day: (day: Date, matches: [Match])
    @Binding var expanded: Set<String>
    @Binding var selectedMatch: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var collapsible: Bool { model.isCollapsible(day, in: week) }
    private var collapsed: Bool { collapsible && !model.isExpanded(day: day.day, in: week) }
    private var spotlight: Match? {
        guard !collapsed, let match = model.spotlight(in: week), day.matches.contains(where: { $0.id == match.id }) else {
            return nil
        }
        return match
    }

    var body: some View {
        let rows = day.matches.filter { $0.id != spotlight?.id }
        VStack(alignment: .leading, spacing: 0) {
            header
            if let spotlight {
                SpotlightCard(model: model, match: spotlight)
                    .id(spotlight.id)
                    .contextMenu { MatchMenu(model: model, match: spotlight) }
                    .padding(.bottom, 8)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            }
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, match in
                        if index > 0 {
                            GroupSeparator()
                        }
                        if collapsed {
                            FixtureRow(match: match, style: .compact, favouriteID: model.favouriteID,
                                       isStale: model.isStale(match), alignsWithRegular: true)
                            .frame(height: 34)
                            .contextMenu { MatchMenu(model: model, match: match) }
                        } else {
                            InteractiveRow(model: model, match: match, expanded: $expanded, selectedMatch: $selectedMatch)
                                .id(match.id)
                        }
                    }
                }
                .groupSurface()
                .animation(.spring(duration: 0.3, bounce: 0), value: collapsed)
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0), value: spotlight?.id)
    }

    private var header: some View {
        let isToday = Calendar.current.isDateInToday(day.day)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(isToday ? "Today" : day.day.weekdayTitle)
                .typeface(Typeface.meta(13, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text(isToday ? day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)) : day.day.dayMonthTitle)
                .typeface(Typeface.meta(13))
                .foregroundStyle(Palette.inkTertiary)
            Spacer(minLength: 8)
            if collapsible {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0)) {
                        model.toggleDay(day.day, in: week)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(day.matches.count == 1 ? "1 result" : "\(day.matches.count) results")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(collapsed ? 0 : 90))
                    }
                    .typeface(Typeface.meta(12.5))
                    .foregroundStyle(Palette.inkTertiary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(collapsed
                    ? (day.matches.count == 1 ? "Show 1 result" : "Show \(day.matches.count) results")
                    : "Collapse results")
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 22)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Hover widens the kit edges; click selects and expands. ↑↓, Return and Space live on the window.
private struct InteractiveRow: View {
    let model: MatchweekModel
    let match: Match
    @Binding var expanded: Set<String>
    @Binding var selectedMatch: String?

    @State private var isHovered = false

    private var isExpanded: Bool { expanded.contains(match.id) }

    var body: some View {
        FixtureRow(match: match,
                   clock: model.clock(for: match),
                   goal: model.goal(for: match),
                   scorers: model.scorers(for: match),
                   scorersUnavailable: model.scorersUnavailable(for: match),
                   favouriteID: model.favouriteID,
                   isHovered: isHovered,
                   isExpanded: isExpanded,
                   isFocused: selectedMatch == match.id,
                   isStale: model.isStale(match),
                   punch: model.punch(for: match))
        .onHover { isHovered = $0 }
        .onTapGesture {
            selectedMatch = match.id
            toggle()
        }
        .contextMenu { MatchMenu(model: model, match: match) }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isExpanded ? "Hides match details" : "Shows match details")
        .accessibilityAction { toggle() }
    }

    private func toggle() {
        if isExpanded {
            expanded.remove(match.id)
        } else {
            expanded.insert(match.id)
            Task { await model.loadScorers(for: match) }
        }
    }
}

/// Right-click: copy the score, make either side your club, find the ground.
private struct MatchMenu: View {
    let model: MatchweekModel
    let match: Match

    var body: some View {
        Button("Copy Score") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(match.tickerText, forType: .string)
        }
        Menu("Set as Your Club") {
            Button(match.homeTeam.name) { model.setFavourite(match.homeTeam) }
            Button(match.awayTeam.name) { model.setFavourite(match.awayTeam) }
        }
        if let ground = match.ground,
           let query = ground.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "maps://?q=\(query)") {
            Button("Show Ground in Maps") { NSWorkspace.shared.open(url) }
        }
    }
}

// MARK: - States

/// Rows the same size as real ones, breathing on opacity while the first fetch runs.
private struct LoadingSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Matchweek")
                .typeface(Typeface.title(26))
                .foregroundStyle(Palette.ink)
                .padding(.top, 10)
                .padding(.bottom, 43)
            RoundedRectangle(cornerRadius: 4)
                .fill(Palette.ink.opacity(0.06))
                .frame(width: 150, height: 12)
                .padding(.bottom, 12)
            VStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { index in
                    if index > 0 { GroupSeparator() }
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 4).fill(Palette.ink.opacity(0.05)).frame(height: 9)
                        RoundedRectangle(cornerRadius: 6).fill(Palette.plate.opacity(0.45)).frame(width: 64, height: 28)
                        RoundedRectangle(cornerRadius: 4).fill(Palette.ink.opacity(0.05)).frame(height: 9)
                    }
                    .padding(.horizontal, 24)
                    .frame(height: 67)
                }
            }
            .groupSurface()
            .opacity(dim ? 0.45 : 0.7)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { dim = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading fixtures")
    }
}

private struct LoadFailed: View {
    let retry: () -> Void

    var body: some View {
        StateMessage(symbol: "wifi.exclamationmark",
                     title: "Scores didn't load",
                     message: "Matchweek can't reach the scores feed. Check your connection. It tries again every 30 seconds.",
                     action: StateAction(title: "Try Again", perform: retry))
            .padding(.top, 96)
    }
}

private struct EmptyWeek: View {
    let model: MatchweekModel
    let week: Matchweek

    var body: some View {
        StateMessage(symbol: "soccerball",
                     title: "No fixtures yet",
                     message: "Matchweek \(week.number) dates come out closer to the time, usually after TV picks are made.",
                     action: backToThisWeek)
            .padding(.top, 60)
    }

    private var backToThisWeek: StateAction? {
        guard model.isBrowsing else { return nil }
        let model = self.model
        return StateAction(title: "Back to This Week") { Task { await model.showCurrentWeek() } }
    }
}

private struct StateAction {
    let title: String
    let perform: () -> Void
}

private struct StateMessage: View {
    let symbol: String
    let title: String
    let message: String
    let action: StateAction?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Palette.inkTertiary)
                .padding(.bottom, 6)
            Text(title)
                .typeface(Typeface.title(17))
                .foregroundStyle(Palette.ink)
            Text(message)
                .typeface(Typeface.meta(12.5))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 280)
            if let action {
                Button(action.title, action: action.perform)
                    .buttonStyle(.bordered)
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Hands back the hosting NSWindow, for the one-time launch fit.
private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            if let window = view?.window { onWindow(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Where the list meets the floating toolbar: the canvas colour fades out over a light
/// blur, so rows slide under the glass instead of being cut off by a line.
private struct ScrollEdgeFade: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            LinearGradient(stops: [.init(color: Palette.background, location: 0.35),
                                   .init(color: Palette.background.opacity(0.6), location: 0.65),
                                   .init(color: Palette.background.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(height: 78)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
