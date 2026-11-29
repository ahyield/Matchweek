import Foundation

/// Settings and small caches shared by the app and the widget through an app group.
/// The group id comes from Info.plist (`AppGroupIdentifier`, built from the signing
/// team), so a clone signed by someone else gets its own group without code changes.
enum AppGroup {
    static let identifier: String? = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String

    static let defaults: UserDefaults = {
        if let identifier, !identifier.contains("$("), let suite = UserDefaults(suiteName: identifier) {
            return suite
        }
        return .standard
    }()
}

enum SettingsKey {
    static let favouriteTeamID = "favouriteTeamID"
    static let favouriteTeamName = "favouriteTeamName"
    static let goalAlerts = "goalAlerts"
    static let includeOwnGoalsAndPenalties = "includeOwnGoalsAndPenalties"
    static let alertKickoff = "alertKickoff"
    static let alertHalfTime = "alertHalfTime"
    static let alertFullTime = "alertFullTime"
    static let alertSound = "alertSound"
    static let menuBarEnabled = "menuBarEnabled"
    static let keepRunningInMenuBar = "keepRunningInMenuBar"
    static let tickerMode = "tickerMode"
    static let hasSeenClubPicker = "hasSeenClubPicker"
    static let appearance = "appearance"
}

/// The app's own light/dark choice. Widgets always follow the system: macOS draws them.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

enum GoalAlerts: String, CaseIterable, Identifiable {
    case favourite, all, off
    var id: String { rawValue }
}

enum TickerMode: String, CaseIterable, Identifiable {
    case live, favourite, icon
    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: "Live scores"
        case .favourite: "Your club only"
        case .icon: "Icon only"
        }
    }
}

extension UserDefaults {
    /// Registered once so @AppStorage and direct reads agree on defaults.
    static func registerAppDefaults() {
        AppGroup.defaults.register(defaults: [
            SettingsKey.goalAlerts: GoalAlerts.favourite.rawValue,
            SettingsKey.includeOwnGoalsAndPenalties: true,
            SettingsKey.alertKickoff: false,
            SettingsKey.alertHalfTime: false,
            SettingsKey.alertFullTime: true,
            SettingsKey.alertSound: true,
            SettingsKey.menuBarEnabled: true,
            SettingsKey.keepRunningInMenuBar: true,
            SettingsKey.tickerMode: TickerMode.live.rawValue,
            SettingsKey.appearance: Appearance.system.rawValue,
        ])
    }
}
