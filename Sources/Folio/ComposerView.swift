import SwiftUI

struct Composer: View {
    @Environment(SessionStore.self) private var store

    private var fieldHeight: CGFloat {
        let lines = max(1, store.draft.count(where: { $0 == "\n" }) + 1)
        return min(110, max(26, CGFloat(lines) * 22))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(">")
                .font(Theme.mono(16))
                .foregroundStyle(store.promptFocused ? Theme.wick : Theme.mist)
                .padding(.top, 2)
                .accessibilityHidden(true)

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
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background(Theme.ink)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(store.promptFocused ? Theme.wick.opacity(0.85) : Theme.line)
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your action")
    }
}
