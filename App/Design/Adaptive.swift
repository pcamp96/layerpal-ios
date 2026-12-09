import SwiftUI

/// iPad layout helpers. Everything keys off the horizontal size class, not the
/// device, so an iPad in Slide Over or a narrow Split View gets the iPhone layout.
extension View {
    /// Keeps scrolling content (lists, forms, card stacks) at a readable width,
    /// centered, when the column is wide. Applied once per navigation stack on iPad;
    /// it reaches every pushed screen through the environment.
    func readableContentMargins(maxWidth: CGFloat = 720) -> some View {
        modifier(ReadableContentMargins(maxWidth: maxWidth))
    }

    /// Opts a screen that lays itself out for the full width (grids, two-column
    /// detail) or a horizontal strip out of the readable-width margins.
    func fullWidthContent() -> some View {
        contentMargins(.horizontal, 0, for: .scrollContent)
    }
}

private struct ReadableContentMargins: ViewModifier {
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content.contentMargins(.horizontal, max(20, (geo.size.width - maxWidth) / 2), for: .scrollContent)
        }
    }
}

/// Columns for a card grid: one on iPhone, as many ~340pt columns as fit on iPad.
func adaptiveCardColumns(_ sizeClass: UserInterfaceSizeClass?, minimum: CGFloat = 340, spacing: CGFloat = 14) -> [GridItem] {
    sizeClass == .regular
        ? [GridItem(.adaptive(minimum: minimum), spacing: spacing, alignment: .top)]
        : [GridItem(.flexible(), spacing: spacing, alignment: .top)]
}

/// A horizontal, indicator-free scroller (filter chips, thumbnails) that ignores
/// the readable-width margins of the screen around it.
struct HorizontalStrip<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { content }
            .fullWidthContent()
    }
}
