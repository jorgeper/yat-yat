import SwiftUI
import YatEffects

/// A row for each page, with what is chosen there.
struct PreferencesPage: View {
  let choices: Choices
  let models: ModelStore

  var body: some View {
    Page {
      Section {
        // The signs of Yat Yat's settings.
        row(.appearance, choices.values.effectKind.name) { Image(letter: "◐", font: "HiraginoSans-W4") }
        row(.models, models.models.first { $0.id == models.chosen }?.name ?? "") { Image(letter: "▣", font: "AppleSDGothicNeo-Regular") }
        row(.cleanup) { Image(letter: "✦", font: "Menlo-Regular") }
        row(.general) { Image(letter: "⚙\u{FE0E}", font: "AppleSymbols") }
      }
    }
  }

  private func row(_ page: PageID, _ chosen: String = "", icon: () -> Image) -> some View {
    NavigationLink(value: page) {
      LabeledContent { Text(chosen) } label: { Label(title: { Text(page.name) }, icon: icon) }
    }
    .listItemTint(.primary)
  }
}
