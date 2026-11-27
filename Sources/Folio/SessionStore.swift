import Foundation
import Observation

enum ShellScreen: Equatable {
    case library
    case playing
}

protocol Narrator: Sendable {
    func respond(to input: String, session: AdventureSession) async -> AdventureSession
}

@MainActor
@Observable
final class SessionStore {
    var session: AdventureSession
    var draft: String = ""
    var isListening = false
    var promptFocused = false
    var focusTick = 0
    var linkLabel = "sample tale"
    var screen: ShellScreen = .library
    var catalog: [TaleSummary] = []
    var openingAsk = "A place, a trouble, and who has it."
    var libraryError: String?
    var statusNote: String?
    var libraryPath = ""

    private let sample = SampleNarrator()
    private var baseline: AdventureSession?
    private let engine = EngineClient()
    private var pending: Task<Void, Never>?
    private var recall: [String] = []
    private var recallCursor: Int?
    private var recallStash = ""

    init(session: AdventureSession = .mill()) {
        self.session = session
        libraryPath = TaleLibrary.directory().path
        openingAsk = TaleLibrary.openingAsk()
        catalog = TaleLibrary.summaries()
    }

    func refreshLink() async {
        let online = await EngineClient.available()
        linkLabel = linkText(online: online)
    }

    private func linkText(online: Bool) -> String {
        if online {
            return "muse-spark-1.3-contributor"
        }
        if screen == .playing, session.id == "the-mill" {
            return "sample tale"
        }
        return "no engine"
    }

    var armedItemID: String? {
        let q = draft.lowercased()
        return session.inventory.first { q.contains($0.name.lowercased()) }?.id
    }

    func submit() {
        if screen == .library {
            beginTale()
        } else {
            act()
        }
    }

    func showLibrary() {
        if screen == .playing {
            persist()
        }
        pending?.cancel()
        isListening = false
        draft = ""
        libraryError = nil
        statusNote = nil
        catalog = TaleLibrary.summaries()
        screen = .library
        focusTick += 1
        Task { await refreshLink() }
    }

    func openTale(_ id: String) {
        guard !isListening else { return }
        guard let loaded = TaleLibrary.load(id: id) else {
            libraryError = "That tale could not be read."
            return
        }
        session = loaded
        baseline = loaded
        draft = ""
        libraryError = nil
        statusNote = nil
        screen = .playing
        focusTick += 1
        Task { await refreshLink() }
    }

    private func persist() {
        guard session != baseline else { return }
        TaleLibrary.save(session)
        baseline = session
    }

    private func beginTale() {
        let premise = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !premise.isEmpty, !isListening else { return }
        draft = ""
        libraryError = nil
        isListening = true
        pending?.cancel()
        pending = Task {
            do {
                let created = try await EngineClient.create(premise: premise)
                TaleLibrary.save(created)
                guard !Task.isCancelled else { return }
                session = created
                baseline = created
                catalog = TaleLibrary.summaries()
                screen = .playing
                linkLabel = "muse-spark-1.3-contributor"
                isListening = false
                focusTick += 1
            } catch {
                guard !Task.isCancelled else { return }
                draft = premise
                libraryError = (error as? LocalizedError)?.errorDescription
                    ?? "The engine is not running. Start it with withmeta python3 backend/app.py"
                linkLabel = "no engine"
                isListening = false
                focusTick += 1
            }
        }
    }

    private func act() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isListening else { return }
        draft = ""
        recall.append(text)
        recallCursor = nil
        recallStash = ""
        session.turns.append(Turn(kind: .player, text: text))
        isListening = true
        statusNote = nil
        let basis = session
        let taleID = session.id
        pending?.cancel()
        pending = Task {
            let online = await EngineClient.available()
            linkLabel = linkText(online: online)
            let next: AdventureSession
            let note: String?
            if online {
                next = await engine.respond(to: text, session: basis)
                note = nil
            } else if taleID == "the-mill" {
                next = await sample.respond(to: text, session: basis)
                note = nil
            } else {
                next = basis
                note = "The engine is not running. Start it with withmeta python3 backend/app.py"
            }
            guard !Task.isCancelled else { return }
            session = next
            statusNote = note
            persist()
            catalog = TaleLibrary.summaries()
            isListening = false
        }
    }

    func draftExamine(_ item: Item) {
        draft = "examine \(item.name.lowercased())"
        recallCursor = nil
        focusTick += 1
    }

    func recallOlder() {
        guard !recall.isEmpty else { return }
        if let cursor = recallCursor {
            guard cursor > 0 else { return }
            recallCursor = cursor - 1
        } else {
            recallStash = draft
            recallCursor = recall.count - 1
        }
        if let recallCursor {
            draft = recall[recallCursor]
        }
    }

    func recallNewer() {
        guard let cursor = recallCursor else { return }
        if cursor < recall.count - 1 {
            recallCursor = cursor + 1
            draft = recall[cursor + 1]
        } else {
            recallCursor = nil
            draft = recallStash
        }
    }

}
