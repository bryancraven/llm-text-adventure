import Foundation

/// Talks to the local engine. This process never reads MODEL_API_KEY.
struct EngineClient: Narrator {
    static let root = URL(string: "http://127.0.0.1:8787")!

    private static let healthSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 0.6
        return URLSession(configuration: config)
    }()

    private static let actSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config)
    }()

    static func available() async -> Bool {
        var request = URLRequest(url: root.appendingPathComponent("health"))
        request.httpMethod = "GET"
        do {
            let (_, response) = try await healthSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return http.statusCode == 200
        } catch {
            return false
        }
    }

    func respond(to input: String, session: AdventureSession) async -> AdventureSession {
        do {
            let reply = try await Self.act(input, session: session)
            return Self.apply(reply, to: session)
        } catch let error as EngineFailure {
            return Self.note(error.message, on: session)
        } catch {
            return Self.note("The engine did not answer.", on: session)
        }
    }

    private static func act(_ action: String, session: AdventureSession) async throws -> EngineReply {
        var request = URLRequest(url: root.appendingPathComponent("act"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(ActBody(action: action, session: session))
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await actSession.data(for: request)
        } catch {
            throw EngineFailure("The engine is not reachable.")
        }
        guard let http = response as? HTTPURLResponse else {
            throw EngineFailure("The engine did not answer.")
        }
        if http.statusCode != 200 {
            let message = (try? JSONDecoder().decode(EngineErrorBody.self, from: data))?.error
            throw EngineFailure(message ?? "The engine did not answer.")
        }
        do {
            return try JSONDecoder().decode(EngineReply.self, from: data)
        } catch {
            throw EngineFailure("The engine sent a reply Folio could not read.")
        }
    }

    private static func apply(_ reply: EngineReply, to session: AdventureSession) -> AdventureSession {
        var session = session
        let previous = session.current
        let samePlace = reply.place.name == session.place.name
        session.place = reply.place
        session.vitals = reply.vitals.clamped()
        if !reply.inventory.isEmpty {
            session.inventory = reply.inventory
        }
        if let imageResponseId = reply.imageResponseId {
            session.imageResponseId = imageResponseId
        }
        if let threads = reply.threads {
            session.threads = threads
        }
        if let facts = reply.facts {
            session.facts = facts
        }
        if let cast = reply.cast {
            session.cast = cast
        }
        if let pressure = reply.pressure, !pressure.isEmpty {
            session.pressure = pressure
        }
        var turn = Turn(kind: .narrator, text: reply.narration)
        if let encoded = reply.plateBase64, let plate = Data(base64Encoded: encoded), !plate.isEmpty {
            turn.plateData = plate
        } else if samePlace {
            turn.plate = previous?.plate
            turn.plateFile = previous?.plateFile
            turn.plateData = previous?.plateData
        }
        session.turns.append(turn)
        return session
    }

    private static func note(_ message: String, on session: AdventureSession) -> AdventureSession {
        var session = session
        let previous = session.current
        var turn = Turn(kind: .narrator, text: message)
        turn.plate = previous?.plate
        turn.plateFile = previous?.plateFile
        turn.plateData = previous?.plateData
        session.turns.append(turn)
        return session
    }

    static func create(premise: String) async throws -> AdventureSession {
        var request = URLRequest(url: root.appendingPathComponent("tales"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PremiseBody(premise: premise))
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await actSession.data(for: request)
        } catch {
            throw EngineFailure("The engine is not reachable. Start it with withmeta python3 backend/app.py")
        }
        guard let http = response as? HTTPURLResponse else {
            throw EngineFailure("The engine did not answer.")
        }
        if http.statusCode != 200 {
            let message = (try? JSONDecoder().decode(EngineErrorBody.self, from: data))?.error
            throw EngineFailure(message ?? "The engine did not answer.")
        }
        let tale = try JSONDecoder().decode(TaleFile.self, from: data)
        return TaleLibrary.session(from: tale, folder: TaleLibrary.directory().appendingPathComponent(tale.id, isDirectory: true))
    }
}

struct EngineFailure: Error, LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct EngineErrorBody: Decodable {
    var error: String
}

private struct EngineReply: Decodable {
    var narration: String
    var place: Place
    var vitals: Vitals
    var inventory: [Item]
    var threads: [StoryThread]?
    var facts: [String]?
    var cast: [Person]?
    var pressure: String?
    var plateBase64: String?
    var imageResponseId: String?

    enum CodingKeys: String, CodingKey {
        case narration, place, vitals, inventory, threads, facts, cast, pressure
        case plateBase64 = "plate_base64"
        case imageResponseId = "image_response_id"
    }
}

private struct ActBody: Encodable {
    var action: String
    var title: String
    var place: Place
    var vitals: WireVitals
    var inventory: [Item]
    var turns: [WireTurn]
    var imageResponseId: String?
    var id: String
    var premise: String
    var voice: String
    var labels: ShellLabels
    var threads: [StoryThread]
    var facts: [String]
    var cast: [Person]
    var pressure: String

    init(action: String, session: AdventureSession) {
        self.action = action
        id = session.id
        title = session.title
        premise = session.premise
        voice = session.voice
        labels = session.labels
        place = session.place
        vitals = WireVitals(session.vitals)
        inventory = session.inventory
        threads = session.threads
        facts = session.facts
        cast = session.cast
        pressure = session.pressure
        turns = session.turns.suffix(32).map { WireTurn(kind: $0.kind == .player ? "player" : "narrator", text: $0.text) }
        imageResponseId = session.imageResponseId
    }

    enum CodingKeys: String, CodingKey {
        case action, id, title, premise, voice, labels, place, vitals, inventory, threads, facts, cast, pressure, turns
        case imageResponseId = "image_response_id"
    }
}

private struct PremiseBody: Encodable {
    var premise: String
}

private struct WireVitals: Encodable {
    var health: Int
    var healthMax: Int
    var stamina: Int
    var staminaMax: Int

    init(_ vitals: Vitals) {
        health = vitals.health
        healthMax = vitals.healthMax
        stamina = vitals.stamina
        staminaMax = vitals.staminaMax
    }

    enum CodingKeys: String, CodingKey {
        case health
        case healthMax = "health_max"
        case stamina
        case staminaMax = "stamina_max"
    }
}

private struct WireTurn: Encodable {
    var kind: String
    var text: String
}
