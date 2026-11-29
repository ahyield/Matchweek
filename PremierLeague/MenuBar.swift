import AppKit
import SwiftUI

/// Menu bar text, computed by the model. Deliberately static: a status item that
/// relayouts itself mid-layout trips AppKit's layout-recursion check.
struct MenuBarLabel: View {
    let model: MatchweekModel

    var body: some View {
        if let text = model.tickerText {
            Label(text, systemImage: "soccerball")
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "soccerball")
        }
    }
}

/// The popover: the whole current week in compact rows on the system material.
struct MenuBarPanel: View {
    let model: MatchweekModel
    @Environment(\.openWindow) private var openWindow

    private struct Section: Identifiable {
        let title: String?
        let matches: [Match]
        var overflow = 0
        var id: String { title ?? "live" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.currentWeek.map { "Matchweek \($0)" } ?? "Premier League")
                    .typeface(Typeface.title(15))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                if !model.liveMatches.isEmpty {
                    HStack(spacing: 5) {
                        LiveDot()
                        Text("\(model.liveMatches.count) live")
                    }
                    .typeface(Typeface.meta(12))
                    .foregroundStyle(Palette.live)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)

            if model.current == nil {
                Text(model.error == nil ? "Loading fixtures" : "Scores didn't load")
                    .typeface(Typeface.meta(12))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ForEach(sections) { section in
                    if let title = section.title {
                        Text(title)
                            .typeface(Typeface.meta(11.5))
                            .foregroundStyle(Palette.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.top, 12)
                            .padding(.bottom, 6)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(section.matches.enumerated()), id: \.element.id) { index, match in
                            if index > 0 { GroupSeparator(leading: 18, trailing: 16) }
                            FixtureRow(match: match, style: .compact, clock: model.clock(for: match),
                                       favouriteID: model.favouriteID, isStale: model.isStale(match)) { team, size in
                                RemoteCrest(team: team, size: size)
                            }
                            .frame(height: 30)
                        }
                    }
                    .groupSurface(radius: 9)
                    if section.overflow > 0 {
                        Text("and \(section.overflow) more")
                            .typeface(Typeface.meta(11.5))
                            .foregroundStyle(Palette.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.top, 6)
                    }
                }
            }

            footer
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .frame(width: 340)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Palette.hairline.frame(height: 1)
            HStack(spacing: 6) {
                Button {
                    openWindow(id: "main")
                    NSApp.activate()
                } label: {
                    HStack(spacing: 6) {
                        Text("Open Premier League").foregroundStyle(Palette.ink)
                        Text("⌘O").foregroundStyle(Palette.inkTertiary)
                    }
                    .typeface(Typeface.meta(12.5))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("o", modifiers: .command)
                Spacer()
                SettingsLink {
                    Image(systemName: "gearshape")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.inkSecondary)
                .help("Settings")
                // SwiftUI's Menu doesn't open inside a menu bar popover window, so this
                // pops a native menu at the pointer instead.
                Button(action: showOverflowMenu) {
                    Image(systemName: "ellipsis")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.inkSecondary)
                .help("More")
                .accessibilityLabel("More")
            }
            .padding(.horizontal, 4)
            .padding(.top, 10)
        }
        .padding(.top, 12)
    }

    private func showOverflowMenu() {
        let menu = NSMenu()
        menu.addItem(ActionMenuItem(title: "Refresh", key: "r") { [model] in
            Task { await model.refresh() }
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Quit Premier League", key: "q") {
            NSApp.terminate(nil)
        })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Live, Later today, each future day by name, then finished days (most recent first,
    /// three rows each plus "and N more").
    private var sections: [Section] {
        guard let week = model.current else { return [] }
        let cal = Calendar.current
        var result: [Section] = []
        let live = week.matches.filter { $0.status.isLive }
        if !live.isEmpty { result.append(Section(title: nil, matches: live)) }
        let laterToday = week.matches.filter { $0.status == .upcoming && cal.isDateInToday($0.kickoff) }
        if !laterToday.isEmpty { result.append(Section(title: "Later today", matches: laterToday)) }
        let today = cal.startOfDay(for: .now)
        for day in week.days where day.day > today {
            let upcoming = day.matches.filter { !$0.status.isLive }
            if !upcoming.isEmpty { result.append(Section(title: day.day.weekdayTitle, matches: upcoming)) }
        }
        for day in week.days.reversed() where day.day <= today {
            let done = day.matches.filter { $0.status == .finished || $0.isPostponed }
            guard !done.isEmpty else { continue }
            let title = cal.isDateInToday(day.day) ? "Today" : day.day.weekdayTitle
            result.append(Section(title: "\(title) results", matches: Array(done.prefix(3)),
                                  overflow: max(done.count - 3, 0)))
        }
        return result
    }
}

/// An NSMenuItem that runs a closure, for menus built in code.
private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, key: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func run() { handler() }
}
