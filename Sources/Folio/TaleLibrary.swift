import Foundation

struct TaleSummary: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var place: String
    var note: String
    var lastLine: String
    var modified: Date
}

struct TaleFile: Codable {
    var id: String
    var title: String
    var premise: String
    var voice: String
    var labels: ShellLabels
    var place: Place
    var vitals: Vitals
    var inventory: [Item]
    var threads: [StoryThread]
    var facts: [String]
    var cast: [Person]
    var places: [PlaceCard]
    var visualLock: String
    var pressure: String
    var ending: String
    var ended: Bool
    var plateGap: Int?
    var platePlace: String
    var portraitMark: String
    var portraitFile: String?
    var imageResponseId: String?
    var turns: [FileTurn]
    var plateBase64: String?

    enum CodingKeys: String, CodingKey {
        case id, title, premise, voice, labels, place, vitals, inventory, threads, facts, cast, places, pressure, turns, ending, ended
        case visualLock = "visual_lock"
        case plateGap = "plate_gap"
        case platePlace = "plate_place"
        case portraitMark = "portrait_mark"
        case portraitFile = "portrait_file"
        case imageResponseId = "image_response_id"
        case plateBase64 = "plate_base64"
    }

    init(
        id: String,
        title: String,
        premise: String,
        voice: String,
        labels: ShellLabels,
        place: Place,
        vitals: Vitals,
        inventory: [Item],
        threads: [StoryThread],
        facts: [String],
        cast: [Person],
        places: [PlaceCard] = [],
        visualLock: String = "",
        pressure: String,
        ending: String = "",
        ended: Bool = false,
        plateGap: Int? = nil,
        platePlace: String = "",
        portraitMark: String = "",
        portraitFile: String? = nil,
        imageResponseId: String?,
        turns: [FileTurn],
        plateBase64: String?
    ) {
        self.id = id
        self.title = title
        self.premise = premise
        self.voice = voice
        self.labels = labels
        self.place = place
        self.vitals = vitals
        self.inventory = inventory
        self.threads = threads
        self.facts = facts
        self.cast = cast
        self.places = places
        self.visualLock = visualLock
        self.pressure = pressure
        self.ending = ending
        self.ended = ended
        self.plateGap = plateGap
        self.platePlace = platePlace
        self.portraitMark = portraitMark
        self.portraitFile = portraitFile
        self.imageResponseId = imageResponseId
        self.turns = turns
        self.plateBase64 = plateBase64
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        premise = try container.decodeIfPresent(String.self, forKey: .premise) ?? ""
        voice = try container.decodeIfPresent(String.self, forKey: .voice) ?? ""
        labels = try container.decodeIfPresent(ShellLabels.self, forKey: .labels) ?? ShellLabels()
        place = try container.decode(Place.self, forKey: .place)
        vitals = try container.decode(Vitals.self, forKey: .vitals)
        inventory = try container.decodeIfPresent([Item].self, forKey: .inventory) ?? []
        threads = try container.decodeIfPresent([StoryThread].self, forKey: .threads) ?? []
        facts = try container.decodeIfPresent([String].self, forKey: .facts) ?? []
        cast = try container.decodeIfPresent([Person].self, forKey: .cast) ?? []
        places = try container.decodeIfPresent([PlaceCard].self, forKey: .places) ?? []
        visualLock = try container.decodeIfPresent(String.self, forKey: .visualLock) ?? ""
        pressure = try container.decodeIfPresent(String.self, forKey: .pressure) ?? ""
        ending = try container.decodeIfPresent(String.self, forKey: .ending) ?? ""
        ended = try container.decodeIfPresent(Bool.self, forKey: .ended) ?? false
        plateGap = try container.decodeIfPresent(Int.self, forKey: .plateGap)
        platePlace = try container.decodeIfPresent(String.self, forKey: .platePlace) ?? ""
        portraitMark = try container.decodeIfPresent(String.self, forKey: .portraitMark) ?? ""
        portraitFile = try container.decodeIfPresent(String.self, forKey: .portraitFile)
        imageResponseId = try container.decodeIfPresent(String.self, forKey: .imageResponseId)
        turns = try container.decodeIfPresent([FileTurn].self, forKey: .turns) ?? []
        plateBase64 = try container.decodeIfPresent(String.self, forKey: .plateBase64)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(premise, forKey: .premise)
        try container.encode(voice, forKey: .voice)
        try container.encode(labels, forKey: .labels)
        try container.encode(place, forKey: .place)
        try container.encode(vitals, forKey: .vitals)
        try container.encode(inventory, forKey: .inventory)
        try container.encode(threads, forKey: .threads)
        try container.encode(facts, forKey: .facts)
        try container.encode(cast, forKey: .cast)
        try container.encode(places, forKey: .places)
        try container.encode(visualLock, forKey: .visualLock)
        try container.encode(pressure, forKey: .pressure)
        try container.encode(ending, forKey: .ending)
        try container.encode(ended, forKey: .ended)
        try container.encodeIfPresent(plateGap, forKey: .plateGap)
        try container.encode(platePlace, forKey: .platePlace)
        try container.encode(portraitMark, forKey: .portraitMark)
        try container.encodeIfPresent(portraitFile, forKey: .portraitFile)
        try container.encodeIfPresent(imageResponseId, forKey: .imageResponseId)
        try container.encode(turns, forKey: .turns)
        try container.encodeIfPresent(plateBase64, forKey: .plateBase64)
    }
}

struct FileTurn: Codable {
    var id: String?
    var kind: String
    var text: String
    var plate: String?
    var plateFile: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, text, plate
        case plateFile = "plate_file"
    }
}

enum TaleLibrary {
    static func directory() -> URL {
        let fileManager = FileManager.default
        if let override = ProcessInfo.processInfo.environment["FOLIO_SESSIONS"], !override.isEmpty {
            let url = URL(fileURLWithPath: override, isDirectory: true)
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        var cursor = URL(fileURLWithPath: fileManager.currentDirectoryPath)
        for _ in 0..<6 {
            if fileManager.fileExists(atPath: cursor.appendingPathComponent("backend/flow.json").path) {
                let sessions = cursor.appendingPathComponent("sessions", isDirectory: true)
                try? fileManager.createDirectory(at: sessions, withIntermediateDirectories: true)
                return sessions
            }
            cursor.deleteLastPathComponent()
        }
        let home = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("code/text_adventure")
        if fileManager.fileExists(atPath: home.appendingPathComponent("backend/flow.json").path) {
            let sessions = home.appendingPathComponent("sessions", isDirectory: true)
            try? fileManager.createDirectory(at: sessions, withIntermediateDirectories: true)
            return sessions
        }
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Folio/sessions", isDirectory: true)
        try? fileManager.createDirectory(at: support, withIntermediateDirectories: true)
        return support
    }

    static func openingAsk() -> String {
        let flow = directory().deletingLastPathComponent().appendingPathComponent("backend/flow.json")
        guard let data = try? Data(contentsOf: flow),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ask = json["opening_ask"] as? String,
              !ask.isEmpty
        else {
            return "A place, a trouble, and who has it."
        }
        return ask
    }

    static func summaries() -> [TaleSummary] {
        let root = directory()
        let fileManager = FileManager.default
        guard let folders = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var tales: [TaleSummary] = []
        for folder in folders {
            let file = folder.appendingPathComponent("tale.json")
            guard let data = try? Data(contentsOf: file),
                  let tale = try? JSONDecoder().decode(TaleFile.self, from: data)
            else { continue }
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            tales.append(
                TaleSummary(
                    id: tale.id,
                    title: tale.title,
                    place: tale.place.name,
                    note: tale.place.note,
                    lastLine: tale.turns.last?.text ?? "",
                    modified: modified
                )
            )
        }
        return tales.sorted { $0.modified > $1.modified }
    }

    static func load(id: String) -> AdventureSession? {
        let folder = directory().appendingPathComponent(id, isDirectory: true)
        let file = folder.appendingPathComponent("tale.json")
        guard let data = try? Data(contentsOf: file),
              let tale = try? JSONDecoder().decode(TaleFile.self, from: data)
        else { return nil }
        return session(from: tale, folder: folder)
    }

    static func saveUndo(_ session: AdventureSession) {
        save(session, name: "undo.json", writeImages: false)
    }

    static func loadUndo(id: String) -> AdventureSession? {
        let folder = directory().appendingPathComponent(id, isDirectory: true)
        let file = folder.appendingPathComponent("undo.json")
        guard let data = try? Data(contentsOf: file),
              let tale = try? JSONDecoder().decode(TaleFile.self, from: data)
        else { return nil }
        return session(from: tale, folder: folder)
    }

    static func clearUndo(id: String) {
        let file = directory().appendingPathComponent(id).appendingPathComponent("undo.json")
        try? FileManager.default.removeItem(at: file)
    }

    static func save(_ session: AdventureSession, name: String = "tale.json", writeImages: Bool = true) {
        let folder = directory().appendingPathComponent(session.id, isDirectory: true)
        let plates = folder.appendingPathComponent("plates", isDirectory: true)
        if writeImages {
            try? FileManager.default.createDirectory(at: plates, withIntermediateDirectories: true)
        }
        var portraitFile = session.portraitFile
        if writeImages, let data = session.portraitData {
            let url = plates.appendingPathComponent("portrait.img")
            if (try? data.write(to: url, options: .atomic)) != nil {
                portraitFile = "plates/portrait.img"
            }
        }
        var turns: [FileTurn] = []
        for turn in session.turns {
            var plateFile = turn.plateFile
            if plateFile == nil, turn.plateData != nil {
                plateFile = "plates/\(turn.id.uuidString).img"
            }
            if writeImages, let data = turn.plateData {
                let name = "\(turn.id.uuidString).img"
                let url = plates.appendingPathComponent(name)
                if (try? data.write(to: url, options: .atomic)) != nil {
                    plateFile = "plates/\(name)"
                }
            }
            turns.append(
                FileTurn(
                    id: turn.id.uuidString,
                    kind: turn.kind == .player ? "player" : "narrator",
                    text: turn.text,
                    plate: turn.plate,
                    plateFile: plateFile
                )
            )
        }
        let tale = TaleFile(
            id: session.id,
            title: session.title,
            premise: session.premise,
            voice: session.voice,
            labels: session.labels,
            place: session.place,
            vitals: session.vitals,
            inventory: session.inventory,
            threads: session.threads,
            facts: session.facts,
            cast: session.cast,
            places: session.places,
            visualLock: session.visualLock,
            pressure: session.pressure,
            ending: session.ending,
            ended: session.ended,
            plateGap: session.plateGap,
            platePlace: session.platePlace,
            portraitMark: session.portraitMark,
            portraitFile: portraitFile,
            imageResponseId: session.imageResponseId,
            turns: turns,
            plateBase64: nil
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(tale),
              var text = String(data: data, encoding: .utf8)
        else { return }
        text = text.replacingOccurrences(of: " : ", with: ": ")
        if !text.hasSuffix("\n") {
            text.append("\n")
        }
        try? text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    static func session(from tale: TaleFile, folder: URL) -> AdventureSession {
        let turns: [Turn] = tale.turns.map { file in
            var turn = Turn(
                id: UUID(uuidString: file.id ?? "") ?? UUID(),
                kind: file.kind == "player" ? .player : .narrator,
                text: file.text,
                plate: file.plate,
                plateFile: file.plateFile
            )
            if let plateFile = file.plateFile {
                let url = folder.appendingPathComponent(plateFile)
                turn.plateData = try? Data(contentsOf: url)
            }
            if turn.plateData == nil, let encoded = tale.plateBase64, file.id == tale.turns.last?.id {
                turn.plateData = Data(base64Encoded: encoded)
            }
            return turn
        }
        var portraitData: Data?
        if let portraitFile = tale.portraitFile {
            portraitData = try? Data(contentsOf: folder.appendingPathComponent(portraitFile))
        }
        if portraitData == nil {
            portraitData = try? Data(contentsOf: folder.appendingPathComponent("plates/portrait.img"))
        }
        return AdventureSession(
            id: tale.id,
            title: tale.title,
            premise: tale.premise,
            voice: tale.voice,
            labels: tale.labels,
            place: tale.place,
            vitals: tale.vitals,
            inventory: tale.inventory,
            threads: tale.threads,
            facts: tale.facts,
            cast: tale.cast,
            places: tale.places,
            visualLock: tale.visualLock,
            pressure: tale.pressure,
            ending: tale.ending,
            ended: tale.ended,
            plateGap: tale.plateGap,
            turns: turns,
            imageResponseId: tale.imageResponseId,
            portraitMark: tale.portraitMark,
            portraitFile: tale.portraitFile ?? (portraitData == nil ? nil : "plates/portrait.img"),
            portraitData: portraitData,
            platePlace: tale.platePlace
        )
    }
}
