import AppKit
import Foundation

struct Vitals: Equatable, Sendable, Codable {
    var health: Int
    var healthMax: Int
    var stamina: Int
    var staminaMax: Int

    func clamped() -> Vitals {
        Vitals(
            health: min(max(0, health), healthMax),
            healthMax: healthMax,
            stamina: min(max(0, stamina), staminaMax),
            staminaMax: staminaMax
        )
    }

    enum CodingKeys: String, CodingKey {
        case health
        case healthMax = "health_max"
        case stamina
        case staminaMax = "stamina_max"
    }
}

struct Item: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var name: String
    var detail: String
    var note: String?
}

struct Place: Equatable, Sendable, Codable {
    var name: String
    var note: String
}

struct Turn: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case player
        case narrator
    }

    var id: UUID
    var kind: Kind
    var text: String
    /// Bundled plate name, without an extension.
    var plate: String?
    /// Image bytes from the local engine. The API key never travels with them.
    var plateData: Data?

    init(id: UUID = UUID(), kind: Kind, text: String, plate: String? = nil, plateData: Data? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.plate = plate
        self.plateData = plateData
    }

    var hasPlate: Bool {
        plateData != nil || plate != nil
    }
}

struct AdventureSession: Equatable, Sendable {
    var title: String
    var place: Place
    var vitals: Vitals
    var inventory: [Item]
    var turns: [Turn]
    /// Muse Image response to chain the next plate from. Not an API key.
    var imageResponseId: String? = nil

    var current: Turn? {
        turns.last { $0.kind == .narrator }
    }

    /// Everything except the latest narrator beat. A player line typed while
    /// the next beat is still arriving stays in the log.
    var history: [Turn] {
        guard let index = turns.lastIndex(where: { $0.kind == .narrator }) else {
            return turns
        }
        return Array(turns[..<index]) + Array(turns[(index + 1)...])
    }
}

enum PlateLoader {
    static func image(named name: String) -> NSImage? {
        if let url = Bundle.module.url(forResource: name, withExtension: "jpg"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "jpg") {
            return NSImage(contentsOf: url)
        }
        return nil
    }
}
