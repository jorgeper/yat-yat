import SwiftUI
import YatCore

/// All themes, each on the real keys.
struct ThemesView: View {
  let settings: Settings
  @State private var chosen: Theme.ID
  /// The one that shows for a moment how it looks while somebody speaks.
  @State private var playing: Theme.ID?

  init(settings: Settings) {
    self.settings = settings
    _chosen = State(initialValue: Theme.named(settings.theme).id)
  }

  var body: some View {
    ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 24)], spacing: 24) {
        ForEach(Theme.all) { theme in
          Button { choose(theme) } label: { card(theme) }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.name)
            .accessibilityAddTraits(theme.id == chosen ? .isSelected : [])
        }
      }
      .contentMargins(for: .container, edges: .horizontal)
    }
    .background(Color(.systemGroupedBackground))  // as behind the list of the models
    .sensoryFeedback(.selection, trigger: chosen)
    .task(id: playing) {
      try? await Task.sleep(for: .seconds(2.5))
      if !Task.isCancelled { playing = nil }
    }
  }

  private func card(_ theme: Theme) -> some View {
    VStack(spacing: 10) {
      KeyRowPreview(theme: theme, isListening: theme.id == playing)
        .padding(10)
        .background(.quinary, in: .rect(cornerRadius: 26))
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.tint, lineWidth: theme.id == chosen ? 2.5 : 0) }
      Text(theme.name).font(.subheadline).fontWeight(theme.id == chosen ? .semibold : .regular)
    }
    .contentShape(.rect)
  }

  private func choose(_ theme: Theme) {
    (chosen, playing) = (theme.id, theme.id)
    settings.theme = theme.id
  }
}

/// The keys as they are in the keyboard, only smaller.
private struct KeyRowPreview: View {
  let theme: Theme
  let isListening: Bool
  private static let size = CGSize(width: 440, height: KeyRow.height(isLow: false))

  var body: some View {
    GeometryReader { space in
      Row(theme: theme, isListening: isListening)
        .frame(width: Self.size.width, height: Self.size.height)
        .scaleEffect(space.size.width / Self.size.width, anchor: .topLeading)
    }
    .aspectRatio(Self.size, contentMode: .fit)
    .allowsHitTesting(false)
  }

  private struct Row: UIViewRepresentable {
    let theme: Theme
    let isListening: Bool

    func makeUIView(context: Context) -> KeyRow {
      let row = KeyRow(hasGlobe: Device.isDuo)
      row.accessibilityElementsHidden = true  // these are no keys
      return row
    }

    func updateUIView(_ row: KeyRow, context: Context) {
      if row.theme != theme { row.theme = theme }
      row.isRecording = isListening
      row.dictate.content = isListening ? .sound(level: 0.8) : .words(title: "Dictate", detail: "", symbol: "mic.fill")
    }
  }
}
