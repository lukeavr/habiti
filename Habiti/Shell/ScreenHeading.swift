import SwiftUI
import UIKit

/// The heading at the top of Statistics, Habits and Settings (NAV-07): the bold Large Title style, at
/// the same place on each screen. It goes in a `safeAreaBar`, so it stays put while content scrolls.
struct ScreenHeading<Accessory: View>: View {
    let title: String
    /// What VoiceOver reads instead of a shortened title.
    var spoken: String?
    let identifier: String
    /// The line under the heading on Habits (NAV-08). Nil on the other screens, which have none.
    var summary: String?
    @ViewBuilder var accessory: Accessory

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Appearance.self) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cardScheme) private var cardScheme

    var body: some View {
        // At accessibility sizes the heading may take two lines (ACC-01). The space for both is always
        // kept, so that a change of text never moves what is under it.
        let large = typeSize.isAccessibilitySize
        // The middle of the title's letters is half a capital above the line they stand on.
        let capital = UIFont.preferredFont(
            forTextStyle: .largeTitle, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        ).capHeight
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.largeTitle.bold())
                    .lineLimit(large ? 2 : 1, reservesSpace: true)
                    .minimumScaleFactor(large ? 0.5 : 0.7)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .accessibilityLabel(Text(spoken ?? title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(identifier)
                // Its middle is level with the middle of the title's letters (NAV-07).
                // Takes up width but no height, so that a button never covers the title or pushes it down,
                // and the heading stays level with the other screens. Its text stops growing at the first
                // accessibility size, to leave room for the title (ACC-01).
                accessory
                    .fixedSize()
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(height: 0)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + capital / 2 }
            }
            if let summary {
                Text(summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(appearance.textAccent(cardScheme ?? colorScheme))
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
    init(title: String, spoken: String? = nil, identifier: String, summary: String? = nil) {
        self.init(title: title, spoken: spoken, identifier: identifier, summary: summary) { EmptyView() }
    }
}
