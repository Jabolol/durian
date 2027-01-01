import SwiftUI

struct Stage: View {
    let game: Game
    let picture: CGImage?

    var body: some View {
        Rectangle()
            .fill(.clear)
            .overlay { scene.id(game.id).transition(.opacity) }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.8),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)
            }
            .animation(.smooth(duration: 0.4), value: game.id)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var scene: some View {
        if let picture {
            Photo(image: picture)
        } else {
            Artwork(game: game)
                .blur(radius: 60, opaque: true)
                .overlay(.background.opacity(0.45))
                .overlay {
                    Icon(game: game, side: 200)
                        .shadow(color: .black.opacity(0.3), radius: 22, y: 12)
                }
        }
    }
}
