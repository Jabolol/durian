import GameController
import SwiftUI

enum Gamepad {
    static func follow(
        move: @escaping (MoveCommandDirection) -> Void, confirm: @escaping () -> Void
    ) async {
        var isFollowing = true
        defer { isFollowing = false }

        func bind(_ button: GCControllerButtonInput, _ action: @escaping () -> Void) {
            button.pressedChangedHandler = { _, _, isPressed in
                if isPressed && isFollowing { action() }
            }
        }
        func listen(to controller: GCController?) {
            guard let pad = controller?.extendedGamepad else { return }
            for stick in [pad.dpad, pad.leftThumbstick] {
                bind(stick.left) { move(.left) }
                bind(stick.right) { move(.right) }
                bind(stick.up) { move(.up) }
                bind(stick.down) { move(.down) }
            }
            bind(pad.buttonA, confirm)
        }

        GCController.controllers().forEach(listen)
        let connections = NotificationCenter.default
            .notifications(named: .GCControllerDidConnect)
        for await connection in connections {
            listen(to: connection.object as? GCController)
        }
    }
}
