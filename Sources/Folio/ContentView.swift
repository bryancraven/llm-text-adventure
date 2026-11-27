import AppKit
import SwiftUI

struct ContentView: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(
                title: store.screen == .library ? "Tales" : store.session.title,
                link: store.linkLabel
            )
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if store.screen == .playing, store.session.history.isEmpty {
                        StoryColumn()
                        Composer()
                        Spacer(minLength: 0)
                    } else {
                        if store.screen == .library {
                            LibraryView()
                        } else {
                            StoryColumn()
                        }
                        Composer()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if store.screen == .library {
                    LibraryRail()
                        .frame(width: 308)
                } else {
                    RailView()
                        .frame(width: 308)
                }
            }
        }
        .background(Theme.ink)
        .frame(minWidth: 960, minHeight: 640)
        .background(WindowChrome(title: store.screen == .library ? "Tales" : store.session.title))
        .preferredColorScheme(.dark)
        .task {
            _ = await store.prepareEngine()
            await store.refreshLink()
            store.focusTick += 1
        }
        .onExitCommand {
            if store.screen == .playing {
                store.showLibrary()
            }
        }
    }
}

private struct TitleBar: View {
    @Environment(SessionStore.self) private var store
    var title: String
    var link: String

    var body: some View {
        HStack(spacing: 14) {
            Button {
                store.showLibrary()
            } label: {
                Text("Folio")
                    .font(Theme.chrome(13, weight: .medium))
                    .foregroundStyle(Theme.mist)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("All tales")
            .help("Back to the tales on disk")
            .zIndex(1)
            Rectangle()
                .fill(Theme.line)
                .frame(width: 1, height: 14)
            Text(title)
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.paper)
            Spacer()
            Text(link)
                .font(Theme.mono(11))
                .foregroundStyle(Theme.mist)
                .lineLimit(1)
                .help("Who answers the next line. The API key stays in the local engine.")
        }
        .padding(.leading, 84)
        .padding(.trailing, 18)
        .frame(height: 48)
        .background(DragRegion())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }
}

private struct WindowChrome: NSViewRepresentable {
    var title: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { configure(view, context: context) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView, context: context) }
    }

    private func configure(_ view: NSView, context: Context) {
        guard let window = view.window else { return }
        window.title = title
        window.backgroundColor = Theme.inkNS
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: 960, height: 640)
        window.tabbingMode = .disallowed
        guard !context.coordinator.didSize, let screen = window.screen?.visibleFrame else { return }
        context.coordinator.didSize = true
        let frame = window.frame
        if frame.width > screen.width - 80, frame.height > screen.height - 80 {
            window.setContentSize(NSSize(width: 1180, height: 760))
            window.center()
        }
    }

    final class Coordinator {
        var didSize = false
    }
}

private struct DragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DraggableView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DraggableView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}
