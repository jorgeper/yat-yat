import SwiftUI
import YatCore

/// The welcome, as long as something has to be allowed. After that, the app itself.
struct RootView: View {
  let setup: Setup
  let models: ModelStore
  let settings: Settings
  @State private var isWelcome: Bool

  init(setup: Setup, models: ModelStore, settings: Settings) {
    (self.setup, self.models, self.settings) = (setup, models, settings)
    _isWelcome = State(initialValue: !setup.isComplete)
  }

  var body: some View {
    ZStack {
      if isWelcome {
        WelcomeView(setup: setup, models: models) { isWelcome = false }
      } else {
        MainView(setup: setup, models: models, settings: settings)
      }
    }
    .animation(.smooth, value: isWelcome)
    .task {
      while !Task.isCancelled {  // all of this can change in Settings, or in the keyboard
        setup.refresh()
        models.refresh()
        try? await Task.sleep(for: .seconds(1))
      }
    }
  }
}

/// On the iPhone Duo, iOS makes a column of icons beside the content out of the same code.
struct MainView: View {
  let setup: Setup
  let models: ModelStore
  let settings: Settings
  @State private var showsSetup = false

  var body: some View {
    TabView {
      Tab("Model", systemImage: "waveform") { page("Model") { ModelsView(store: models) } }
      Tab("Themes", systemImage: "paintpalette") { page("Themes") { ThemesView(settings: settings) } }
    }
    .sheet(isPresented: $showsSetup) { SetupSheet(setup: setup) }
  }

  private func page(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
    NavigationStack {
      content()
        .navigationTitle(title)
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Setup", systemImage: "gearshape") { showsSetup = true }
          }
        }
    }
  }
}
