import SwiftUI
import YatCore
import YatEffects

/// The switch that is on two pages. Both show the same value.
struct LivePreview: View {
  @Bindable var choices: Choices
  var title: LocalizedStringKey?

  var body: some View {
    Section {
      Toggle("Live preview", isOn: $choices.showsPreview)
    } header: {
      if let title { Text(title) }
    } footer: {
      Text("Shows your words in the keyboard first. Off: writes them straight into your text.")
    }
  }
}

private extension Settings.Layout {
  var name: LocalizedStringKey {
    switch self {
    case .all: "All keys"
    case .pages: "Two pages"
    case .noEmoji: "No emoji"
    }
  }
}

/// How the keyboard looks.
struct AppearancePage: View {
  @Bindable var choices: Choices

  var body: some View {
    Page {
      Section {
        Picker("Animation", selection: effect) {
          ForEach(EffectKind.allCases, id: \.self) { Text($0.name) }
        }
        Picker("Layout", selection: $choices.layout) {
          ForEach(Settings.Layout.allCases, id: \.self) { Text($0.name) }
        }
        Picker("Size", selection: $choices.size) {
          ForEach(Settings.Size.allCases, id: \.self) { Text($0.rawValue.capitalized) }
        }
      }
      .tint(.muted)
      LivePreview(choices: choices, title: "Preview")
      Section {
        Stage(choices: choices.values)
          .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 30, trailing: 0))  // the list makes the corners of its last row round
          .containerValue(\.isOnCard, false)
      }
      .containerValue(\.isFullWidth, !Device.isDuo)  // there, the icons beside the page would make it lopsided
    }
  }

  private var effect: Binding<EffectKind> {
    Binding { choices.values.effectKind } set: { choices.effect = $0.rawValue }
  }
}
