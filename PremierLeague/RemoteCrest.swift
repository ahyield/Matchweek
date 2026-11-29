import SwiftUI

struct RemoteCrest: View {
    let team: Team
    let size: CGFloat

    var body: some View {
        AsyncImage(url: team.badgeURL, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .transition(.opacity)
            } else {
                // Until the crest arrives (or if it never does): a disc in the club's kit.
                KitDisc(kit: team.kit, size: size * 0.86)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
