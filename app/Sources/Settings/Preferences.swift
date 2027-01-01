import SwiftUI

package enum Power: String, Codable, CaseIterable {
    case automatic, saving, full

    var name: LocalizedStringKey {
        switch self {
        case .automatic: "On Battery"
        case .saving: "Always"
        case .full: "Never"
        }
    }
}

package struct Preferences: Codable {
    package var title: String?
    var fps: Int?
    var power: Power?
    var savingResolution: Int?
    var fullScreen: Bool?
    var hud: Bool?
    var volume: Int?
    var width: Int?
    package var data: String?
    var keys: [String: String]?
    var games: [String: Preferences]?

    package enum CodingKeys: String, CodingKey {
        case title, fps, power, hud, volume, width, data, keys, games
        case fullScreen = "full-screen"
        case savingResolution = "saving-resolution"
    }
}

func ?? <Value: Sendable>(
    binding: Binding<Value?>, standard: Value
) -> Binding<Value> {
    Binding {
        binding.wrappedValue ?? standard
    } set: {
        binding.wrappedValue = $0
    }
}
