import UserNotifications

/// macOS notifications: score in the title, scorer in the body, one thread per match.
enum GoalNotifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Title "Brighton 0–1 Newcastle"; body "Goal, Okafor 58′. Newcastle lead."
    static func goal(match: Match, side: GoalSide, scorer: ScorerLine?, sound: Bool) {
        let team = side == .home ? match.homeTeam : match.awayTeam
        let label = scorer?.isOwnGoal == true ? "Own goal" : scorer?.isPenalty == true ? "Penalty" : "Goal"
        var body = label
        if let scorer {
            body += ", \([scorer.name, scorer.minute].compactMap { $0 }.joined(separator: " "))"
        } else {
            body += ", \(team.shortName)"
        }
        body += ". " + state(after: match, scoringSide: side)
        post(id: "goal-\(match.id)", match: match, title: match.scoreLine, body: body, sound: sound)
    }

    static func kickoff(match: Match, sound: Bool) {
        let body = [match.stadium, match.kickoff.formatted(date: .omitted, time: .shortened)]
            .compactMap { $0 }.joined(separator: " · ")
        post(id: "kickoff-\(match.id)", match: match,
             title: "Kick-off · \(match.homeTeam.shortName) v \(match.awayTeam.shortName)", body: body, sound: sound)
    }

    static func halfTime(match: Match, scorers: MatchScorers?, sound: Bool) {
        post(id: "ht-\(match.id)", match: match, title: "Half-time · \(match.scoreLine)",
             body: summary(scorers) ?? "No goals yet", sound: sound)
    }

    static func fullTime(match: Match, scorers: MatchScorers?, sound: Bool) {
        post(id: "ft-\(match.id)", match: match, title: "Full time · \(match.scoreLine)",
             body: summary(scorers) ?? "No goals", sound: sound)
    }

    // MARK: Helpers

    /// "Newcastle lead." / "Level." / "Brighton pull one back."
    private static func state(after match: Match, scoringSide side: GoalSide) -> String {
        let home = match.homeTeam.score ?? 0, away = match.awayTeam.score ?? 0
        if home == away { return "Level." }
        let scorer = side == .home ? match.homeTeam : match.awayTeam
        let scorerAhead = side == .home ? home > away : away > home
        return scorerAhead ? "\(scorer.shortName) lead." : "\(scorer.shortName) pull one back."
    }

    /// "Okafor 12′, Okafor 58′ · Brennan 40′"
    private static func summary(_ scorers: MatchScorers?) -> String? {
        guard let scorers, !scorers.isEmpty else { return nil }
        return [scorers.home, scorers.away]
            .filter { !$0.isEmpty }
            .map { $0.map(\.text).joined(separator: ", ") }
            .joined(separator: " · ")
    }

    private static func post(id: String, match: Match, title: String, body: String, sound: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = "match-\(match.id)"
        content.sound = sound ? .default : nil
        // A fixed identifier per kind and match: each new goal replaces the last.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
