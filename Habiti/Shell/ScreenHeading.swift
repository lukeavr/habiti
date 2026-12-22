import SwiftUI

/// The heading at the top of Statistics, Habits and Settings (NAV-07): the bold Large Title style, at
/// the same place on each screen. It goes in a `safeAreaBar`, so it stays put while content scrolls.
struct ScreenHeading<Accessory: View>: View {
    let title: String
    let identifier: String
    /// The line under the heading on Habits (NAV-08). Nil on the other screens, which have none.
    var summary: String?
    @ViewBuilder var accessory: Accessory

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Appearance.self) private var appearance

    var body: some View {
        // At accessibility sizes the heading may take two lines (ACC-01). The space for both is always
        // kept, so that a change of text never moves what is under it.
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.largeTitle.bold())
                    .lineLimit(large ? 2 : 1, reservesSpace: true)
                    .minimumScaleFactor(large ? 0.5 : 0.7)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(identifier)
                // Drawn over the line rather than in it, so that a button isn't taller than the text
                // and the heading stays level with the other screens.
                Color.clear
                    .frame(width: 0, height: 0)
                    .overlay(alignment: .trailing) { accessory.fixedSize() }
            }
            if let summary {
                Text(summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(appearance.textAccent)
                    .lineLimit(1, reservesSpace: true)
                    .minimumScaleFactor(0.6)
                    .accessibilityHidden(summary.isEmpty)
                    .accessibilityIdentifier("habits.summary")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }
}

extension ScreenHeading where Accessory == EmptyView {
    init(title: String, identifier: String, summary: String? = nil) {
        self.init(title: title, identifier: identifier, summary: summary) { EmptyView() }
    }
}
