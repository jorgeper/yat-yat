import SwiftUI

/// Apple's list of settings. Ours are only the colors, and the thin line around each card.
struct Page<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    List {
      ForEach(sections: content) { section in
        let rows = section.content
        Section {
          ForEach(rows) { row in
            row
              .frame(maxWidth: .infinity, alignment: .leading)
              .listRowBackground(
                CardPart(isFirst: row.id == rows.first?.id, isLast: row.id == rows.last?.id).opacity(row.containerValues.isOnCard ? 1 : 0))
              .alignmentGuide(.listRowSeparatorTrailing) { $0.width + 20 }  // up to the edge of the card
              .listRowSeparator(row.containerValues.isOnCard ? .automatic : .hidden)
          }
        } header: {
          section.header.foregroundStyle(Color.heading)
        } footer: {
          section.footer.foregroundStyle(Color.muted)
        }
        .listSectionMargins(.horizontal, section.containerValues.isFullWidth ? 0 : nil)
      }
    }
    .contentMargins(.top, 8, for: .scrollContent)
    .toggleStyle(Switch())
    .labeledContentStyle(Value())
    .scrollContentBackground(.hidden)
    .background { Color.page.ignoresSafeArea() }
  }
}

/// Apple's, in Apple's green.
private struct Switch: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View { Toggle(configuration).toggleStyle(.switch).tint(.green) }
}

/// Apple's, but in a gray that can be read on a white card.
private struct Value: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View {
    LabeledContent { configuration.content.foregroundStyle(Color.muted) } label: { configuration.label }.labeledContentStyle(.automatic)
  }
}

extension View {
  /// For a row that deletes: its words and its symbol in one red. Apple's own is too pale for words on a white card.
  func deletes() -> some View { tint(.danger).listItemTint(.danger) }
}

extension ContainerValues {
  /// False for a row that stands on the page itself.
  @Entry var isOnCard = true
  /// For a section that goes from one edge of the screen to the other.
  @Entry var isFullWidth = false
}

/// The part of a card that is behind one row.
private struct CardPart: View {
  let isFirst: Bool, isLast: Bool

  var body: some View {
    CardShape()
      // Above and below, the card goes on, but only this part of it can be seen.
      .padding(.top, isFirst ? 0 : -2 * CardShape.radius)
      .padding(.bottom, isLast ? 0 : -2 * CardShape.radius)
      .clipped()
  }
}

struct CardShape: View {
  static let radius = 26.0
  var body: some View { RoundedRectangle(cornerRadius: Self.radius).fill(Color.card).strokeBorder(Color.outline) }
}
