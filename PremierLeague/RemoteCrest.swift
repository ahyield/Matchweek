import SwiftUI

struct RemoteCrest: View {
    let team: Team
    let size: CGFloat

    var body: some View {
        AsyncImage(url: team.badgeURL, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .transition(.opacity)
            } else {
                Circle().fill(Palette.ink.opacity(0.08))
                    .padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
