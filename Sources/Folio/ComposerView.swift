import SwiftUI

struct Composer: View {
    @Environment(SessionStore.self) private var store

    private var fieldHeight: CGFloat {
        let lines = max(1, store.draft.count(where: { $0 == "\n" }) + 1)
        return min(110, max(26, CGFloat(lines) * 22))
    }

    private var showsNote: Bool {
        guard let note = store.statusNote else { return false }
        return !note.isEmpty && !store.isListening
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsNote, let note = store.statusNote {
                Text(note)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.mist)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
                    .padding(.top, 10)
            }
            prompt
        }
        .background(Theme.ink)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(store.promptFocused ? Theme.wick.opacity(0.85) : Theme.line)
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(store.screen == .library ? "New tale" : "Your action")
    }

    private var prompt: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusSpinner(
                active: store.isBusy,
                size: 16,
                resting: store.promptFocused || store.isBusy ? Theme.wick : Theme.mist
            )
            .padding(.top, 1)
            if store.isBusy {
                Text(store.isListening ? "waiting" : "painting")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.mist)
                    .padding(.top, 4)
            }

            ZStack(alignment: .topLeading) {
                if store.draft.isEmpty {
                    Text(store.screen == .library ? store.openingAsk : store.session.labels.prompt)
                        .font(Theme.mono(15))
                        .foregroundStyle(Theme.mist.opacity(0.75))
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                PromptField(
                    text: Bindable(store).draft,
                    isFocused: Bindable(store).promptFocused,
                    focusTick: store.focusTick,
                    onSubmit: { store.submit() },
                    onRecallOlder: { store.recallOlder() },
                    onRecallNewer: { store.recallNewer() }
                )
                .frame(height: fieldHeight)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, showsNote ? 8 : 14)
        .padding(.bottom, 16)
    }
}
