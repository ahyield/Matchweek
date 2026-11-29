import SwiftUI

/// Toolbar popover: the season as an 8 × 5 grid. The current week sits on the plate
/// (with the live line when something is on); the week being viewed gets a ring.
struct WeekPicker: View {
    let model: MatchweekModel
    let dismiss: () -> Void

    @State private var highlighted: Int?
    @FocusState private var focused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 8)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Season \(PremierLeagueAPI.season)/\(String(PremierLeagueAPI.season + 1).suffix(2))")
                .typeface(Typeface.meta(12, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 2)

            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(PremierLeagueAPI.weeks, id: \.self) { week in
                    cell(week)
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear {
            highlighted = model.weekNumber ?? model.currentWeek
            focused = true
        }
        // The highlight follows the week if it changes while the picker is open.
        .onChange(of: model.weekNumber) { _, week in highlighted = week }
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-8) }
        .onKeyPress(.downArrow) { move(8) }
        .onKeyPress(.return) {
            if let highlighted { go(to: highlighted) }
            return .handled
        }
    }

    private func cell(_ week: Int) -> some View {
        let current = week == model.currentWeek
        let viewing = week == model.weekNumber
        let future = (model.currentWeek ?? 0) < week
        return Button {
            go(to: week)
        } label: {
            Text("\(week)")
                .typeface(current ? Typeface.score(14) : future ? Typeface.meta(14) : Typeface.score(14))
                .foregroundStyle(current ? Palette.scorebugInk : future ? Palette.inkTertiary : Palette.ink)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    if current {
                        shape.fill(Palette.scorebug)
                            .overlay(alignment: .top) {
                                if model.current?.hasLiveMatch == true { Palette.live.frame(height: 2) }
                            }
                            .clipShape(shape)
                    } else if highlighted == week {
                        shape.fill(Palette.ink.opacity(0.06))
                    }
                }
                .overlay {
                    if viewing {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(current ? Palette.scorebugInk.opacity(0.5) : Palette.ink, lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { highlighted = week } }
        .accessibilityLabel("Matchweek \(week)\(current ? ", this week" : "")\(viewing ? ", showing" : "")")
    }

    private func move(_ delta: Int) -> KeyPress.Result {
        let start = highlighted ?? model.weekNumber ?? 1
        highlighted = min(max(start + delta, PremierLeagueAPI.weeks.lowerBound), PremierLeagueAPI.weeks.upperBound)
        return .handled
    }

    private func go(to week: Int) {
        dismiss()
        Task { await model.show(week: week) }
    }
}
