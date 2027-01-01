import SwiftUI

struct Photo: View {
    let image: CGImage

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .scaledToFill()
    }
}

struct Artwork: View {
    let game: Game

    var body: some View {
        if let image = game.icon {
            Photo(image: image)
        } else {
            LinearGradient(
                colors: game.colors, startPoint: .topLeading,
                endPoint: .bottomTrailing)
        }
    }
}

struct Icon: View {
    let game: Game
    let side: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
    }

    var body: some View {
        Artwork(game: game)
            .overlay { if game.icon == nil { initial } }
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.1)) }
            .accessibilityHidden(true)
    }

    private var initial: some View {
        Text(game.about == nil ? "?" : game.title.prefix(1))
            .font(.system(size: side * 0.5, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
    }
}
