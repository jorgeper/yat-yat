import SwiftUI

/// The steps that iOS lets only the operator do.
struct SetupView: View {
  let setup: Setup
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      Form {
        Section("1. Microphone") {
          if setup.mayUseMicrophone {
            Label("Allowed", systemImage: "checkmark.circle.fill")
          } else {
            Button("Allow the microphone") { Task { await setup.askForMicrophone() } }
          }
        }
      }
      .navigationTitle("YatYat")
    }
    .onChange(of: scenePhase) { setup.refresh() }
  }
}
