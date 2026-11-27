import AppKit
import SwiftUI

struct PromptField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var focusTick: Int
    var onSubmit: () -> Void
    var onRecallOlder: () -> Void
    var onRecallNewer: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.backgroundColor = .clear
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        scroll.contentView.drawsBackground = false
        scroll.focusRingType = .none

        let textView = PromptTextView()
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.allowsUndo = true
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        if #available(macOS 15.2, *) {
            textView.writingToolsBehavior = .none
        }
        textView.focusRingType = .none
        textView.isEditable = true
        textView.isSelectable = true
        textView.font = Self.font
        textView.textColor = Theme.commandNS
        textView.insertionPointColor = Theme.wickNS
        textView.selectedTextAttributes = [
            .backgroundColor: Theme.wickNS.withAlphaComponent(0.35),
            .foregroundColor: Theme.commandNS
        ]
        textView.typingAttributes = Self.typingAttributes
        textView.textContainerInset = NSSize(width: 0, height: 1)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.callbacks = context.coordinator

        scroll.documentView = textView
        context.coordinator.textView = textView
        DispatchQueue.main.async {
            scroll.window?.makeFirstResponder(textView)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scroll.documentView as? PromptTextView else { return }
        if textView.string != text {
            let selected = textView.selectedRange()
            textView.textStorage?.setAttributedString(
                NSAttributedString(string: text, attributes: Self.typingAttributes)
            )
            let length = (text as NSString).length
            if selected.location <= length, text.count >= textView.string.count {
                textView.setSelectedRange(NSRange(location: length, length: 0))
            } else {
                textView.setSelectedRange(NSRange(location: min(selected.location, length), length: 0))
            }
        }
        if context.coordinator.lastFocusTick != focusTick {
            context.coordinator.lastFocusTick = focusTick
            scroll.window?.makeFirstResponder(textView)
        }
    }

    static let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)

    static var typingAttributes: [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: Theme.commandNS
        ]
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, PromptCallbacks {
        var parent: PromptField
        weak var textView: NSTextView?
        var lastFocusTick: Int

        init(_ parent: PromptField) {
            self.parent = parent
            self.lastFocusTick = parent.focusTick
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            if parent.text != view.string {
                parent.text = view.string
            }
        }

        func promptDidSubmit() {
            parent.onSubmit()
        }

        func promptRecallOlder() {
            parent.onRecallOlder()
        }

        func promptRecallNewer() {
            parent.onRecallNewer()
        }

        func promptFocusChanged(_ focused: Bool) {
            parent.isFocused = focused
        }
    }
}

@MainActor
protocol PromptCallbacks: AnyObject {
    func promptDidSubmit()
    func promptRecallOlder()
    func promptRecallNewer()
    func promptFocusChanged(_ focused: Bool)
}

final class PromptTextView: NSTextView {
    weak var callbacks: PromptCallbacks?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { MainActor.assumeIsolated { callbacks?.promptFocusChanged(true) } }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { MainActor.assumeIsolated { callbacks?.promptFocusChanged(false) } }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        let bare = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        if bare, event.keyCode == 126, selectedRange().location == 0 {
            MainActor.assumeIsolated { callbacks?.promptRecallOlder() }
            return
        }
        if bare, event.keyCode == 125, selectedRange().location == (string as NSString).length {
            MainActor.assumeIsolated { callbacks?.promptRecallNewer() }
            return
        }
        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        if selector == #selector(insertNewline(_:)) {
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                insertText("\n", replacementRange: selectedRange())
            } else {
                MainActor.assumeIsolated { callbacks?.promptDidSubmit() }
            }
            return
        }
        super.doCommand(by: selector)
    }
}
