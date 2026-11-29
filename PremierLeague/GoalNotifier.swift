import UserNotifications

/// macOS notifications for goals spotted in the live feed.
enum GoalNotifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(match: Match, side: GoalSide, scorer: ScorerLine?) {
        let team = side == .home ? match.homeTeam : match.awayTeam
        let content = UNMutableNotificationContent()
        let label = scorer?.isOwnGoal == true ? "Own goal" : scorer?.isPenalty == true ? "Penalty goal" : "Goal"
        content.title = "\(label): \(scorer?.fullName ?? team.name)"
        let minute = match.statusText.map { " (\($0))" } ?? ""
        content.body = "\(match.homeTeam.shortName) \(match.homeTeam.score ?? 0)-\(match.awayTeam.score ?? 0) \(match.awayTeam.shortName)\(minute)"
        content.sound = .default
        // One notification per match: a later goal replaces the earlier one.
        let request = UNNotificationRequest(identifier: "goal-\(match.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
