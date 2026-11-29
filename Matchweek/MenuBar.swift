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
        let day: Date
        let title: String
        let matches: [Match]
        var overflow = 0
        var isToday = false
        var id: Date { day }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.currentWeek.map { "Matchweek \($0)" } ?? "Matchweek")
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
                    VStack(alignment: .leading, spacing: 0) {
                        Text(section.title)
                            .typeface(Typeface.meta(11.5, weight: section.isToday ? .medium : .regular))
                            .foregroundStyle(section.isToday ? Palette.ink : Palette.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.top, 12)
                            .padding(.bottom, 6)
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
                    .background {
                        // The same soft wash the window puts behind today.
                        if section.isToday {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(Palette.ink.opacity(0.045))
                                .padding(.horizontal, -6)
                                .padding(.top, 4)
                                .padding(.bottom, -6)
                        }
                    }
                    .padding(.bottom, section.isToday ? 6 : 0)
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
                        Text("Open Matchweek").foregroundStyle(Palette.ink)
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
        menu.addItem(ActionMenuItem(title: "Quit Matchweek", key: "q") {
            NSApp.terminate(nil)
        })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// The week top down, in date order: earlier days (three rows each plus "and N more"),
    /// then all of today's games under a soft highlight, then any days still to come.
    private var sections: [Section] {
        guard let week = model.current else { return [] }
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return week.days.map { day in
            if cal.isDateInToday(day.day) {
                return Section(day: day.day, title: "Today", matches: day.matches, isToday: true)
            }
            if day.day < today {
                return Section(day: day.day, title: "\(day.day.weekdayTitle) results",
                               matches: Array(day.matches.prefix(3)),
                               overflow: max(day.matches.count - 3, 0))
            }
            return Section(day: day.day, title: day.day.weekdayTitle, matches: day.matches)
        }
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
