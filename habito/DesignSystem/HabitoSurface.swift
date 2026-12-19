import SwiftUI

private struct HabitoSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            content
                .background(.regularMaterial, in: .rect(cornerRadius: cornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
                }
        }
    }
}

extension View {
    /// Applies Liquid Glass on iOS 26+ and a standard material surface on iOS 18–25.
    func habitoSurface(cornerRadius: CGFloat = HabitoRadius.lg) -> some View {
        modifier(HabitoSurfaceModifier(cornerRadius: cornerRadius))
    }
}
