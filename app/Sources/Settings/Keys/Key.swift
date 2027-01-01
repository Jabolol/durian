import AppKit
import GameController

nonisolated enum Key {
    static func name(of code: GCKeyCode) -> String? { names[code.rawValue] }

    static func label(of name: String) -> String {
        symbols[name]
            ?? name.split(separator: "-").map(\.capitalized).joined(separator: " ")
    }

    private static let symbols = [
        "none": "None", "left": "←", "right": "→", "up": "↑", "down": "↓",
        "return": "↩ Return", "delete": "⌫ Delete", "tab": "⇥ Tab",
        "escape": "Escape", "hyphen": "-", "equals": "=", "comma": ",",
        "period": ".", "slash": "/", "semicolon": ";", "quote": "'",
        "grave": "`", "backslash": "\\", "left-bracket": "[",
        "right-bracket": "]", "left-shift": "⇧ Left", "right-shift": "⇧ Right",
        "left-control": "⌃ Left", "right-control": "⌃ Right",
        "left-option": "⌥ Left", "right-option": "⌥ Right",
        "left-command": "⌘ Left", "right-command": "⌘ Right",
    ]

    private static let modifiers = ["control", "shift", "option", "command"]

    private static let rows: [(first: Int, names: [String])] = [
        (0x04, "abcdefghijklmnopqrstuvwxyz1234567890".map(String.init)),
        (0x28, ["return", "escape", "delete", "tab", "space"]),
        (0x2d, ["hyphen", "equals", "left-bracket", "right-bracket"]),
        (0x31, ["backslash"]),
        (0x33, ["semicolon", "quote", "grave", "comma", "period"]),
        (0x38, ["slash", "caps-lock"]),
        (0x3a, (1...12).map { "f\($0)" }),
        (0x49, ["insert", "home", "page-up", "forward-delete", "end"]),
        (0x4e, ["page-down", "right", "left", "down", "up"]),
        (0x53, ["num-lock", "keypad-slash", "keypad-asterisk"]),
        (0x56, ["keypad-hyphen", "keypad-plus", "keypad-enter"]),
        (0x59, (1...9).map { "keypad-\($0)" }),
        (0x62, ["keypad-0", "keypad-period"]),
        (0x67, ["keypad-equals"]),
        (0xe0, modifiers.map { "left-\($0)" }),
        (0xe4, modifiers.map { "right-\($0)" }),
    ]

    private static let names = rows.reduce(into: [Int: String]()) { names, row in
        for (offset, name) in row.names.enumerated() {
            names[row.first + offset] = name
        }
    }

    @MainActor static func next() async -> String? {
        guard let keyboard = GCKeyboard.coalesced?.keyboardInput else { return nil }
        let silence = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .keyUp, .flagsChanged]) { _ in nil }
        defer {
            keyboard.keyChangedHandler = nil
            silence.map(NSEvent.removeMonitor)
        }
        let presses = AsyncStream<String> { continuation in
            var pressed: GCKeyCode?
            keyboard.keyChangedHandler = { _, _, code, isPressed in
                if isPressed {
                    pressed = code
                } else if code == pressed, let name = name(of: code) {
                    continuation.yield(name)
                }
            }
        }
        for await name in presses { return name }
        return nil
    }
}
