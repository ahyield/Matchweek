import SwiftUI

/// Menu bar text: the live score, cycling through games when several are on;
/// otherwise just the ball.
struct MenuBarLabel: View {
    let model: MatchweekModel

    /// Deliberately static: no timelines, stacks or animation, just the model's string.
    var body: some View {
        if let text = model.tickerText {
            Label(text, systemImage: "soccerball")
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "soccerball")
        }
    }
}

/// Popover from the menu bar: the whole current week at a glance.
struct MenuBarPanel: View {
    let model: MatchweekModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(model.currentWeek.map { "Matchweek \($0)" } ?? "Premier League")
                    .font(Typeface.display(17))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                if !model.liveMatches.isEmpty {
                    HStack(spacing: 4) {
                        LiveDot(size: 5)
                        Text("\(model.liveMatches.count) live")
                    }
                    .font(Typeface.label(11))
                    .foregroundStyle(Palette.live)
                }
            }

            if let week = model.current {
                VStack(spacing: 4) {
                    ForEach(week.matches) { match in
                        FixtureRow(match: match, style: .compact, clock: model.clock(for: match)) { team, size in
                            RemoteCrest(team: team, size: size)
                        }
                        .frame(height: 24)
                    }
                }
            } else {
                Text(model.error ?? "Loading fixtures...")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }

            HStack {
                Button("Open Premier League") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(PressableButtonStyle())
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Palette.inkSecondary)
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 340)
        .background(Palette.background)
    }
}
