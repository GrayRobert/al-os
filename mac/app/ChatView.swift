import Cocoa

// The chat pane: transcript plus one input line. Input is enabled when the engine says READY and
// held while a browse is open.
final class ChatView: NSObject, NSTextFieldDelegate {
    let scrollView = NSScrollView()
    let transcript = NSTextView()
    let input = NSTextField()
    var onSend: ((String) -> Void)?

    override init() {
        super.init()
        scrollView.documentView = transcript
        scrollView.hasVerticalScroller = true
        transcript.isEditable = false
        transcript.textContainerInset = NSSize(width: 8, height: 8)
        transcript.font = .systemFont(ofSize: 13)
        input.placeholderString = "Talk to Alice..."
        input.isEnabled = false
        input.delegate = self
    }

    func controlTextDidEndEditing(_ note: Notification) {
        let text = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input.stringValue = ""
        append(text, role: .user)
        onSend?(text)
    }

    enum Role { case user, alice, system, status }

    func append(_ text: String, role: Role) {
        let attrs: [NSAttributedString.Key: Any]
        switch role {
        case .user:
            attrs = [.font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
        case .alice:
            attrs = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
        case .system:
            attrs = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]
        case .status:
            attrs = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.tertiaryLabelColor]
        }
        let prefix: String
        switch role {
        case .user: prefix = "you: "
        case .alice: prefix = "alice: "
        default: prefix = ""
        }
        transcript.textStorage?.append(NSAttributedString(string: prefix + text + "\n", attributes: attrs))
        transcript.scrollToEndOfDocument(nil)
    }

    func setReady(_ ready: Bool) { input.isEnabled = ready }
}
