import SwiftUI

/// iPad layout helpers. Everything keys off the horizontal size class, not the
/// device, so an iPad in Slide Over or a narrow Split View gets the iPhone layout.
extension View {
    /// Keeps a column's content (lists, forms, card stacks) at a readable width,
    /// centered, when the column is wide. Applied to a navigation stack, it covers
    /// every screen pushed onto it. Narrow columns are left alone.
    func readableContentWidth(_ maxWidth: CGFloat = 720) -> some View {
        modifier(ReadableContentWidth(maxWidth: maxWidth))
    }
}

private struct ReadableContentWidth: ViewModifier {
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content.safeAreaPadding(.horizontal, max(0, (geo.size.width - maxWidth) / 2))
        }
    }
}

/// Columns for a card grid: one on iPhone, as many 300pt-plus columns as fit on iPad.
func adaptiveCardColumns(_ sizeClass: UserInterfaceSizeClass?, minimum: CGFloat = 300, spacing: CGFloat = 14) -> [GridItem] {
    sizeClass == .regular
        ? [GridItem(.adaptive(minimum: minimum), spacing: spacing, alignment: .top)]
        : [GridItem(.flexible(), spacing: spacing, alignment: .top)]
}
