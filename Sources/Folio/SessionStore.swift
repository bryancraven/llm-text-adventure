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
    private var plateTask: Task<Void, Never>?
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
        linkLabel = linkText(online: await prepareEngine())
    }

    /// Start the local engine when it is down. The app never sees the API key.
    func prepareEngine() async -> Bool {
        if await EngineClient.available() {
            return true
        }
        linkLabel = "starting"
        EngineLauncher.start()
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(250))
            EngineClient.forgetProbe()
            if await EngineClient.available() {
                return true
            }
        }
        EngineClient.noteOffline()
        return false
    }

    /// How many actions remain before the next plate. Zero means the next one.
    var actionsUntilPlate: Int {
        if !session.turns.contains(where: \.hasPlate) {
            return 0
        }
        let played = session.turns.filter { $0.kind == .player }.count
        let into = played % 5
        return into == 0 ? 5 : 5 - into
    }

    var platePace: String {
        actionsUntilPlate == 0 ? "picture next" : "picture in \(actionsUntilPlate)"
    }

    var isBusy: Bool {
        isListening || statusNote == "painting" || linkLabel == "starting"
    }

    var beatLabel: String {
        if isListening { return "waiting" }
        if statusNote == "painting" { return "painting" }
        return "now"
    }

    private func linkText(online: Bool) -> String {
        if online {
            return "muse"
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
        plateTask?.cancel()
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
        let turnID = loaded.current?.id
        let prompt = loaded.current?.text ?? loaded.place.name
        let world = [loaded.voice, loaded.place.name, loaded.place.note]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let missingPlate = loaded.current?.hasPlate != true
        Task {
            _ = await prepareEngine()
            guard session.id == loaded.id, missingPlate else { return }
            followPlate(
                PlatePending(
                    imagePrompt: prompt,
                    imageEdit: "",
                    previousId: nil,
                    samePlace: false,
                    world: world
                ),
                on: turnID
            )
        }
    }

    private func persist() {
        guard session != baseline else { return }
        TaleLibrary.save(session)
        baseline = session
    }

    private func beginTale() {
        let premise = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !premise.isEmpty, !isListening else { return }
        libraryError = nil
        pending?.cancel()
        pending = Task {
            guard await prepareEngine() else {
                libraryError = "The engine did not start. Folio looks for withmeta in your login shell."
                linkLabel = "no engine"
                return
            }
            draft = ""
            isListening = true
            do {
                let created = try await EngineClient.create(premise: premise)
                TaleLibrary.save(created.session)
                guard !Task.isCancelled else { return }
                session = created.session
                baseline = created.session
                catalog = TaleLibrary.summaries()
                screen = .playing
                linkLabel = "muse-spark-1.3-contributor"
                isListening = false
                focusTick += 1
                followPlate(created.plate, on: created.session.turns.last?.id)
            } catch {
                guard !Task.isCancelled else { return }
                draft = premise
                libraryError = (error as? LocalizedError)?.errorDescription
                    ?? "The engine did not start. Folio looks for withmeta in your login shell."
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
        plateTask?.cancel()
        let basis = session
        let taleID = session.id
        pending?.cancel()
        pending = Task {
            let online = await prepareEngine()
            linkLabel = linkText(online: online)
            do {
                let next: AdventureSession
                let plate: PlatePending?
                if online {
                    let result = try await engine.perform(action: text, session: basis)
                    next = result.session
                    plate = result.plate
                } else if taleID == "the-mill" {
                    next = await sample.respond(to: text, session: basis)
                    plate = nil
                } else {
                    guard !Task.isCancelled else { return }
                    session = basis
                    statusNote = "The engine did not start. Folio looks for withmeta in your login shell."
                    persist()
                    isListening = false
                    return
                }
                guard !Task.isCancelled else { return }
                let hurt = vitalNote(from: basis.vitals, to: next.vitals, labels: next.labels)
                session = next
                statusNote = plate == nil ? hurt : nil
                persist()
                catalog = TaleLibrary.summaries()
                isListening = false
                followPlate(plate, on: next.turns.last?.id)
            } catch {
                guard !Task.isCancelled else { return }
                EngineClient.noteOffline()
                session = basis
                statusNote = (error as? LocalizedError)?.errorDescription ?? "The engine did not answer."
                linkLabel = linkText(online: false)
                persist()
                isListening = false
            }
        }
    }

    private func followPlate(_ plate: PlatePending?, on turnID: UUID?) {
        guard let plate, let turnID else { return }
        statusNote = "painting"
        plateTask?.cancel()
        plateTask = Task {
            do {
                let painted = try await EngineClient.paint(plate)
                guard !Task.isCancelled else { return }
                guard let index = session.turns.firstIndex(where: { $0.id == turnID }) else { return }
                session.turns[index].plateData = painted.data
                session.turns[index].plate = nil
                session.turns[index].plateFile = nil
                if let responseID = painted.responseID {
                    session.imageResponseId = responseID
                }
                persist()
                if statusNote == "painting" {
                    statusNote = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                if statusNote == "painting" {
                    statusNote = "The picture did not come back."
                }
            }
        }
    }

    func draftLookAround() {
        draft = "look around"
        recallCursor = nil
        focusTick += 1
    }

    private func vitalNote(from before: Vitals, to after: Vitals, labels: ShellLabels) -> String? {
        var parts: [String] = []
        if after.health != before.health {
            let delta = after.health - before.health
            parts.append("\(labels.condition) \(delta > 0 ? "+" : "")\(delta)")
        }
        if after.stamina != before.stamina {
            let delta = after.stamina - before.stamina
            parts.append("\(labels.reserve) \(delta > 0 ? "+" : "")\(delta)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }

    func draftLook(_ thread: StoryThread) {
        draft = "look into \(thread.name.lowercased())"
        recallCursor = nil
        focusTick += 1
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
