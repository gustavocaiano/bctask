import AppKit
import SwiftUI
import BCTaskCore

enum BCTaskTheme {
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let surfaceRaised = Color(nsColor: .controlBackgroundColor)
    static let surfaceHover = Color.primary.opacity(0.08)

    static let accent = Color.accentColor
    static let danger = Color(nsColor: .systemRed)

    static let textPrimary = Color(nsColor: .labelColor)
    static let textSecondary = Color(nsColor: .secondaryLabelColor)
    static let textTertiary = Color(nsColor: .secondaryLabelColor)
    static let hairline = Color(nsColor: .separatorColor)
    static let hairlineStrong = Color.primary.opacity(0.22)

    static func statusColor(_ status: TaskStatus) -> Color {
        switch status {
        case .todo: textSecondary
        case .doing: Color(nsColor: .systemIndigo)
        case .done: Color(nsColor: .systemGreen)
        }
    }
}

extension TaskStatus {
    var displayName: String {
        switch self {
        case .todo: "Todo"
        case .doing: "Doing"
        case .done: "Done"
        }
    }

    var symbolName: String {
        switch self {
        case .todo: "circle"
        case .doing: "arrow.forward.circle"
        case .done: "checkmark.circle"
        }
    }

    var selectedSymbolName: String {
        switch self {
        case .todo: "circle.fill"
        case .doing: "arrow.forward.circle.fill"
        case .done: "checkmark.circle.fill"
        }
    }
}

struct BCTaskBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if reduceTransparency || contrast == .increased {
                BCTaskTheme.canvas
            } else {
                WindowBackdrop()
                LinearGradient(
                    colors: [.cyan.opacity(0.19), .clear, .indigo.opacity(0.16)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WindowBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A separate background keeps the material out of text and control hit testing.
struct ControlGlass: View {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    var body: some View {
        Group {
            if reduceTransparency || contrast == .increased {
                shape.fill(BCTaskTheme.surfaceRaised)
                    .overlay { shape.strokeBorder(BCTaskTheme.hairlineStrong) }
            } else {
                translucentSurface
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var translucentSurface: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            frostedSurface
        }
        #else
        frostedSurface
        #endif
    }

    private var frostedSurface: some View {
        shape.fill(.regularMaterial)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.5), BCTaskTheme.hairline],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            }
            .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
    }
}

struct TaskCardSurface: View {
    var isFocused = false
    var isHovering = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape.fill(BCTaskTheme.surfaceRaised.opacity(reduceTransparency || contrast == .increased ? 1 : 0.62))
            .overlay {
                shape.fill(isFocused ? BCTaskTheme.accent.opacity(0.09) : .clear)
            }
            .overlay {
                shape.strokeBorder(isFocused ? BCTaskTheme.accent : BCTaskTheme.hairline,
                                   lineWidth: isFocused ? 1.5 : 1)
            }
            .shadow(color: .black.opacity(isHovering ? 0.11 : 0.045), radius: isHovering ? 5 : 2, y: 1)
            .accessibilityHidden(true)
    }
}

struct BCTaskButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case quiet
    }

    let kind: Kind
    var compact = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, compact ? 11 : 14)
            .frame(minHeight: 40)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isFocused ? BCTaskTheme.accent : borderColor, lineWidth: isFocused ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.12),
                value: configuration.isPressed
            )
    }

    private var foregroundColor: Color {
        kind == .primary ? Color(nsColor: .alternateSelectedControlTextColor) : BCTaskTheme.textPrimary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        switch kind {
        case .primary:
            return BCTaskTheme.accent.opacity(isPressed ? 0.82 : 1)
        case .secondary:
            return isPressed ? BCTaskTheme.surfaceHover : BCTaskTheme.surfaceRaised
        case .quiet:
            return isPressed ? BCTaskTheme.surfaceHover : .clear
        }
    }

    private var borderColor: Color {
        switch kind {
        case .primary: BCTaskTheme.accent.opacity(0.36)
        case .secondary: BCTaskTheme.hairlineStrong
        case .quiet: .clear
        }
    }
}

struct BCTaskIconButtonStyle: ButtonStyle {
    var isActive = false

    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isActive ? BCTaskTheme.accent : BCTaskTheme.textSecondary)
            .frame(width: 40, height: 40)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? BCTaskTheme.surfaceHover
                            : (isActive ? BCTaskTheme.accent.opacity(0.11) : .clear)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isFocused
                            ? BCTaskTheme.accent
                            : (isActive ? BCTaskTheme.accent.opacity(0.20) : .clear),
                        lineWidth: isFocused ? 2 : 1
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.12),
                value: configuration.isPressed
            )
    }
}
