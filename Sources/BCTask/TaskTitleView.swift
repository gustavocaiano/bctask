import AppKit
import SwiftUI

/// A read-only native text view owns mouse tracking from the first press,
/// including when a title wraps or the task was not previously focused.
struct TaskTitleView: NSViewRepresentable {
    let title: String
    let size: CGFloat
    var weight: NSFont.Weight = .medium
    var lineLimit: Int = 0
    var onFocus: (() -> Void)? = nil

    final class TitleTextView: NSTextView {
        var onFocus: (() -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            selectionTrace("title down \(event.clickCount), range \(selectedRange())")
            super.mouseDown(with: event)
            onFocus?()
            selectionTrace("title up \(event.clickCount), range \(selectedRange()), first \(window?.firstResponder === self)")
        }
    }

    func makeNSView(context: Context) -> TitleTextView {
        let view = TitleTextView(frame: .zero)
        view.drawsBackground = false
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textColor = .labelColor
        return view
    }

    func updateNSView(_ view: TitleTextView, context: Context) {
        view.onFocus = onFocus
        if view.string != title { view.string = title }
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        if view.font != font { view.font = font }
        view.textContainer?.maximumNumberOfLines = lineLimit
        view.textContainer?.lineBreakMode = lineLimit == 0 ? .byWordWrapping : .byTruncatingTail
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TitleTextView, context: Context) -> CGSize? {
        guard let container = nsView.textContainer, let layout = nsView.layoutManager,
              let font = nsView.font else { return nil }
        let idealWidth = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        let width = max(1, min(proposal.width ?? idealWidth, idealWidth))
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }
}
