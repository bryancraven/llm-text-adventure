import AppKit
import SwiftUI

struct RailView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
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
                Text(store.session.place.note)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mist)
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
            .accessibilityElement(children: .combine)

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

            Text(store.platePace)
                .font(Theme.mono(11))
                .foregroundStyle(Theme.mist)
                .padding(.horizontal, 20)
                .padding(.bottom, 14)

            rule

            let liveThreads = store.session.threads.filter(\.isLive)
            if !liveThreads.isEmpty {
                Text(store.session.labels.threads)
                    .font(Theme.chrome(13))
                    .foregroundStyle(Theme.mist)
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 6)
                VStack(alignment: .leading, spacing: 10) {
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
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                rule
            }

            Text(store.session.labels.pack)
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.mist)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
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
