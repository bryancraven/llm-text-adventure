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
    var libraryPath = ""

    private let sample = SampleNarrator()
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
        linkLabel = await EngineClient.available()
            ? "muse-spark-1.3-contributor"
            : "sample tale"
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
            TaleLibrary.save(session)
        }
        pending?.cancel()
        isListening = false
        draft = ""
        libraryError = nil
        catalog = TaleLibrary.summaries()
        screen = .library
        focusTick += 1
    }

    func openTale(_ id: String) {
        guard let loaded = TaleLibrary.load(id: id) else {
            libraryError = "That tale could not be read."
            return
        }
        session = loaded
        draft = ""
        libraryError = nil
        screen = .playing
        focusTick += 1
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
                catalog = TaleLibrary.summaries()
                screen = .playing
                linkLabel = "muse-spark-1.3-contributor"
                isListening = false
                focusTick += 1
            } catch {
                guard !Task.isCancelled else { return }
                libraryError = (error as? LocalizedError)?.errorDescription ?? "The engine did not answer."
                linkLabel = "sample tale"
                isListening = false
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
        let basis = session
        let taleID = session.id
        pending?.cancel()
        pending = Task {
            let online = await EngineClient.available()
            linkLabel = online ? "muse-spark-1.3-contributor" : "sample tale"
            let next: AdventureSession
            if online {
                next = await engine.respond(to: text, session: basis)
            } else if taleID == "the-mill" {
                next = await sample.respond(to: text, session: basis)
            } else {
                var offline = basis
                offline.turns.append(
                    Turn(
                        kind: .narrator,
                        text: "The engine is not running. Start it with withmeta python3 backend/app.py"
                    )
                )
                next = offline
            }
            guard !Task.isCancelled else { return }
            session = next
            TaleLibrary.save(session)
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

    func restart() {
        pending?.cancel()
        pending = nil
        session = .mill()
        draft = ""
        isListening = false
        recall.removeAll()
        recallCursor = nil
        recallStash = ""
        focusTick += 1
        Task { await refreshLink() }
    }
}
