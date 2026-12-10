import AppKit

/// Accessory windows have no foreground Edit menu to dispatch key equivalents.
/// Use the window's normal responder chain so Copy preserves the selected range,
/// including in a pinned panel that didn't activate the app.
final class TaskPanel: NSPanel {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard modifiers == .command else { return super.performKeyEquivalent(with: event) }

        let action: Selector
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "x": action = #selector(NSText.cut(_:))
        case "a": action = #selector(NSResponder.selectAll(_:))
        default: return super.performKeyEquivalent(with: event)
        }
        return firstResponder?.tryToPerform(action, with: self) == true
            || super.performKeyEquivalent(with: event)
    }
}
