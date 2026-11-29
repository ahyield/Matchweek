import SwiftUI

extension Match {
    /// Kickoff has passed but the feed still says PreMatch.
    func isKickoffDue(now: Date = .now) -> Bool {
        status == .upcoming && kickoff <= now
    }

    var isPostponed: Bool {
        if case .other(let text) = status { return text == "Postponed" || text == "Cancelled" }
        return false
    }

    /// Sentence-case status for regular rows: "63′", "Half-time", "Full time", "Postponed".
    var statusText: String? {
        switch status {
        case .upcoming: nil
        case .live: minute.map { LiveClock.format(minute: $0, period: period) } ?? "Live"
        case .halfTime: "Half-time"
        case .finished: "Full time"
        case .other(let text): text
        }
    }

    /// Compact rows and widgets: live minute, HT, FT, PP, kickoff time later today,
    /// or the weekday for other days.
    var compactStatusText: String {
        switch status {
        case .live: return statusText ?? "Live"
        case .halfTime: return "HT"
        case .finished: return "FT"
        case .other(let text): return text == "Postponed" ? "PP" : String(text.prefix(3))
        case .upcoming:
            if Calendar.current.isDateInToday(kickoff) {
                return kickoff.formatted(date: .omitted, time: .shortened)
            }
            return kickoff.formatted(.dateTime.weekday(.abbreviated))
        }
    }

    var statusColor: Color {
        switch status {
        case .live, .halfTime: Palette.live
        case .other: Palette.warning
        default: Palette.inkTertiary
        }
    }

    /// Menu bar and copy: "RED 2–1 KIN 63′", "RED v KIN 15:00".
    var tickerText: String {
        guard hasScore, let home = homeTeam.score, let away = awayTeam.score else {
            return "\(homeTeam.code) v \(awayTeam.code) \(kickoff.formatted(date: .omitted, time: .shortened))"
        }
        let suffix: String
        switch status {
        case .halfTime: suffix = " HT"
        case .finished: suffix = " FT"
        default: suffix = statusText.map { " \($0)" } ?? ""
        }
        return "\(homeTeam.code) \(home)–\(away) \(awayTeam.code)\(suffix)"
    }

    /// "Redwater 2–1 Kingsmere" for notifications and copying.
    var scoreLine: String {
        guard hasScore, let home = homeTeam.score, let away = awayTeam.score else {
            return "\(homeTeam.shortName) v \(awayTeam.shortName)"
        }
        return "\(homeTeam.shortName) \(home)–\(away) \(awayTeam.shortName)"
    }

    /// "Emirates Stadium" from "Emirates Stadium, London".
    var stadium: String? {
        ground.map { String($0.split(separator: ",").first ?? Substring($0)) }
    }

    /// Only once the first half is over; before that the half-time score is just the score.
    var halfTimeText: String? {
        switch status {
        case .upcoming, .halfTime: return nil
        case .live where period == "FirstHalf": return nil
        default: break
        }
        guard let home = homeTeam.halfTimeScore, let away = awayTeam.halfTimeScore else { return nil }
        return "\(home)–\(away)"
    }

    var totalGoals: Int { (homeTeam.score ?? 0) + (awayTeam.score ?? 0) }

    /// The beaten side once the game is over, so its name can step back.
    var loser: Team? {
        guard status == .finished, let home = homeTeam.score, let away = awayTeam.score, home != away else {
            return nil
        }
        return home < away ? homeTeam : awayTeam
    }

    func involves(_ teamID: String?) -> Bool {
        guard let teamID else { return false }
        return homeTeam.id == teamID || awayTeam.id == teamID
    }

    func accessibilityDescription(favouriteID: String? = nil, stale: Bool = false) -> String {
        var text: String
        if hasScore, let home = homeTeam.score, let away = awayTeam.score {
            text = "\(homeTeam.name) \(home), \(awayTeam.name) \(away)"
        } else {
            text = "\(homeTeam.name) against \(awayTeam.name), kick-off \(kickoff.formatted(date: .abbreviated, time: .shortened))"
        }
        for team in [homeTeam, awayTeam] {
            if let count = team.redCards, count > 0 {
                text += ", \(team.name) \(count == 1 ? "1 red card" : "\(count) red cards")"
            }
        }
        switch status {
        case .live(let clock): text += clock.map { ", live, \($0) minutes" } ?? ", live"
        case .halfTime: text += ", half-time"
        case .finished: text += ", full time"
        case .other(let status): text += ", \(status.lowercased())"
        case .upcoming: if isKickoffDue() { text += ", kick-off due" }
        }
        if involves(favouriteID) { text += ", your club" }
        if stale { text += ", data may be out of date" }
        return text
    }
}

extension Matchweek {
    var liveCount: Int { matches.filter { $0.status.isLive }.count }

    /// What the widget shows apart from the minute: week, status, scores and red cards.
    /// The widget runs its own clock, so a changed minute alone isn't worth a reload.
    var widgetSignature: [String] {
        ["\(number)"] + matches.map { match in
            [match.id, match.period,
             "\(match.homeTeam.score ?? -1)-\(match.awayTeam.score ?? -1)",
             "\(match.homeTeam.redCards ?? 0)-\(match.awayTeam.redCards ?? 0)"].joined(separator: "|")
        }
    }

    /// "28–30 November", or "29 November – 2 December" across a month boundary.
    var dateRange: String? {
        guard let first = matches.first?.kickoff, let last = matches.last?.kickoff else { return nil }
        if Calendar.current.isDate(first, inSameDayAs: last) {
            return first.formatted(.dateTime.day().month(.wide))
        }
        return (first..<last).formatted(.interval.day().month(.wide))
    }

    /// "28–30 Nov" for the toolbar subtitle.
    var shortDateRange: String? {
        guard let first = matches.first?.kickoff, let last = matches.last?.kickoff else { return nil }
        if Calendar.current.isDate(first, inSameDayAs: last) {
            return first.formatted(.dateTime.day().month(.abbreviated))
        }
        return (first..<last).formatted(.interval.day().month(.abbreviated))
    }

    /// The day the app should open on: today if there are games, else the next
    /// matchday still to come, else the last one played.
    func focusDay(now: Date = .now) -> Date? {
        let days = self.days.map(\.day)
        let today = Calendar.current.startOfDay(for: now)
        if days.contains(today) { return today }
        return days.first { $0 > today } ?? days.last
    }
}

extension Date {
    var weekdayTitle: String { formatted(.dateTime.weekday(.wide)) }
    var dayMonthTitle: String { formatted(.dateTime.day().month(.wide)) }
}
