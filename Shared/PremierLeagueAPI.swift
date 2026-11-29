import Foundation

/// Client for the public pulselive API that powers premierleague.com.
struct PremierLeagueAPI {
    static let competition = 8
    static let season = 2026
    static let weeks = 1...38

    private static let base = URL(string: "https://sdp-prem-prod.premier-league-prod.pulselive.com/api/v1")!
    private static let lastWeekKey = "lastCurrentMatchweek"

    var session: URLSession = .shared

    func matchweek(_ number: Int) async throws -> Matchweek {
        let response: MatchweekResponse = try await get(
            "competitions/\(Self.competition)/seasons/\(Self.season)/matchweeks/\(number)/matches")
        let matches = response.data
            .sorted { ($0.kickoff, $0.homeTeam.name) < ($1.kickoff, $1.homeTeam.name) }
        return Matchweek(number: number, matches: matches)
    }

    /// Goals (and cards, subs) with minutes and player ids. Cached only ~5s upstream.
    func events(matchId: String) async throws -> MatchEvents {
        try await get("matches/\(matchId)/events")
    }

    /// When the current half kicked off, for a drift-free live clock.
    func halfStart(matchId: String, period: String) async throws -> Date? {
        let events: [TimelineEvent] = try await get("matches/\(matchId)/timeline")
        let marker = period == "SecondHalf" ? "SECOND_HALF_START" : "FIRST_HALF_START"
        return events.last { $0.eventType == marker }?.date
    }

    /// Both squads, keyed by player id, to put names to the ids in `events`.
    func roster(matchId: String) async throws -> [String: Player] {
        let lineups: [TeamLineup] = try await get("matches/\(matchId)/lineups")
        let players = lineups.flatMap(\.players)
        return Dictionary(players.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        var request = URLRequest(url: Self.base.appending(path: path))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// The API has no "current matchweek" endpoint, so find it: the first week that
    /// isn't over yet. Weeks are in date order, so a binary search needs ~5 requests.
    /// The last answer is remembered so the next lookup usually confirms it in 1-2.
    func currentMatchweek(now: Date = .now) async throws -> Matchweek {
        var fetched: [Int: Matchweek] = [:]
        func week(_ n: Int) async throws -> Matchweek {
            if let w = fetched[n] { return w }
            let w = try await matchweek(n)
            fetched[n] = w
            return w
        }

        let defaults = AppGroup.defaults
        let remembered = defaults.integer(forKey: Self.lastWeekKey)
        var result: Int?

        // Fast path: remembered week is still current (it's not over, but the one before is).
        if Self.weeks.contains(remembered) {
            let rememberedWeek = try await week(remembered)
            if !Self.isOver(rememberedWeek, now: now) {
                var previousOver = true
                if remembered > Self.weeks.lowerBound {
                    let previousWeek = try await week(remembered - 1)
                    previousOver = Self.isOver(previousWeek, now: now)
                }
                if previousOver { result = remembered }
            }
        }

        if result == nil {
            var low = Self.weeks.lowerBound, high = Self.weeks.upperBound
            while low < high {
                let mid = (low + high) / 2
                if try await Self.isOver(week(mid), now: now) {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            result = low
        }

        let current = result!
        defaults.set(current, forKey: Self.lastWeekKey)
        return try await week(current)
    }

    /// A week is over once nothing is live and ~18h have passed since its last game.
    /// Rearranged fixtures (played weeks away from the rest) are ignored so a single
    /// postponed game doesn't pin the app to an old week.
    static func isOver(_ week: Matchweek, now: Date) -> Bool {
        guard !week.matches.isEmpty, !week.hasLiveMatch else { return false }
        let kickoffs = week.matches.map(\.kickoff).sorted()
        let median = kickoffs[kickoffs.count / 2]
        let window: TimeInterval = 5 * 24 * 3600
        let lastKickoff = kickoffs.filter { abs($0.timeIntervalSince(median)) < window }.max() ?? median
        return now > lastKickoff.addingTimeInterval(18 * 3600)
    }
}
