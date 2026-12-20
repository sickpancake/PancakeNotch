import SwiftUI

/// A vertical scroll view. Off-screen snapshots get the plain content: `ImageRenderer` draws nothing
/// inside a scroll view.
public struct PanelScroll<Content: View>: View {
    let isSnapshot: Bool
    var bottomMargin: CGFloat = 0
    @ViewBuilder let content: Content

    public init(isSnapshot: Bool, bottomMargin: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.isSnapshot = isSnapshot
        self.bottomMargin = bottomMargin
        self.content = content()
    }

    public var body: some View {
        if isSnapshot {
            content
                .padding(.bottom, bottomMargin)
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView { content }
                .contentMargins(.bottom, bottomMargin, for: .scrollContent)
        }
    }
}
