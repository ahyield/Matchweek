import AppKit
import SwiftUI

@main
struct PremierLeagueApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Owned by the app, not the window, so the menu bar and notifications stay live
    /// after the window is closed.
    @State private var model = MatchweekModel()
    @AppStorage(SettingsKey.menuBarEnabled, store: AppGroup.defaults) private var menuBarEnabled = true
    @AppStorage(SettingsKey.appearance, store: AppGroup.defaults) private var appearance = Appearance.system.rawValue

    var body: some Scene {
        Window("Premier League", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 460, minHeight: 520)
                .onOpenURL { model.open($0) }
                .onChange(of: appearance, initial: true) { _, value in
                    AppDelegate.apply(Appearance(rawValue: value) ?? .system)
                }
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        // Always open the window at launch, even if it was closed when the app last quit.
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        // A close first guess; ContentView then fits the window to the matchweek once.
        .defaultSize(width: 680, height: 900)
        .windowResizability(.contentMinSize)
        .handlesExternalEvents(matching: ["pleague"])
        .commands {
            // Menu commands work from anywhere in the app, including the week picker popover.
            CommandMenu("Matchweek") {
                Button("Previous Week") {
                    Task { await model.show(week: (model.weekNumber ?? 2) - 1) }
                }
                .disabled((model.weekNumber ?? 1) <= PremierLeagueAPI.weeks.lowerBound)

                Button("Next Week") {
                    Task { await model.show(week: (model.weekNumber ?? 0) + 1) }
                }
                .disabled((model.weekNumber ?? 38) >= PremierLeagueAPI.weeks.upperBound)

                Button("This Week") { Task { await model.showCurrentWeek() } }
                    .keyboardShortcut("t", modifiers: .command)
                    .disabled(!model.isBrowsing)

                Divider()

                Button("Refresh") { Task { await model.refresh() } }
                    .keyboardShortcut("r", modifiers: .command)

                #if DEBUG
                Divider()
                Button("Simulate Goal") { model.simulateGoal() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                #endif
            }
        }

        Settings {
            SettingsView(model: model)
        }

        MenuBarExtra(isInserted: $menuBarEnabled) {
            MenuBarPanel(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Quits with the last window unless "Keep running in the menu bar" is on (and the
/// menu bar item is actually showing).
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set on the app, not a view, so every window, the menu bar popover and Settings
    /// switch together, even while the main window is closed.
    static func apply(_ stored: Appearance) {
        switch forcedAppearance ?? stored {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// Debug builds only: `-forceAppearance dark` (or light) overrides the setting for one
    /// run, for screenshots, without touching the saved preference.
    private static var forcedAppearance: Appearance? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "forceAppearance").flatMap(Appearance.init(rawValue:))
        #else
        nil
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let stored = AppGroup.defaults.string(forKey: SettingsKey.appearance) ?? ""
        Self.apply(Appearance(rawValue: stored) ?? .system)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let defaults = AppGroup.defaults
        let keepRunning = defaults.object(forKey: SettingsKey.keepRunningInMenuBar) as? Bool ?? true
        let menuBar = defaults.object(forKey: SettingsKey.menuBarEnabled) as? Bool ?? true
        return !(keepRunning && menuBar)
    }
}
