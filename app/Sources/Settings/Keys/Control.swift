nonisolated struct Control: Identifiable, Hashable {
    let id: String
    let title: String
    let standard: String

    static let buttons = [
        Control("a", "A", "z"), Control("b", "B", "x"),
        Control("x", "X", "c"), Control("y", "Y", "v"),
        Control("l", "L", "i"), Control("r", "R", "o"),
        Control("zl", "ZL", "left-shift"), Control("zr", "ZR", "space"),
        Control("plus", "Plus", "return"), Control("minus", "Minus", "delete"),
    ]
    static let pad = [
        Control("up", "Up", "w"), Control("down", "Down", "s"),
        Control("left", "Left", "a"), Control("right", "Right", "d"),
    ]
    static let leftStick = [
        Control("stick-up", "Up", "up"), Control("stick-down", "Down", "down"),
        Control("stick-left", "Left", "left"),
        Control("stick-right", "Right", "right"),
    ]
    static let rightStick = [
        Control("right-stick-up", "Up", "t"),
        Control("right-stick-down", "Down", "g"),
        Control("right-stick-left", "Left", "f"),
        Control("right-stick-right", "Right", "h"),
    ]

    private init(_ id: String, _ title: String, _ standard: String) {
        self.id = id
        self.title = title
        self.standard = standard
    }
}
