import ServiceManagement
import SwiftUI
import UserNotifications

/// Stock macOS settings: three tabs, each a grouped form. Apple owns this chrome.
struct SettingsView: View {
    let model: MatchweekModel

    var body: some View {
        TabView {
            GeneralSettings(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            NotificationSettings(model: model)
                .tabItem { Label("Notifications", systemImage: "bell") }
            MenuBarSettings()
                .tabItem { Label("Menu Bar", systemImage: "menubar.rectangle") }
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    let model: MatchweekModel

    @AppStorage(SettingsKey.keepRunningInMenuBar, store: AppGroup.defaults) private var keepRunning = true
    @AppStorage(SettingsKey.appearance, store: AppGroup.defaults) private var appearance = Appearance.system.rawValue
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var showPicker = false

    var body: some View {
        Form {
            Section("Your club") {
                HStack(spacing: 10) {
                    if let team = favouriteTeam {
                        RemoteCrest(team: team, size: 20)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.favouriteName ?? "None")
                        Text("Spotlight, menu bar, small widget and goal alerts follow this club.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Change…") { showPicker = true }
                }
            }
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: appearance) { _, value in
                    AppDelegate.apply(Appearance(rawValue: value) ?? .system)
                }
            } footer: {
                Text("The desktop widget follows your Mac's appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("App") {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            openAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Keep running in the menu bar when the window closes", isOn: $keepRunning)
            }
            Section {
                LabeledContent("Last updated",
                               value: model.lastUpdated?.formatted(date: .omitted, time: .shortened) ?? "Not yet")
            } header: {
                Text("Data")
            } footer: {
                Text("Scores come from a public feed and can run up to a minute behind TV.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showPicker) {
            ClubPicker(model: model) { showPicker = false }
        }
    }

    private var favouriteTeam: Team? {
        model.clubs.first { $0.id == model.favouriteID }
    }
}

private struct NotificationSettings: View {
    let model: MatchweekModel

    @AppStorage(SettingsKey.goalAlerts, store: AppGroup.defaults) private var goalAlerts = GoalAlerts.favourite.rawValue
    @AppStorage(SettingsKey.includeOwnGoalsAndPenalties, store: AppGroup.defaults) private var includeOwnGoals = true
    @AppStorage(SettingsKey.alertKickoff, store: AppGroup.defaults) private var kickoff = false
    @AppStorage(SettingsKey.alertHalfTime, store: AppGroup.defaults) private var halfTime = false
    @AppStorage(SettingsKey.alertFullTime, store: AppGroup.defaults) private var fullTime = true
    @AppStorage(SettingsKey.alertSound, store: AppGroup.defaults) private var sound = true
    @State private var denied = false

    var body: some View {
        Form {
            if denied {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Notifications are off")
                            Text("Allow them in System Settings to get goal alerts.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open System Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
            Section("Goals") {
                Picker("Alert me for", selection: $goalAlerts) {
                    Text(model.favouriteName.map { "\($0) only" } ?? "Your club only").tag(GoalAlerts.favourite.rawValue)
                    Text("All matches").tag(GoalAlerts.all.rawValue)
                    Text("Off").tag(GoalAlerts.off.rawValue)
                }
                Toggle("Include own goals and penalties", isOn: $includeOwnGoals)
                    .disabled(goalAlerts == GoalAlerts.off.rawValue)
            }
            if let name = model.favouriteName {
                Section("\(name) matches") {
                    Toggle("Kick-off", isOn: $kickoff)
                    Toggle("Half-time score", isOn: $halfTime)
                    Toggle("Full-time score", isOn: $fullTime)
                    Toggle("Play sound", isOn: $sound)
                }
            }
        }
        .formStyle(.grouped)
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            denied = settings.authorizationStatus == .denied
        }
        .onChange(of: goalAlerts) { _, value in
            if value != GoalAlerts.off.rawValue { GoalNotifier.requestAuthorization() }
        }
    }
}

private struct MenuBarSettings: View {
    @AppStorage(SettingsKey.menuBarEnabled, store: AppGroup.defaults) private var menuBarEnabled = true
    @AppStorage(SettingsKey.tickerMode, store: AppGroup.defaults) private var tickerMode = TickerMode.live.rawValue

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: $menuBarEnabled)
                Picker("Ticker shows", selection: $tickerMode) {
                    ForEach(TickerMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .disabled(!menuBarEnabled)
            }
        }
        .formStyle(.grouped)
    }
}
