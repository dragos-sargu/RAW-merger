import SwiftUI

/// Liquid Glass for the floating control layer only: the selection bar and the banner (0011 item 9). Regular glass,
/// never tinted. Before macOS 26 a material stands in.
struct FloatingGlass<S: Shape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        if GlassCapture.solid {
            // `cacheDisplay` (screenshot mode) can't draw glass or materials; a solid stand-in keeps the text legible.
            content
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.94), in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.12), lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        }
    }
}

enum GlassCapture { nonisolated(unsafe) static var solid = false }

extension View {
    func floatingGlass<S: Shape>(_ shape: S) -> some View { modifier(FloatingGlass(shape: shape)) }

    /// The one prominent action on a surface, a capsule on the trailing side.
    func prominentAction() -> some View {
        buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
    }

    func secondaryAction() -> some View {
        buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
    }
}

/// The soft blur under the window controls, in place of a toolbar (0011 item 9).
struct ScrollEdgeBlur: View {
    var height: CGFloat = 52
    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom))
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
