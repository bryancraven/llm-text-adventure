import AppKit
import SwiftUI

struct LibraryView: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if store.catalog.isEmpty {
                    Text("No tales on disk.")
                        .font(Theme.prose(18))
                        .foregroundStyle(Theme.paper)
                        .frame(maxWidth: Theme.measure, alignment: .leading)
                }
                ForEach(store.catalog) { tale in
                    TaleRow(tale: tale) {
                        store.openTale(tale.id)
                    }
                }
                if store.isListening {
                    HStack(spacing: 12) {
                        Text("listening")
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.mist)
                        Rectangle()
                            .fill(Theme.line)
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: Theme.measure, alignment: .leading)
                    .accessibilityLabel("The tale is being made")
                }
                if let libraryError = store.libraryError, !libraryError.isEmpty {
                    Text(libraryError)
                        .font(Theme.prose(16))
                        .foregroundStyle(Theme.mist)
                        .frame(maxWidth: Theme.measure, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct TaleRow: View {
    var tale: TaleSummary
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(">")
                        .font(Theme.mono(14))
                        .foregroundStyle(Theme.wick)
                        .accessibilityHidden(true)
                    Text(tale.title)
                        .font(Theme.mono(15))
                        .foregroundStyle(Theme.command)
                }
                Text(tale.note.isEmpty ? tale.place : "\(tale.place), \(tale.note)")
                    .font(Theme.chrome(13))
                    .foregroundStyle(Theme.mist)
                    .padding(.leading, 26)
                if !tale.lastLine.isEmpty {
                    Text(tale.lastLine)
                        .font(Theme.prose(16))
                        .foregroundStyle(Theme.paper.opacity(0.86))
                        .lineSpacing(3)
                        .lineLimit(3)
                        .padding(.leading, 26)
                        .frame(maxWidth: Theme.measure, alignment: .leading)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover ? Theme.hover : Color.clear)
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
        .accessibilityLabel("Open \(tale.title)")
    }
}

struct LibraryRail: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(store.catalog.isEmpty ? "No tales" : "\(store.catalog.count) \(store.catalog.count == 1 ? "tale" : "tales")")
                .font(Theme.prose(20))
                .foregroundStyle(Theme.paper)
            Text("One line starts another. The engine names the shell, the open questions, and the facts it has to keep.")
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
            Text(store.libraryPath)
                .font(Theme.mono(11))
                .foregroundStyle(Theme.mist)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text("flow.json sets the rules. Each tale folder is the record you can edit.")
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.well)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.line).frame(width: 1)
        }
    }
}
