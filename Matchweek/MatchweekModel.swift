import Foundation
import Observation
import SwiftUI
import WidgetKit

/// One feed for the whole app: the window, the menu bar ticker and notifications.
/// The current matchweek is always polled; browsing another week fetches it on demand
/// without interrupting the live feed.
@MainActor
@Observable
final class MatchweekModel {
    private(set) var current: Matchweek?
    private(set) var browsed: Matchweek?
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var lastUpdated: Date?
    /// Which way the list slides when the week changes: later weeks come in from the right.
    private(set) var direction: Edge = .trailing
    /// Live clocks anchored to the moment the feed last reported a new minute.
    private(set) var clocks: [String: LiveClock] = [:]
    /// Goals currently being celebrated, by match id.
    private(set) var goals: [String: GoalEvent] = [:]
    /// Score punches, fired as each goal banner clears.
    private(set) var punches: [String: UUID] = [:]
    /// Who scored and when, for live games. Dropped when a game ends.
    private(set) var scorers: [String: MatchScorers] = [:]
    /// Scorers for finished games, fetched when a row is opened and kept for the session.
    private(set) var resultScorers: [String: MatchScorers] = [:]
    private(set) var resultScorersFailed: Set<String> = []
    /// Menu bar text; nil shows just the ball.
    private(set) var tickerText: String?
    /// No fresh data for a minute while something is live: clocks freeze, live marks go grey.
    private(set) var feedIsStale = false
    private(set) var favouriteID: String?
    private(set) var favouriteName: String?
    /// Finished days the viewer opened, per week, for this session only.
    private(set) var expandedDays: Set<String> = []
    /// A match to scroll to and open, from a widget deep link.
    var pendingFocusMatchID: String?

    private let api = PremierLeagueAPI()
    private var rosters: [String: [String: Player]] = [:]
    /// When each live game's current half kicked off, from the timeline.
    private var halfStarts: [String: (period: String, start: Date)] = [:]
    private var resultRequests: Set<String> = []
    private var pollTask: Task<Void, Never>?
    private var failures = 0
    private var lastGoal: (matchID: String, at: Date)?
    private let defaults = AppGroup.defaults

    var matchweek: Matchweek? { browsed ?? current }
    var weekNumber: Int? { matchweek?.number }
    var currentWeek: Int? { current?.number }
    var liveMatches: [Match] { current?.matches.filter { $0.status.isLive } ?? [] }
    var isBrowsing: Bool { browsed != nil }

    init() {
        UserDefaults.registerAppDefaults()
        favouriteID = defaults.string(forKey: SettingsKey.favouriteTeamID)
        favouriteName = defaults.string(forKey: SettingsKey.favouriteTeamName)
        if alertsMightFire { GoalNotifier.requestAuthorization() }
        Task { await loadCurrent() }
        startTicker()
    }

    // MARK: Navigation

    func show(week number: Int) async {
        guard PremierLeagueAPI.weeks.contains(number) else { return }
        if let shown = weekNumber, shown != number {
            direction = number > shown ? .trailing : .leading
        }
        if number == currentWeek {
            browsed = nil
            return
        }
        await perform { self.browsed = try await self.api.matchweek(number) }
    }

    func showCurrentWeek() async {
        if let currentWeek { await show(week: currentWeek) } else { await loadCurrent() }
    }

    func refresh() async {
        if let browsed {
            await perform { self.browsed = try await self.api.matchweek(browsed.number) }
        } else {
            await loadCurrent()
        }
    }

    func loadCurrent() async {
        await perform {
            let week = try await self.api.currentMatchweek()
            await self.apply(week)
        }
    }

    /// `matchweek://match/<id>`: open the current week and focus that match.
    func open(_ url: URL) {
        guard url.scheme == "matchweek", url.host() == "match" else { return }
        let id = url.lastPathComponent
        browsed = nil
        pendingFocusMatchID = id
    }

    // MARK: Per-match state

    /// The live clock, frozen at the last good update while the feed is stale.
    func clock(for match: Match) -> LiveClock? {
        guard var clock = clocks[match.id] else { return nil }
        if feedIsStale { clock.frozenAt = lastUpdated }
        return clock
    }
    func goal(for match: Match) -> GoalEvent? { goals[match.id] }
    func punch(for match: Match) -> UUID? { punches[match.id] }
    func scorers(for match: Match) -> MatchScorers? { scorers[match.id] ?? resultScorers[match.id] }
    func scorersUnavailable(for match: Match) -> Bool { resultScorersFailed.contains(match.id) }
    func isStale(_ match: Match) -> Bool { feedIsStale && match.status.isLive }

    /// On-demand scorers for a game that's over (live games are polled already).
    func loadScorers(for match: Match) async {
        guard !match.status.isLive, match.status != .upcoming, match.totalGoals > 0,
              resultScorers[match.id] == nil, !resultRequests.contains(match.id) else { return }
        resultRequests.insert(match.id)
        resultScorersFailed.remove(match.id)
        defer { resultRequests.remove(match.id) }

        async let events = api.events(matchId: match.id)
        async let roster = api.roster(matchId: match.id)
        guard let events = try? await events else {
            resultScorersFailed.insert(match.id)
            return
        }
        let names = (try? await roster) ?? [:]
        resultScorers[match.id] = MatchScorers(events: events, roster: names)
    }

    // MARK: Your club

    func setFavourite(_ team: Team?) {
        favouriteID = team?.id
        favouriteName = team?.name
        defaults.set(team?.id, forKey: SettingsKey.favouriteTeamID)
        defaults.set(team?.name, forKey: SettingsKey.favouriteTeamName)
        if team != nil { GoalNotifier.requestAuthorization() }
        updateTicker()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Every club we know about: the current week's teams, sorted by name.
    var clubs: [Team] {
        let teams = (current?.matches ?? []).flatMap { [$0.homeTeam, $0.awayTeam] }
        var seen = Set<String>()
        return teams.filter { seen.insert($0.id).inserted }.sorted { $0.name < $1.name }
    }

    /// Spotlight rules (current week only), first match wins:
    /// 1. your club live, 2. your club today, 3. the only live game,
    /// 4. the next kickoff within 24h when nothing is live, 5. nothing.
    func spotlight(in week: Matchweek, now: Date = .now) -> Match? {
        guard week.number == currentWeek else { return nil }
        let cal = Calendar.current
        let live = week.matches.filter { $0.status.isLive }
        if let fav = live.first(where: { $0.involves(favouriteID) }) { return fav }
        if let fav = week.matches.first(where: {
            $0.involves(favouriteID) && cal.isDateInToday($0.kickoff) && $0.status != .finished
        }) { return fav }
        if live.count == 1 { return live[0] }
        if live.isEmpty {
            return week.matches.first {
                $0.status == .upcoming && $0.kickoff > now.addingTimeInterval(-3 * 3600)
                    && $0.kickoff < now.addingTimeInterval(24 * 3600)
            }
        }
        return nil
    }

    // MARK: Collapsed days

    private func dayKey(_ week: Int, _ day: Date) -> String { "\(week)-\(Int(day.timeIntervalSince1970))" }

    /// A finished day that isn't today collapses to compact results, in the current week.
    func isCollapsible(_ day: (day: Date, matches: [Match]), in week: Matchweek) -> Bool {
        guard week.number == currentWeek, !Calendar.current.isDateInToday(day.day) else { return false }
        return day.matches.allSatisfy { match in
            switch match.status {
            case .finished, .other: true
            default: false
            }
        }
    }

    func isExpanded(day: Date, in week: Matchweek) -> Bool {
        expandedDays.contains(dayKey(week.number, day))
    }

    func toggleDay(_ day: Date, in week: Matchweek) {
        let key = dayKey(week.number, day)
        if expandedDays.contains(key) { expandedDays.remove(key) } else { expandedDays.insert(key) }
    }

    /// Day changes in the window slide the same way week changes do.
    func setSlideDirection(_ edge: Edge) { direction = edge }

    // MARK: Feed

    private func perform(_ work: () async throws -> Void) async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await work()
            lastUpdated = .now
            error = nil
            failures = 0
        } catch {
            self.error = error.localizedDescription
            failures += 1
        }
        updateStaleness()
        schedulePolling()
    }

    private func apply(_ week: Matchweek) async {
        let previous = current
        var newGoals: [(Match, GoalSide, Match)] = []
        var transitions: [(Match, Match)] = []
        if let previous, previous.number == week.number {
            newGoals = Self.goals(from: previous, to: week)
            let before = Dictionary(uniqueKeysWithValues: previous.matches.map { ($0.id, $0) })
            transitions = week.matches.compactMap { match in before[match.id].map { ($0, match) } }
        }
        current = week
        anchorClocks(for: week)
        if browsed?.number == week.number { browsed = nil }
        // Reloads from a background app count against the widget's budget, and the widget
        // ticks its own minute, so only push real changes: scores, status, red cards.
        if week.widgetSignature != previous?.widgetSignature {
            WidgetCenter.shared.reloadAllTimelines()
        }

        // Fetch scorers before celebrating so the banner and notification can name them.
        await refreshLiveDetails(for: week)
        anchorClocks(for: week)
        for (match, side, was) in newGoals {
            celebrate(match, side: side, scorer: confirmedScorer(of: match, side: side), was: was)
        }
        for (was, now) in transitions where now.involves(favouriteID) {
            notifyPhaseChange(from: was, to: now)
        }
        updateTicker()
    }

    /// Live games only: events every poll, lineups once per match. A failed fetch keeps
    /// the last good data and simply retries on the next poll.
    private func refreshLiveDetails(for week: Matchweek) async {
        let live = week.matches.filter { $0.status.isLive }
        let liveIDs = Set(live.map(\.id))
        // Games that just ended keep their last live scorers as the result.
        for (id, lines) in scorers where !liveIDs.contains(id) && resultScorers[id] == nil {
            resultScorers[id] = lines
        }
        scorers = scorers.filter { liveIDs.contains($0.key) }
        rosters = rosters.filter { liveIDs.contains($0.key) }
        halfStarts = halfStarts.filter { liveIDs.contains($0.key) }
        guard !live.isEmpty else { return }

        let api = self.api
        let needsRoster = Set(live.map(\.id).filter { rosters[$0] == nil })
        // The half's kick-off time, once per half (in play only; not at half-time).
        let needsHalfStart: [String: String] = Dictionary(uniqueKeysWithValues: live.compactMap { match in
            guard case .live = match.status, halfStarts[match.id]?.period != match.period else { return nil }
            return (match.id, match.period)
        })
        typealias Detail = (id: String, events: MatchEvents?, roster: [String: Player]?, halfStart: (String, Date)?)
        let results = await withTaskGroup(of: Detail.self) { group in
            for match in live {
                let fetchRoster = needsRoster.contains(match.id)
                let period = needsHalfStart[match.id]
                group.addTask {
                    async let events = try? api.events(matchId: match.id)
                    let roster = fetchRoster ? try? await api.roster(matchId: match.id) : nil
                    var halfStart: (String, Date)?
                    if let period, let start = try? await api.halfStart(matchId: match.id, period: period) {
                        halfStart = (period, start)
                    }
                    return (match.id, await events, roster, halfStart)
                }
            }
            var collected: [Detail] = []
            for await result in group { collected.append(result) }
            return collected
        }

        for (id, events, roster, halfStart) in results {
            if let roster { rosters[id] = roster }
            if let halfStart { halfStarts[id] = (period: halfStart.0, start: halfStart.1) }
            if let events {
                let next = MatchScorers(events: events, roster: rosters[id] ?? [:])
                if scorers[id] != next { scorers[id] = next }
            }
        }
    }

    /// Live clocks, preferring the half's real kick-off from the timeline (a broadcast
    /// clock with no drift). Without it, anchor to the feed's minute, re-anchoring only
    /// when that minute actually changes so repeated cached responses don't reset it.
    private func anchorClocks(for week: Matchweek, now: Date = .now) {
        var next: [String: LiveClock] = [:]
        for match in week.matches {
            guard case .live = match.status, let minute = match.minute else { continue }
            if let half = halfStarts[match.id], half.period == match.period {
                let clock = LiveClock.fromKickoff(half.start, period: match.period)
                // Trust it unless the feed is clearly ahead (a bad timestamp).
                if minute <= clock.minute(at: now) + 2 {
                    next[match.id] = clock
                    continue
                }
            }
            if let existing = clocks[match.id], existing.maxDrift == 3,
               existing.minute == minute, existing.period == match.period {
                next[match.id] = existing
            } else {
                next[match.id] = LiveClock(minute: minute, since: now, period: match.period)
            }
        }
        clocks = next
    }

    private func updateStaleness(now: Date = .now) {
        let stale = (current?.hasLiveMatch ?? false) && (lastUpdated.map { now.timeIntervalSince($0) > 60 } ?? false)
        if stale != feedIsStale { feedIsStale = stale }
    }

    // MARK: Goals

    private static func goals(from old: Matchweek, to new: Matchweek) -> [(Match, GoalSide, Match)] {
        let before = Dictionary(uniqueKeysWithValues: old.matches.map { ($0.id, $0) })
        var result: [(Match, GoalSide, Match)] = []
        for match in new.matches {
            guard let was = before[match.id] else { continue }
            // nil -> 0 is kickoff, not a goal; decreases are VAR corrections.
            if (match.homeTeam.score ?? 0) > (was.homeTeam.score ?? 0) { result.append((match, .home, was)) }
            if (match.awayTeam.score ?? 0) > (was.awayTeam.score ?? 0) { result.append((match, .away, was)) }
        }
        return result
    }

    /// The newest scorer, but only if the events feed already counts this goal;
    /// otherwise we'd name whoever scored the previous one.
    private func confirmedScorer(of match: Match, side: GoalSide) -> ScorerLine? {
        guard let lines = scorers[match.id] else { return nil }
        let goals = side == .home ? lines.home : lines.away
        let score = (side == .home ? match.homeTeam.score : match.awayTeam.score) ?? 0
        return goals.count == score ? goals.last : nil
    }

    /// Banner wipes in (0.32s), holds (2.4s, or 3.4s on the spotlight), wipes out (0.32s),
    /// and the new score lands with a punch as it clears.
    private func celebrate(_ match: Match, side: GoalSide, scorer: ScorerLine?, was: Match) {
        let event = GoalEvent(side: side, scorer: scorer,
                              homeBefore: was.homeTeam.score ?? 0, awayBefore: was.awayTeam.score ?? 0)
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.34)) { goals[match.id] = event }
        lastGoal = (match.id, .now)
        if shouldAlertGoal(in: match, scorer: scorer) {
            GoalNotifier.goal(match: match, side: side, scorer: scorer, sound: playSound)
        }
        let hold = current.flatMap { spotlight(in: $0)?.id == match.id ? 3.4 : nil } ?? 2.4
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.34 + hold))
            guard let self, self.goals[match.id]?.id == event.id else { return }
            withAnimation(.timingCurve(0.6, 0, 0.8, 0.2, duration: 0.34)) {
                _ = self.goals.removeValue(forKey: match.id)
                self.punches[match.id] = UUID()
            }
        }
    }

    #if DEBUG
    /// Plays the goal celebration on a live (or the first) fixture, for checking the motion.
    func simulateGoal() {
        guard let match = current?.matches.first(where: { $0.status.isLive }) ?? current?.matches.first else { return }
        let side: GoalSide = Bool.random() ? .home : .away
        celebrate(match, side: side, scorer: scorers(for: match).flatMap { $0.latest(side) }, was: match)
    }
    #endif

    // MARK: Notifications

    private var playSound: Bool { defaults.bool(forKey: SettingsKey.alertSound) }

    private var goalAlerts: GoalAlerts {
        GoalAlerts(rawValue: defaults.string(forKey: SettingsKey.goalAlerts) ?? "") ?? .favourite
    }

    private var alertsMightFire: Bool {
        goalAlerts == .all || (goalAlerts == .favourite && favouriteID != nil)
    }

    private func shouldAlertGoal(in match: Match, scorer: ScorerLine?) -> Bool {
        switch goalAlerts {
        case .off: return false
        case .favourite: guard match.involves(favouriteID) else { return false }
        case .all: break
        }
        if let scorer, scorer.isOwnGoal || scorer.isPenalty {
            return defaults.bool(forKey: SettingsKey.includeOwnGoalsAndPenalties)
        }
        return true
    }

    private func notifyPhaseChange(from was: Match, to now: Match) {
        switch (was.status, now.status) {
        case (.upcoming, .live), (.upcoming, .halfTime):
            if defaults.bool(forKey: SettingsKey.alertKickoff) { GoalNotifier.kickoff(match: now, sound: playSound) }
        case (.live, .halfTime):
            if defaults.bool(forKey: SettingsKey.alertHalfTime) {
                GoalNotifier.halfTime(match: now, scorers: scorers(for: now), sound: playSound)
            }
        case (let before, .finished) where before != .finished:
            if defaults.bool(forKey: SettingsKey.alertFullTime) {
                GoalNotifier.fullTime(match: now, scorers: scorers(for: now), sound: playSound)
            }
        default:
            break
        }
    }

    // MARK: Polling

    private func schedulePolling() {
        pollTask?.cancel()
        let delay = nextPollDelay()
        pollTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.poll()
        }
    }

    /// Live games re-fetch just the current week (the feed is cached for 30s, so polling
    /// faster gains nothing). Idle polls go through `loadCurrent` so an app left open
    /// rolls over to the next matchweek by itself.
    private func poll() async {
        if let week = current, week.hasLiveMatch || Self.awaitingKickoff(in: week, now: .now) {
            await perform {
                let fresh = try await self.api.matchweek(week.number)
                await self.apply(fresh)
            }
        } else {
            await loadCurrent()
        }
    }

    /// 30s while a game is live, wake at kickoff if one is near, 15 min otherwise.
    /// Failures back off exponentially (30s, 60s, 120s... capped at 10 min).
    private func nextPollDelay(now: Date = .now) -> Duration {
        if failures > 0 {
            let backoff: Double = 30 * pow(2.0, Double(failures - 1))
            return .seconds(min(backoff, 600.0))
        }
        guard let week = current else { return .seconds(30) }
        if week.hasLiveMatch || Self.awaitingKickoff(in: week, now: now) { return .seconds(30) }

        let idle: TimeInterval = 15 * 60
        if let kickoff = week.matches.first(where: { $0.status == .upcoming && $0.kickoff > now })?.kickoff,
           kickoff.timeIntervalSince(now) < idle {
            return .seconds(max(kickoff.timeIntervalSince(now), 30))
        }
        return .seconds(idle)
    }

    /// The feed can lag kickoff by a minute or two; keep polling fast until it goes live.
    private static func awaitingKickoff(in week: Matchweek, now: Date) -> Bool {
        week.matches.contains {
            $0.status == .upcoming && $0.kickoff <= now && now.timeIntervalSince($0.kickoff) < 3 * 3600
        }
    }

    // MARK: Ticker

    private func startTicker() {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                self.updateStaleness()
                self.updateTicker()
            }
        }
    }

    /// Priority: a goal in the last 60s, your club live, the only live game, several live
    /// (cycling every 8s), your club kicking off today, otherwise just the icon.
    /// "Your club only" keeps the club-specific lines; "Icon only" shows none.
    func updateTicker(now: Date = .now) {
        let mode = TickerMode(rawValue: defaults.string(forKey: SettingsKey.tickerMode) ?? "") ?? .live
        var text: String?
        if mode != .icon, let week = current {
            let live = week.matches.filter { $0.status.isLive }
            let allowsAny = mode == .live
            if let goal = lastGoal, now.timeIntervalSince(goal.at) < 60,
               let match = week.matches.first(where: { $0.id == goal.matchID }),
               allowsAny || match.involves(favouriteID) {
                text = "Goal · \(scoreOnly(match))"
            } else if let fav = live.first(where: { $0.involves(favouriteID) }) {
                text = tickerLine(fav, now: now)
            } else if allowsAny, live.count == 1 {
                text = tickerLine(live[0], now: now)
            } else if allowsAny, live.count > 1 {
                let index = Int(now.timeIntervalSince1970 / 8) % live.count
                text = tickerLine(live[index], now: now)
            } else if let fav = week.matches.first(where: {
                $0.involves(favouriteID) && $0.status == .upcoming && Calendar.current.isDateInToday($0.kickoff)
            }) {
                text = fav.tickerText
            }
        }
        // Only publish real changes so the status item isn't resized for nothing.
        if text != tickerText { tickerText = text }
    }

    private func scoreOnly(_ match: Match) -> String {
        "\(match.homeTeam.code) \(match.homeTeam.score ?? 0)–\(match.awayTeam.score ?? 0) \(match.awayTeam.code)"
    }

    private func tickerLine(_ match: Match, now: Date) -> String {
        if case .live = match.status, let clock = clock(for: match) {
            return "\(scoreOnly(match)) \(clock.label(at: now))"
        }
        return match.tickerText
    }
}
