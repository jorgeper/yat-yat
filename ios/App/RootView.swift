import SwiftUI
import YatCore

/// The pages. The setup lies on them until it was finished once. It is a screen of its own, because an iPhone Duo puts the
/// icons and the clock elsewhere for it, and everything on the pages would jump if both were on one screen.
struct RootView: View {
  let setup: Setup
  let models: ModelStore
  let choices: Choices
  let history: History
  @Environment(\.scenePhase) private var phase
  /// The screen of the setup that was open last. It can still be seen while it goes away.
  @State private var screen = SetupScreen.list
  /// The first picture of the app is already the setup, and nobody sees the pages below it.
  @State private var isStarting = true

  var body: some View {
    MainView(
      models: models, choices: choices, history: history, missing: setup.missing, fixSetup: setup.open, rerunSetup: setup.startAgain,
      endSetup: { if setup.screen == .tryIt { setup.finish() } }
    )
    .opacity(isStarting && setup.screen != nil ? 0 : 1)
    .background { Color.page.ignoresSafeArea() }
    .fullScreenCover(isPresented: Binding { setup.screen != nil } set: { _ in }) {
      SetupView(setup: setup, models: models, screen: screen).onAppear { isStarting = false }
    }
    .transaction { if isStarting { $0.disablesAnimations = true } }
    .onChange(of: setup.screen, initial: true) { if let new = $1 { screen = new } else { isStarting = false } }
    // In the dark, iOS ends a download, and it takes the keyboard away that gets a model ready.
    .onChange(of: models.isLoading || setup.isGettingReady) { UIApplication.shared.isIdleTimerDisabled = $1 }
    .onChange(of: phase) { if $1 == .background { models.goOnInBackground() } }
  }
}
