import Foundation

struct MatchweekResponse: Decodable {
    let data: [Match]
}

struct Team: Decodable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let score: Int?
    let halfTimeScore: Int?
    let redCards: Int?

    var badgeURL: URL {
        URL(string: "https://resources.premierleague.com/premierleague25/badges/\(id).png")!
    }
}

enum MatchStatus: Hashable {
    case upcoming
    case live(clock: String?)
    case halfTime
    case finished
    case other(String)

    init(period: String, clock: String?) {
        switch period {
        case "PreMatch": self = .upcoming
        case "FullTime": self = .finished
        case "HalfTime": self = .halfTime
        case "Postponed", "Abandoned", "Cancelled", "Suspended": self = .other(period)
        default: self = .live(clock: clock)
        }
    }

    var isLive: Bool {
        switch self {
        case .live, .halfTime: true
        default: false
        }
    }
}

struct Match: Decodable, Identifiable, Hashable {
    let matchId: String
    let kickoff: Date
    let period: String
    let clock: String?
    let ground: String?
    let attendance: Int?
    let homeTeam: Team
    let awayTeam: Team

    var id: String { matchId }
    var status: MatchStatus { MatchStatus(period: period, clock: clock) }
    /// The feed sends 0-0 before kickoff, so a score only counts once the game is on.
    var hasScore: Bool { status != .upcoming && homeTeam.score != nil && awayTeam.score != nil }

    /// Minutes played, for progress bars. The feed's clock is "55" or "90+3".
    var minute: Int? {
        switch status {
        case .halfTime: 45
        case .finished: 90
        case .live(let clock): clock.flatMap { Int($0.prefix { $0.isNumber }) }
        default: nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case matchId, kickoff, kickoffTimezone, period, clock, ground, attendance, homeTeam, awayTeam
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matchId = try c.decode(String.self, forKey: .matchId)
        period = try c.decode(String.self, forKey: .period)
        clock = try c.decodeIfPresent(String.self, forKey: .clock)
        ground = try c.decodeIfPresent(String.self, forKey: .ground)
        attendance = try c.decodeIfPresent(Int.self, forKey: .attendance)
        homeTeam = try c.decode(Team.self, forKey: .homeTeam)
        awayTeam = try c.decode(Team.self, forKey: .awayTeam)

        // Kickoff comes as "2026-11-29 16:30:00" plus a separate zone ("GMT", "BST").
        let raw = try c.decode(String.self, forKey: .kickoff)
        let zone = try c.decodeIfPresent(String.self, forKey: .kickoffTimezone)
        guard let date = Match.parseKickoff(raw, zone: zone) else {
            throw DecodingError.dataCorruptedError(forKey: .kickoff, in: c, debugDescription: "Bad kickoff: \(raw)")
        }
        kickoff = date
    }

    private static func parseKickoff(_ raw: String, zone: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = zone.flatMap { TimeZone(abbreviation: $0) ?? TimeZone(identifier: $0) }
            ?? TimeZone(identifier: "Europe/London")
        return formatter.date(from: raw)
    }
}

enum GoalSide: Hashable { case home, away }

/// A goal spotted between two polls. `id` is unique per goal so views can replay
/// the celebration even if the same side scores twice in a row.
struct GoalEvent: Hashable {
    let id = UUID()
    let side: GoalSide
    var scorer: ScorerLine? = nil
    /// The score before this goal. The plate keeps showing it under the banner, so the
    /// new score lands (and the plate punches) as the banner clears.
    var homeBefore: Int? = nil
    var awayBefore: Int? = nil
}

struct Matchweek: Hashable {
    let number: Int
    let matches: [Match]

    var hasLiveMatch: Bool { matches.contains { $0.status.isLive } }

    /// Matches grouped by local calendar day, in kickoff order.
    var days: [(day: Date, matches: [Match])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: matches) { cal.startOfDay(for: $0.kickoff) }
        return grouped.keys.sorted().map { ($0, grouped[$0]!) }
    }
}

// MARK: - Live match detail (/matches/{id}/events and /lineups)

struct MatchEvents: Decodable {
    let homeTeam: TeamEvents
    let awayTeam: TeamEvents
}

struct TeamEvents: Decodable {
    /// Goals credited to this team, own goals included (scored by an opponent).
    let goals: [GoalRecord]?
}

struct GoalRecord: Decodable {
    let goalType: String?
    let period: String
    let time: String
    let playerId: String?
    let timestamp: String?
}

/// A phase marker from /matches/{id}/timeline: when each half really kicked off.
struct TimelineEvent: Decodable {
    let eventType: String
    let isoTimestampUtc: String?

    var date: Date? {
        guard let isoTimestampUtc else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: isoTimestampUtc)
            ?? ISO8601DateFormatter().date(from: isoTimestampUtc)
    }
}

struct TeamLineup: Decodable {
    let teamId: String
    let players: [Player]
}

struct Player: Decodable {
    let id: String
    let firstName: String?
    let lastName: String?
    /// Set for players known by one name or a nickname ("Alisson Becker").
    let knownName: String?

    /// Broadcast style: "Szoboszlai".
    var displayName: String { knownName ?? lastName ?? firstName ?? "" }
    var fullName: String {
        knownName ?? [firstName, lastName].compactMap { $0 }.joined(separator: " ")
    }
}

struct ScorerLine: Hashable {
    let name: String?
    let fullName: String?
    let minute: String
    /// Plain minute for placing the goal on a 90-minute rail (stoppage time clamps to 45/90).
    let minuteValue: Int
    let isOwnGoal: Bool
    let isPenalty: Bool

    /// "Szoboszlai 5′", "Mykolenko 25′ (OG)", or just "25′" if the name isn't known yet.
    var text: String {
        let note = isOwnGoal ? " (OG)" : isPenalty ? " (pen)" : ""
        return [name, minute].compactMap { $0 }.joined(separator: " ") + note
    }
}

struct MatchScorers: Hashable {
    let home: [ScorerLine]
    let away: [ScorerLine]

    var isEmpty: Bool { home.isEmpty && away.isEmpty }

    init(events: MatchEvents, roster: [String: Player]) {
        home = Self.lines(events.homeTeam.goals ?? [], roster: roster)
        away = Self.lines(events.awayTeam.goals ?? [], roster: roster)
    }

    func latest(_ side: GoalSide) -> ScorerLine? {
        side == .home ? home.last : away.last
    }

    private static func lines(_ goals: [GoalRecord], roster: [String: Player]) -> [ScorerLine] {
        goals
            .sorted { ($0.timestamp ?? "", $0.time) < ($1.timestamp ?? "", $1.time) }
            .map { goal in
                let player = goal.playerId.flatMap { roster[$0] }
                let minute = Int(goal.time.prefix { $0.isNumber }) ?? 0
                let type = goal.goalType?.lowercased() ?? ""
                return ScorerLine(name: player?.displayName,
                                  fullName: player?.fullName,
                                  minute: LiveClock.format(minute: minute, period: goal.period),
                                  minuteValue: goal.period == "FirstHalf" ? min(minute, 45) : min(minute, 90),
                                  isOwnGoal: type.hasPrefix("own"),
                                  isPenalty: type.contains("pen"))
            }
    }
}
