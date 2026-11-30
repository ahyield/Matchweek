import SwiftUI

/// "Pick your club": shown once at first launch and from Settings. A plain list of clubs:
/// a muted dot, the name, and a checkmark on the one you pick.
struct ClubPicker: View {
    let model: MatchweekModel
    let done: () -> Void

    @State private var selection: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pick your club")
                .typeface(Typeface.title(20))
                .foregroundStyle(Palette.ink)
            Text("Your club's games get the spotlight, the menu bar and goal alerts. You can change this any time in Settings.")
                .typeface(Typeface.meta(13))
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(3)
                .frame(maxWidth: 360, alignment: .leading)
                .padding(.top, 6)
                .padding(.bottom, 20)

            if model.clubs.isEmpty {
                Text("Clubs appear once the fixtures have loaded.")
                    .typeface(Typeface.meta(12.5))
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(model.clubs, id: \.id) { team in
                        chip(team)
                    }
                }
            }

            HStack(spacing: 8) {
                Spacer()
                Button("Not Now", action: done)
                    .keyboardShortcut(.cancelAction)
                Button("Continue") {
                    model.setFavourite(model.clubs.first { $0.id == selection })
                    done()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
            .padding(.top, 24)
        }
        .padding(.horizontal, 28)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .frame(width: 520)
        .background(Palette.background)
        .onAppear { selection = model.favouriteID }
    }

    private func chip(_ team: Team) -> some View {
        let selected = selection == team.id
        return Button {
            selection = team.id
        } label: {
            HStack(spacing: 9) {
                ClubDot(team: team, size: 8)
                Text(team.shortName)
                    .typeface(Typeface.meta(12.5, weight: selected ? .medium : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.focus)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background {
                Capsule().fill(selected ? Palette.segmentTrack : Palette.ink.opacity(0.0001))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(team.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
