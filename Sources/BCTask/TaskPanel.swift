import AppKit

/// Accessory windows have no foreground Edit menu to dispatch key equivalents.
/// Use the window's normal responder chain so Copy preserves the selected range,
/// including in a pinned panel that didn't activate the app.
final class TaskPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, styleMask.contains(.nonactivatingPanel), !isKeyWindow {
            makeKey()
        }
        if event.type == .leftMouseDown, let root = contentView {
            let at = root.convert(event.locationInWindow, from: nil)
            let hit = root.hitTest(at)
            selectionTrace("mouse \(event.clickCount) hit \(String(describing: hit.map { type(of: $0) })) key \(isKeyWindow)")
        }
        if [.leftMouseDragged, .leftMouseUp, .leftMouseDown].contains(event.type) {
            selectionTrace("event \(event.type.rawValue) at \(event.locationInWindow) pointer \(NSEvent.mouseLocation) pressed \(NSEvent.pressedMouseButtons)")
        }
        super.sendEvent(event)
    }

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
        selectionTrace("key \(action) responder \(String(describing: firstResponder.map { type(of: $0) })) range \(String(describing: (firstResponder as? NSTextView)?.selectedRange()))")
        let handled = firstResponder?.tryToPerform(action, with: self) == true
            || super.performKeyEquivalent(with: event)
        selectionTrace("handled \(handled) pasteboard length \(String(describing: NSPasteboard.general.string(forType: .string)?.count))")
        return handled
    }
}

func selectionTrace(_ message: String) {
    if ProcessInfo.processInfo.environment["BCTASK_SELECTION_TRACE"] == "1" {
        FileHandle.standardError.write(Data(("UI trace " + message + "\n").utf8))
    }
}
