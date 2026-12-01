import AppKit
import SwiftUI

struct RailView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PortraitPane(data: store.session.portraitData)
                .padding(.horizontal, 20)
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                Button {
                    store.draftLookAround()
                } label: {
                    Text(store.session.place.name)
                        .font(Theme.prose(20))
                        .foregroundStyle(Theme.paper)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .help("Draft look around")
                .accessibilityHint("Drafts look around")
                Text(store.session.place.note)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mist)
                if let card = store.session.places.first(where: {
                    $0.name.compare(store.session.place.name, options: .caseInsensitive) == .orderedSame
                }) {
                    let line = [card.light, card.materials, card.fixed].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !line.isEmpty {
                        Text(line)
                            .font(Theme.chrome(12))
                            .foregroundStyle(Theme.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !store.session.pressure.isEmpty {
                    Text(store.session.pressure)
                        .font(Theme.prose(14))
                        .foregroundStyle(Theme.paper.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 18)
            rule

            VStack(alignment: .leading, spacing: 12) {
                TickMeter(
                    label: store.session.labels.condition,
                    value: store.session.vitals.health,
                    total: store.session.vitals.healthMax,
                    tint: Theme.sage,
                    reduceMotion: reduceMotion
                )
                TickMeter(
                    label: store.session.labels.reserve,
                    value: store.session.vitals.stamina,
                    total: store.session.vitals.staminaMax,
                    tint: Theme.dusk,
                    reduceMotion: reduceMotion
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)

            HStack {
                Text(store.platePace)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.mist)
                Spacer()
                if store.undoSnapshot != nil {
                    Button("step back") {
                        store.undoTurn()
                    }
                    .buttonStyle(.plain)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.wick)
                    .help("Undo the last exchange, including the record")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)

            rule

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    let liveThreads = store.session.threads.filter(\.isLive)
                    let closedThread = store.session.threads.last { $0.status == "done" }
                    if !liveThreads.isEmpty {
                        Text(store.session.labels.threads)
                            .font(Theme.chrome(13))
                            .foregroundStyle(Theme.mist)
                            .padding(.horizontal, 8)
                            .padding(.top, 12)
                            .padding(.bottom, 6)
                        ForEach(liveThreads) { thread in
                            Button {
                                store.draftLook(thread)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(thread.name)
                                            .font(Theme.mono(13))
                                            .foregroundStyle(Theme.command)
                                        Spacer(minLength: 8)
                                        Text(thread.status)
                                            .font(Theme.mono(11))
                                            .foregroundStyle(thread.status == "pressed" ? Theme.wick : Theme.mist)
                                    }
                                    if !thread.stake.isEmpty {
                                        Text(thread.stake)
                                            .font(Theme.chrome(12))
                                            .foregroundStyle(Theme.mist)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Drafts a look into this question")
                        }
                    }
                    if let closedThread {
                        Text("closed  \(closedThread.name)")
                            .font(Theme.mono(11))
                            .foregroundStyle(Theme.mist)
                            .padding(.horizontal, 8)
                            .padding(.top, 6)
                    }
                    Text(store.session.labels.pack)
                        .font(Theme.chrome(13))
                        .foregroundStyle(Theme.mist)
                        .padding(.horizontal, 8)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                    if store.session.inventory.isEmpty {
                        Text(store.session.labels.emptyPack)
                            .font(Theme.chrome(13))
                            .foregroundStyle(Theme.mist)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(store.session.inventory) { item in
                            InventoryRow(
                                item: item,
                                armed: store.armedItemID == item.id
                            ) {
                                store.draftExamine(item)
                            }
                        }
                    }
                    LedgerSection()
                        .padding(.top, 8)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.well)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.line).frame(width: 1)
        }
    }

    private var rule: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(height: 1)
            .padding(.horizontal, 20)
    }
}

private struct PortraitPane: View {
    var data: Data?

    var body: some View {
        PixelFrame {
            Group {
                if let data, let image = Pixelate.image(from: data, across: 64) {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 168)
                        .accessibilityLabel("You")
                } else {
                    Text("you")
                        .font(Theme.mono(12))
                        .foregroundStyle(Theme.mist)
                        .frame(maxWidth: .infinity, minHeight: 96)
                }
            }
            .background(Theme.well)
        }
    }
}

private struct LedgerSection: View {
    @Environment(SessionStore.self) private var store
    @State private var editingLock = false
    @State private var lockDraft = ""
    @State private var editingPersonID: String?
    @State private var nameDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Record")
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.mist)
                .padding(.horizontal, 8)
                .padding(.top, 8)
            lockRow
            ForEach(store.session.facts, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(fact)
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.paper.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("×") { store.strikeFact(fact) }
                        .buttonStyle(.plain)
                        .font(Theme.mono(13))
                        .foregroundStyle(Theme.mist)
                        .accessibilityLabel("Strike \(fact)")
                        .help("Strike this fact")
                }
                .padding(.horizontal, 8)
            }
            ForEach(store.session.cast) { person in
                personRow(person)
            }
            if store.session.ended, !store.session.ending.isEmpty {
                Text(store.session.ending)
                    .font(Theme.prose(13))
                    .foregroundStyle(Theme.wick)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
            }
        }
    }

    private var lockRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(editingLock ? "done" : "look") {
                if editingLock {
                    store.setVisualLock(lockDraft)
                    editingLock = false
                } else {
                    lockDraft = store.session.visualLock
                    editingLock = true
                }
            }
            .buttonStyle(.plain)
            .font(Theme.mono(11))
            .foregroundStyle(Theme.wick)
            .padding(.horizontal, 8)
            .help("The written look of the protagonist")
            if editingLock {
                TextField("face, clothes, build", text: $lockDraft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.paper)
                    .padding(.horizontal, 8)
                    .onSubmit {
                        store.setVisualLock(lockDraft)
                        editingLock = false
                    }
            } else if !store.session.visualLock.isEmpty {
                Text(store.session.visualLock)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mist)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func personRow(_ person: Person) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if editingPersonID == person.id {
                TextField("Name", text: $nameDraft)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(13))
                    .foregroundStyle(Theme.command)
                    .padding(.horizontal, 8)
                    .onSubmit {
                        store.renamePerson(id: person.id, to: nameDraft)
                        editingPersonID = nil
                    }
            } else {
                Button(person.name) {
                    nameDraft = person.name
                    editingPersonID = person.id
                }
                .buttonStyle(.plain)
                .font(Theme.mono(13))
                .foregroundStyle(Theme.command)
                .padding(.horizontal, 8)
                .help("Fix this name")
            }
            if !person.look.isEmpty {
                Text(person.look)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mist)
                    .padding(.horizontal, 8)
            }
        }
    }
}

private struct TickMeter: View {
    var label: String
    var value: Int
    var total: Int
    var tint: Color
    var reduceMotion: Bool

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(value) / Double(total)
    }

    private var fill: Color {
        fraction < 0.3 ? Theme.low : tint
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.mist)
                .lineLimit(1)
                .frame(minWidth: 52, maxWidth: 96, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(0..<16, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(index < filled ? fill : Theme.line)
                        .frame(height: 8)
                }
            }
            Text("\(value)/\(total)")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.paper)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value) of \(total)")
    }

    private var filled: Int {
        Int((fraction * 16).rounded())
    }
}

private struct InventoryRow: View {
    var item: Item
    var armed: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name)
                        .font(Theme.mono(13))
                        .foregroundStyle(Theme.command)
                    Spacer(minLength: 8)
                    if let note = item.note {
                        Text(note)
                            .font(Theme.mono(11))
                            .foregroundStyle(Theme.wick)
                    }
                }
                Text(item.detail)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mist)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover || armed ? Theme.hover : Color.clear)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(armed ? Theme.wick : Color.clear)
                    .frame(width: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hover = inside
            if inside {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .accessibilityHint("Drafts an examine command")
    }
}
