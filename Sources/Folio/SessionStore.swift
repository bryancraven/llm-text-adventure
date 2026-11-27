import Foundation
import Observation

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

    private let sample = SampleNarrator()
    private let engine = EngineClient()
    private var pending: Task<Void, Never>?
    private var recall: [String] = []
    private var recallCursor: Int?
    private var recallStash = ""

    init(session: AdventureSession = .mill()) {
        self.session = session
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
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isListening else { return }
        draft = ""
        recall.append(text)
        recallCursor = nil
        recallStash = ""
        session.turns.append(Turn(kind: .player, text: text))
        isListening = true
        let basis = session
        pending?.cancel()
        pending = Task {
            let online = await EngineClient.available()
            linkLabel = online ? "muse-spark-1.3-contributor" : "sample tale"
            let next = online
                ? await engine.respond(to: text, session: basis)
                : await sample.respond(to: text, session: basis)
            guard !Task.isCancelled else { return }
            session = next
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
