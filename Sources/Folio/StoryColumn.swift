import SwiftUI

struct StoryColumn: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TranscriptList(
                turns: store.session.turns,
                latestNarratorID: store.session.current?.id,
                status: store.beatLabel
            )
            if let plate = store.session.latestPlate {
                FloatingPlate(turn: plate)
                    .padding(.top, 18)
                    .padding(.trailing, 22)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TranscriptList: View {
    var turns: [Turn]
    var latestNarratorID: UUID?
    var status: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if turns.isEmpty {
                            Text("The page is blank.")
                                .font(Theme.prose(18))
                                .foregroundStyle(Theme.mist)
                        }
                        ForEach(turns) { turn in
                            TranscriptTurn(turn: turn, prominent: turn.id == latestNarratorID)
                                .id(turn.id)
                        }
                        if status != "now" {
                            StatusLine(label: status, horizontalPadding: 0)
                                .id("status")
                        }
                        Color.clear.frame(height: 8).id("transcript-end")
                    }
                    .padding(.horizontal, 36)
                    .padding(.top, 200)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .bottomLeading)
                }
                .defaultScrollAnchor(.bottom)
                .onAppear { scrollToEnd(proxy) }
                .onChange(of: turns.last?.id) { scrollToEnd(proxy, animated: !reduceMotion) }
                .onChange(of: status) { scrollToEnd(proxy, animated: !reduceMotion) }
            }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool = false) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.28)) {
                    proxy.scrollTo("transcript-end", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("transcript-end", anchor: .bottom)
            }
        }
    }
}

private struct TranscriptTurn: View {
    var turn: Turn
    var prominent: Bool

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
                    .font(Theme.prose(prominent ? 18 : 16))
                    .foregroundStyle(prominent ? Theme.paper : Theme.paper.opacity(0.78))
                    .lineSpacing(prominent ? 6 : 4)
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

private struct FloatingPlate: View {
    var turn: Turn

    var body: some View {
        PlateView(name: turn.plate, data: turn.plateData)
            .frame(width: 300)
            .padding(8)
            .background(Theme.well)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.55), radius: 22, y: 12)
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
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .stroke(Theme.line, lineWidth: 1)
                }
                .accessibilityLabel("Scene")
        }
    }
}
