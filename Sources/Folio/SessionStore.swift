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
    var undoSnapshot: AdventureSession?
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
        guard session.hasAnyPlate else { return 0 }
        let gap = min(5, max(1, session.plateGap ?? 5))
        return max(0, gap - session.actionsSincePlate)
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
        guard statusNote != "painting" else { return }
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
        guard !isBusy else { return }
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
        let missingPlate = loaded.latestPlate == nil
        let missingPortrait = loaded.portraitData == nil
        undoSnapshot = TaleLibrary.loadUndo(id: loaded.id)
        Task {
            _ = await prepareEngine()
            guard session.id == loaded.id else { return }
            followArt(
                plate: missingPlate
                    ? PlatePending(
                        imagePrompt: prompt,
                        imageEdit: "",
                        previousId: nil,
                        samePlace: false,
                        world: world,
                        taleId: loaded.id,
                        visualLock: loaded.visualLock,
                        placeName: loaded.place.name,
                        platePlace: loaded.platePlace
                    )
                    : nil,
                on: turnID,
                portrait: missingPortrait ? portraitRequest(for: loaded) : nil
            )
        }
    }

    func undoTurn() {
        guard let previous = undoSnapshot, screen == .playing, !isBusy else { return }
        session = previous
        session.plateAnchorID = nil
        undoSnapshot = nil
        TaleLibrary.clearUndo(id: session.id)
        statusNote = nil
        persist()
        focusTick += 1
    }

    func strikeFact(_ fact: String) {
        session.facts.removeAll { $0 == fact }
        persist()
    }

    func renamePerson(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = session.cast.firstIndex(where: { $0.id == id }) else { return }
        session.cast[index].name = trimmed
        persist()
    }

    func setVisualLock(_ text: String) {
        session.visualLock = text.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }

    private func portraitRequest(for session: AdventureSession) -> PortraitPending {
        let names = session.inventory.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
        let condition = "\(session.labels.condition) \(session.vitals.health)/\(session.vitals.healthMax). \(session.labels.reserve) \(session.vitals.stamina)/\(session.vitals.staminaMax). At \(session.place.name). Carrying \(names.isEmpty ? "nothing" : names)."
        let world = [session.voice, session.place.name, session.place.note]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return PortraitPending(
            taleId: session.id,
            visualLock: session.visualLock,
            world: world,
            condition: condition,
            mark: session.portraitMark
        )
    }

    private func persist() {
        guard session != baseline else { return }
        TaleLibrary.save(session)
        baseline = session
    }

    private func beginTale() {
        let premise = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !premise.isEmpty, !isBusy else { return }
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
                undoSnapshot = nil
                followArt(plate: created.plate, on: created.session.turns.last?.id, portrait: created.portrait)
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
        guard !text.isEmpty, !isBusy, !session.ended else { return }
        draft = ""
        recall.append(text)
        recallCursor = nil
        recallStash = ""
        let snapshot = session
        session.turns.append(Turn(kind: .player, text: text))
        isListening = true
        statusNote = nil
        let basis = session
        let taleID = session.id
        pending?.cancel()
        pending = Task {
            let online = await prepareEngine()
            linkLabel = linkText(online: online)
            do {
                let next: AdventureSession
                let plate: PlatePending?
                let portrait: PortraitPending?
                if online {
                    let result = try await engine.perform(action: text, session: basis)
                    next = result.session
                    plate = result.plate
                    portrait = result.portrait
                } else if taleID == "the-mill" {
                    next = await sample.respond(to: text, session: basis)
                    plate = nil
                    portrait = nil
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
                var merged = next
                let struck = Set(basis.facts).subtracting(session.facts)
                merged.facts.removeAll { struck.contains($0) }
                for person in session.cast {
                    guard let before = basis.cast.first(where: { $0.id == person.id }),
                          person.name != before.name,
                          let index = merged.cast.firstIndex(where: { $0.id == person.id })
                    else { continue }
                    merged.cast[index].name = person.name
                }
                if session.visualLock != basis.visualLock {
                    merged.visualLock = session.visualLock
                }
                undoSnapshot = snapshot
                TaleLibrary.saveUndo(snapshot)
                session = merged
                statusNote = plate == nil && portrait == nil ? hurt : nil
                persist()
                catalog = TaleLibrary.summaries()
                isListening = false
                followArt(plate: plate, on: next.turns.last?.id, portrait: portrait)
            } catch {
                session = snapshot
                if draft.isEmpty {
                    draft = text
                }
                isListening = false
                if Task.isCancelled {
                    persist()
                    return
                }
                EngineClient.noteOffline()
                statusNote = (error as? LocalizedError)?.errorDescription ?? "The engine did not answer."
                linkLabel = linkText(online: false)
                persist()
            }
        }
    }

    private func followArt(plate: PlatePending?, on turnID: UUID?, portrait: PortraitPending?) {
        guard plate != nil || portrait != nil else { return }
        let taleID = session.id
        statusNote = "painting"
        if plate != nil, let turnID {
            session.plateAnchorID = turnID
        }
        plateTask = Task {
            var sceneFailed = false
            var portraitFailed = false
            if let plate, let turnID {
                do {
                    let painted = try await EngineClient.paint(plate)
                    guard !Task.isCancelled, session.id == taleID else { return }
                    if let index = session.turns.firstIndex(where: { $0.id == turnID }) {
                        session.turns[index].plateData = painted.data
                        session.turns[index].plate = nil
                        session.turns[index].plateFile = "plates/\(turnID.uuidString).img"
                        session.platePlace = session.place.name
                        if let responseID = painted.responseID {
                            session.imageResponseId = responseID
                        }
                        if session.plateAnchorID == turnID {
                            session.plateAnchorID = nil
                        }
                        persist()
                    }
                } catch {
                    guard !Task.isCancelled, session.id == taleID else { return }
                    if session.plateAnchorID == turnID {
                        session.plateAnchorID = nil
                    }
                    sceneFailed = true
                }
            }
            if let portrait {
                do {
                    let painted = try await EngineClient.portray(portrait)
                    guard !Task.isCancelled, session.id == portrait.taleId else { return }
                    session.portraitData = painted.data
                    session.portraitFile = "plates/portrait.img"
                    session.portraitMark = portrait.mark.isEmpty ? painted.mark : portrait.mark
                    persist()
                } catch {
                    guard !Task.isCancelled else { return }
                    portraitFailed = true
                }
            }
            if statusNote == "painting" {
                if sceneFailed {
                    statusNote = "The picture did not come back."
                } else if portraitFailed {
                    statusNote = "The portrait did not come back."
                } else {
                    statusNote = nil
                }
            }
        }
    }

    func draftLookAround() {
        guard !session.ended else { return }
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
        guard !session.ended else { return }
        draft = "look into \(thread.name.lowercased())"
        recallCursor = nil
        focusTick += 1
    }

    func draftExamine(_ item: Item) {
        guard !session.ended else { return }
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
