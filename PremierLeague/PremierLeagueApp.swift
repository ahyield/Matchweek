import SwiftUI

@main
struct PremierLeagueApp: App {
    /// Owned by the app, not the window, so the menu bar and goal notifications stay
    /// live after the window is closed.
    @State private var model = MatchweekModel()

    var body: some Scene {
        Window("Premier League", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 420, minHeight: 480)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(width: 460, height: 780)
        .windowResizability(.contentMinSize)
        #if DEBUG
        .commands {
            CommandMenu("Debug") {
                Button("Simulate Goal") { model.simulateGoal() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
        }
        #endif

        MenuBarExtra {
            MenuBarPanel(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}
