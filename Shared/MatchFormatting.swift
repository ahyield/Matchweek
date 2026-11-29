import SwiftUI

extension Match {
    var statusText: String? {
        switch status {
        case .upcoming: nil
        case .live: minute.map { LiveClock.format(minute: $0, period: period) } ?? "Live"
        case .halfTime: "HT"
        case .finished: "FT"
        case .other(let text): text
        }
    }

    /// Widget table column: live minute, HT/FT, or the weekday for games on other days.
    var compactStatusText: String {
        if let status = statusText { return status == "Postponed" ? "PP" : status }
        if Calendar.current.isDateInToday(kickoff) { return "" }
        return kickoff.formatted(.dateTime.weekday(.abbreviated))
    }

    var statusColor: Color {
        switch status {
        case .live, .halfTime: Palette.live
        case .other: Palette.warning
        default: Palette.inkTertiary
        }
    }

    /// Menu bar ticker: "BHA 0-1 NEW 83'".
    var tickerText: String {
        let score = hasScore ? "\(homeTeam.score ?? 0)-\(awayTeam.score ?? 0)" : "v"
        let status = statusText.map { " \($0)" } ?? ""
        return "\(homeTeam.code) \(score) \(awayTeam.code)\(status)"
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
        return "\(home)-\(away)"
    }

    /// The beaten side once the game is over, so its name can step back.
    var loser: Team? {
        guard status == .finished, let home = homeTeam.score, let away = awayTeam.score, home != away else {
            return nil
        }
        return home < away ? homeTeam : awayTeam
    }

    var accessibilityDescription: String {
        let teams: String
        if hasScore, let home = homeTeam.score, let away = awayTeam.score {
            teams = "\(homeTeam.name) \(home), \(awayTeam.name) \(away)"
        } else {
            teams = "\(homeTeam.name) against \(awayTeam.name), kick-off \(kickoff.formatted(date: .abbreviated, time: .shortened))"
        }
        let reds = [homeTeam, awayTeam].compactMap { team -> String? in
            guard let count = team.redCards, count > 0 else { return nil }
            return "\(team.name) \(count == 1 ? "1 red card" : "\(count) red cards")"
        }
        let summary = reds.isEmpty ? teams : teams + ", " + reds.joined(separator: ", ")
        switch status {
        case .live(let clock): return summary + (clock.map { ", live, \($0) minutes" } ?? ", live")
        case .halfTime: return summary + ", half-time"
        case .finished: return summary + ", full time"
        case .other(let text): return summary + ", \(text.lowercased())"
        case .upcoming: return summary
        }
    }
}

extension Matchweek {
    var liveCount: Int { matches.filter { $0.status.isLive }.count }

    /// The day the app should open on: today if there are games, else the next
    /// matchday still to come, else the last one played.
    func focusDay(now: Date = .now) -> Date? {
        let cal = Calendar.current
        let days = self.days.map(\.day)
        let today = cal.startOfDay(for: now)
        if days.contains(today) { return today }
        return days.first { $0 > today } ?? days.last
    }

    /// "27 – 29 November", or "29 November – 2 December" across a month boundary.
    var dateRange: String? {
        guard let first = matches.first?.kickoff, let last = matches.last?.kickoff else { return nil }
        let cal = Calendar.current
        if cal.isDate(first, inSameDayAs: last) {
            return first.formatted(.dateTime.day().month(.wide))
        }
        return (first..<last).formatted(.interval.day().month(.wide))
    }
}

extension Date {
    var weekdayTitle: String { formatted(.dateTime.weekday(.wide)) }
    var dayMonthTitle: String { formatted(.dateTime.day().month(.wide)) }
}
