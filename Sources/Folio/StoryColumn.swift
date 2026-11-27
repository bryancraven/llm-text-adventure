import SwiftUI

struct StoryColumn: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beatContentHeight: CGFloat = 360

    var body: some View {
        if store.session.history.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                NowMarker(label: store.beatLabel)
                BeatBody(turn: store.session.current)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            storySplit
        }
    }

    private var storySplit: some View {
        GeometryReader { geo in
            let marker: CGFloat = 36
            let maxBeat = min(560, geo.size.height * 0.68)
            let beat = min(max(beatContentHeight, 72), maxBeat)
            let history = max(88, geo.size.height - beat - marker)

            VStack(spacing: 0) {
                HistoryList(turns: store.session.history, viewport: history)
                    .frame(height: history)

                NowMarker(label: store.beatLabel)

                ScrollView {
                    BeatBody(turn: store.session.current)
                        .background {
                            GeometryReader { inner in
                                Color.clear.preference(key: BeatHeightKey.self, value: inner.size.height)
                            }
                        }
                }
                .scrollDisabled(beatContentHeight <= maxBeat + 1)
                .frame(height: beat)
            }
            .onPreferenceChange(BeatHeightKey.self) { height in
                guard height > 1, abs(height - beatContentHeight) > 1 else { return }
                beatContentHeight = height
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: beat)
        }
    }
}

private struct BeatHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct HistoryList: View {
    var turns: [Turn]
    var viewport: CGFloat

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Spacer(minLength: 0)
                    ForEach(turns) { turn in
                        HistoryTurn(turn: turn)
                            .id(turn.id)
                    }
                    Color.clear
                        .frame(height: 4)
                        .id("history-end")
                }
                .padding(.horizontal, 36)
                .padding(.top, 22)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, minHeight: viewport, alignment: .bottomLeading)
            }
            .defaultScrollAnchor(.bottom)
            .onAppear { scrollToEnd(proxy) }
            .onChange(of: turns.last?.id) { scrollToEnd(proxy) }
            .onChange(of: viewport) { scrollToEnd(proxy) }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            proxy.scrollTo("history-end", anchor: .bottom)
        }
    }
}

private struct HistoryTurn: View {
    var turn: Turn

    var body: some View {
        Group {
            if turn.kind == .player {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(">")
                        .font(Theme.mono(14))
                        .foregroundStyle(Theme.wick)
                        .accessibilityHidden(true)
                    Text(turn.text)
                        .font(Theme.mono(14))
                        .foregroundStyle(Theme.command)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("You said: \(turn.text)")
            } else {
                Text(turn.text)
                    .font(Theme.prose(16))
                    .foregroundStyle(Theme.paper.opacity(0.86))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Tale: \(turn.text)")
            }
        }
        .frame(maxWidth: Theme.measure, alignment: .leading)
    }
}

struct StatusSpinner: View {
    var active: Bool
    var size: CGFloat = 14
    var resting: Color = Theme.mist
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let frames = Array("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏")

    var body: some View {
        Group {
            if active, !reduceMotion {
                TimelineView(.animation(minimumInterval: 0.09)) { timeline in
                    let tick = Int(timeline.date.timeIntervalSinceReferenceDate / 0.09)
                    Text(String(frames[tick % frames.count]))
                }
            } else if active {
                Text("…")
            } else {
                Text(">")
            }
        }
        .font(Theme.mono(size))
        .foregroundStyle(active ? Theme.wick : resting)
        .frame(width: size + 4, alignment: .leading)
        .accessibilityHidden(true)
    }
}

struct StatusLine: View {
    var label: String
    var horizontalPadding: CGFloat = 36

    private var spinning: Bool { label != "now" }

    var body: some View {
        HStack(spacing: 8) {
            if spinning {
                StatusSpinner(active: true, size: 13)
            }
            Text(label)
                .font(Theme.mono(12))
                .foregroundStyle(spinning ? Theme.mist : Theme.wick)
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
        .padding(.horizontal, horizontalPadding)
        .frame(height: 36)
        .accessibilityLabel(spinning ? label : "Now")
    }
}

private struct NowMarker: View {
    var label: String

    var body: some View {
        StatusLine(label: label)
    }
}

private struct BeatBody: View {
    var turn: Turn?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let turn, turn.hasPlate {
                PlateView(name: turn.plate, data: turn.plateData)
            }
            if let turn {
                Text(turn.text)
                    .font(Theme.prose(18))
                    .foregroundStyle(Theme.paper)
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: Theme.measure, alignment: .leading)
                    .accessibilityLabel("Now: \(turn.text)")
            } else {
                Text("The page is blank.")
                    .font(Theme.prose(18))
                    .foregroundStyle(Theme.mist)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 4)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PlateView: View {
    var name: String?
    var data: Data?

    private var image: NSImage? {
        if let data, let image = NSImage(data: data) {
            return image
        }
        if let name {
            return PlateLoader.image(named: name)
        }
        return nil
    }

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: 480)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .stroke(Theme.line, lineWidth: 1)
                }
                .accessibilityLabel("Scene")
        }
    }
}
