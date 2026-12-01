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

struct ShellLabels: Equatable, Sendable, Codable {
    var condition: String = "Health"
    var reserve: String = "Stamina"
    var pack: String = "Pack"
    var threads: String = "Open"
    var prompt: String = "What do you do?"
    var emptyPack: String = "You are carrying nothing."

    init() {}

    enum CodingKeys: String, CodingKey {
        case condition, reserve, pack, threads, prompt
        case emptyPack = "empty_pack"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        condition = try container.decodeIfPresent(String.self, forKey: .condition) ?? "Health"
        reserve = try container.decodeIfPresent(String.self, forKey: .reserve) ?? "Stamina"
        pack = try container.decodeIfPresent(String.self, forKey: .pack) ?? "Pack"
        threads = try container.decodeIfPresent(String.self, forKey: .threads) ?? "Open"
        prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? "What do you do?"
        emptyPack = try container.decodeIfPresent(String.self, forKey: .emptyPack) ?? "You are carrying nothing."
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(condition, forKey: .condition)
        try container.encode(reserve, forKey: .reserve)
        try container.encode(pack, forKey: .pack)
        try container.encode(threads, forKey: .threads)
        try container.encode(prompt, forKey: .prompt)
        try container.encode(emptyPack, forKey: .emptyPack)
    }
}

struct StoryThread: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var name: String
    var status: String
    var stake: String

    var isLive: Bool { status == "open" || status == "pressed" }
}

struct Person: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var name: String
    var note: String
    var look: String = ""
    var want: String = ""
    var last: String = ""

    init(id: String, name: String, note: String, look: String = "", want: String = "", last: String = "") {
        self.id = id
        self.name = name
        self.note = note
        self.look = look
        self.want = want
        self.last = last
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        look = try container.decodeIfPresent(String.self, forKey: .look) ?? ""
        want = try container.decodeIfPresent(String.self, forKey: .want) ?? ""
        last = try container.decodeIfPresent(String.self, forKey: .last) ?? ""
    }
}

struct PlaceCard: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var name: String
    var light: String = ""
    var materials: String = ""
    var fixed: String = ""

    init(id: String, name: String, light: String = "", materials: String = "", fixed: String = "") {
        self.id = id
        self.name = name
        self.light = light
        self.materials = materials
        self.fixed = fixed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        light = try container.decodeIfPresent(String.self, forKey: .light) ?? ""
        materials = try container.decodeIfPresent(String.self, forKey: .materials) ?? ""
        self.fixed = try container.decodeIfPresent(String.self, forKey: .fixed) ?? ""
    }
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
    /// Path relative to the tale folder, such as plates/<id>.img.
    var plateFile: String?
    /// Image bytes from the local engine. The API key never travels with them.
    var plateData: Data?

    init(id: UUID = UUID(), kind: Kind, text: String, plate: String? = nil, plateFile: String? = nil, plateData: Data? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.plate = plate
        self.plateFile = plateFile
        self.plateData = plateData
    }

    var hasPlate: Bool {
        plateData != nil || plate != nil || !(plateFile ?? "").isEmpty
    }
}

struct AdventureSession: Equatable, Sendable {
    var id: String = "the-mill"
    var title: String
    var premise: String = ""
    var voice: String = ""
    var labels: ShellLabels = ShellLabels()
    var place: Place
    var vitals: Vitals
    var inventory: [Item]
    var threads: [StoryThread] = []
    var facts: [String] = []
    var cast: [Person] = []
    var places: [PlaceCard] = []
    var visualLock: String = ""
    var pressure: String = ""
    var ending: String = ""
    var ended: Bool = false
    /// Player lines until the next picture. Rolled from 1 to 5 after each plate.
    var plateGap: Int? = nil
    var turns: [Turn]
    /// Muse Image response to chain the next plate from. Not an API key.
    var imageResponseId: String? = nil
    var portraitMark: String = ""
    var portraitFile: String? = nil
    var portraitData: Data? = nil
    /// Place name the newest scene plate actually shows.
    var platePlace: String = ""
    /// The narrator turn a picture is already coming for. Not written to disk.
    var plateAnchorID: UUID? = nil

    var actionsSincePlate: Int {
        let anchor = plateAnchorID.flatMap { id in turns.firstIndex { $0.id == id } }
            ?? turns.lastIndex { $0.hasPlate }
        guard let anchor else {
            return playerLines(in: turns)
        }
        return playerLines(in: turns[(anchor + 1)...])
    }

    var hasAnyPlate: Bool {
        plateAnchorID != nil || turns.contains(where: \.hasPlate) || imageResponseId != nil
    }

    private func playerLines(in turns: some Sequence<Turn>) -> Int {
        turns.filter { $0.kind == .player && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    var current: Turn? {
        turns.last { $0.kind == .narrator }
    }

    /// The newest picture, even after later lines have no plate of their own.
    var latestPlate: Turn? {
        turns.last { $0.hasPlate }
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
