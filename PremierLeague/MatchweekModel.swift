import Foundation
import Observation
import SwiftUI
import WidgetKit

/// One feed for the whole app: the window, the menu bar ticker and goal notifications.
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
    /// Goals currently being celebrated, by match id. Each clears itself after a few seconds.
    private(set) var goals: [String: GoalEvent] = [:]
    /// Who scored and when, for live games only. Dropped when a game ends.
    private(set) var scorers: [String: MatchScorers] = [:]
    /// Player names per live match; lineups don't change mid-game, so fetched once.
    private var rosters: [String: [String: Player]] = [:]
    /// Scorers for finished games, fetched when a row is opened. A result never
    /// changes, so these are kept for the session.
    private(set) var resultScorers: [String: MatchScorers] = [:]
    private(set) var resultScorersFailed: Set<String> = []
    private var resultRequests: Set<String> = []
    /// Menu bar text, e.g. "BHA 0-1 NEW 83'"; nil shows just the ball. Computed here,
    /// not in the label, because a status item that relayouts itself mid-layout trips
    /// AppKit's layout-recursion check.
    private(set) var tickerText: String?
    private var tickerIndex = 0

    private let api = PremierLeagueAPI()
    private var pollTask: Task<Void, Never>?
    private var failures = 0

    var matchweek: Matchweek? { browsed ?? current }
    var weekNumber: Int? { matchweek?.number }
    var currentWeek: Int? { current?.number }
    var liveMatches: [Match] { current?.matches.filter { $0.status.isLive } ?? [] }

    init() {
        GoalNotifier.requestAuthorization()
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

    /// Day changes in the window slide the same way week changes do.
    func setSlideDirection(_ edge: Edge) { direction = edge }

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

    func clock(for match: Match) -> LiveClock? { clocks[match.id] }
    func goal(for match: Match) -> GoalEvent? { goals[match.id] }
    func scorers(for match: Match) -> MatchScorers? { scorers[match.id] ?? resultScorers[match.id] }

    /// On-demand scorers for a game that's over (live games are polled already).
    /// Two small requests the first time a result is opened, nothing after that.
    func loadScorers(for match: Match) async {
        guard !match.status.isLive, match.status != .upcoming,
              (match.homeTeam.score ?? 0) + (match.awayTeam.score ?? 0) > 0,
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

    func scorersUnavailable(for match: Match) -> Bool { resultScorersFailed.contains(match.id) }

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
        schedulePolling()
    }

    private func apply(_ week: Matchweek) async {
        let previous = current
        var newGoals: [(Match, GoalSide)] = []
        if let previous, previous.number == week.number {
            newGoals = Self.goals(from: previous, to: week)
        }
        current = week
        anchorClocks(for: week)
        updateTicker()
        if browsed?.number == week.number { browsed = nil }
        // A running app's reloads don't count against the widget's refresh budget,
        // so push every change in the current week straight to it.
        if week != previous {
            WidgetCenter.shared.reloadAllTimelines()
        }

        // Fetch scorers before celebrating so the banner and notification can name them.
        await refreshLiveDetails(for: week)
        for (match, side) in newGoals {
            celebrate(match, side: side, scorer: confirmedScorer(of: match, side: side))
        }
    }

    /// The newest scorer, but only if the events feed already counts this goal;
    /// otherwise we'd name whoever scored the previous one.
    private func confirmedScorer(of match: Match, side: GoalSide) -> ScorerLine? {
        guard let lines = scorers[match.id] else { return nil }
        let goals = side == .home ? lines.home : lines.away
        let score = (side == .home ? match.homeTeam.score : match.awayTeam.score) ?? 0
        return goals.count == score ? goals.last : nil
    }

    /// Live games only: events every poll, lineups once per match. A failed fetch keeps
    /// the last good data and simply retries on the next poll.
    private func refreshLiveDetails(for week: Matchweek) async {
        let live = week.matches.filter { $0.status.isLive }
        let liveIDs = Set(live.map(\.id))
        // Games that just ended keep their last live scorers as the result, so an
        // open row (or a later click) needs no extra request.
        for (id, lines) in scorers where !liveIDs.contains(id) && resultScorers[id] == nil {
            resultScorers[id] = lines
        }
        scorers = scorers.filter { liveIDs.contains($0.key) }
        rosters = rosters.filter { liveIDs.contains($0.key) }
        guard !live.isEmpty else { return }

        let api = self.api
        let needsRoster = Set(live.map(\.id).filter { rosters[$0] == nil })
        let results = await withTaskGroup(of: (String, MatchEvents?, [String: Player]?).self) { group in
            for match in live {
                let fetchRoster = needsRoster.contains(match.id)
                group.addTask {
                    async let events = try? api.events(matchId: match.id)
                    let roster = fetchRoster ? try? await api.roster(matchId: match.id) : nil
                    return (match.id, await events, roster)
                }
            }
            var collected: [(String, MatchEvents?, [String: Player]?)] = []
            for await result in group { collected.append(result) }
            return collected
        }

        for (id, events, roster) in results {
            if let roster { rosters[id] = roster }
            if let events {
                let next = MatchScorers(events: events, roster: rosters[id] ?? [:])
                if scorers[id] != next { scorers[id] = next }
            }
        }
    }

    /// Re-anchor a clock only when the feed's minute actually changes; repeated cached
    /// responses keep the existing anchor so the local clock keeps running.
    private func anchorClocks(for week: Matchweek, now: Date = .now) {
        var next: [String: LiveClock] = [:]
        for match in week.matches {
            guard case .live = match.status, let minute = match.minute else { continue }
            if let existing = clocks[match.id], existing.minute == minute, existing.period == match.period {
                next[match.id] = existing
            } else {
                next[match.id] = LiveClock(minute: minute, since: now, period: match.period)
            }
        }
        clocks = next
    }

    private static func goals(from old: Matchweek, to new: Matchweek) -> [(Match, GoalSide)] {
        let before = Dictionary(uniqueKeysWithValues: old.matches.map { ($0.id, $0) })
        var result: [(Match, GoalSide)] = []
        for match in new.matches {
            guard let was = before[match.id] else { continue }
            // nil -> 0 is kickoff, not a goal; decreases are VAR corrections.
            if (match.homeTeam.score ?? 0) > (was.homeTeam.score ?? 0) { result.append((match, .home)) }
            if (match.awayTeam.score ?? 0) > (was.awayTeam.score ?? 0) { result.append((match, .away)) }
        }
        return result
    }

    private func celebrate(_ match: Match, side: GoalSide, scorer: ScorerLine?) {
        let event = GoalEvent(side: side, scorer: scorer)
        withAnimation(.easeOut(duration: 0.35)) { goals[match.id] = event }
        GoalNotifier.post(match: match, side: side, scorer: scorer)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard let self, self.goals[match.id]?.id == event.id else { return }
            withAnimation(.easeOut(duration: 0.28)) { _ = self.goals.removeValue(forKey: match.id) }
        }
    }

    #if DEBUG
    /// Plays the goal celebration on the first fixture, for checking the motion.
    func simulateGoal() {
        guard let match = current?.matches.first(where: { $0.status.isLive }) ?? current?.matches.first else { return }
        let side: GoalSide = Bool.random() ? .home : .away
        celebrate(match, side: side, scorer: scorers[match.id]?.latest(side))
    }
    #endif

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

    /// Every 6s: rotate between live games and pick up the locally ticking minute.
    private func startTicker() {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6))
                guard let self else { return }
                if self.liveMatches.count > 1 { self.tickerIndex += 1 }
                self.updateTicker()
            }
        }
    }

    private func updateTicker(now: Date = .now) {
        let live = liveMatches
        var text: String?
        if !live.isEmpty {
            let match = live[tickerIndex % live.count]
            if let clock = clocks[match.id] {
                let score = "\(match.homeTeam.score ?? 0)-\(match.awayTeam.score ?? 0)"
                text = "\(match.homeTeam.code) \(score) \(match.awayTeam.code) \(clock.label(at: now))"
            } else {
                text = match.tickerText
            }
        }
        // Only publish real changes so the status item isn't resized for nothing.
        if text != tickerText { tickerText = text }
    }
}
