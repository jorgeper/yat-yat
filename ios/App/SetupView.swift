import SwiftUI

/// The steps that iOS lets only the operator do, in the order that works.
struct SetupView: View {
  let setup: Setup
  @State private var text = ""
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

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
        Section {
          Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        } header: {
          Text("2. Keyboard")
        } footer: {
          Text("Tap Keyboards, switch on YatYat, then Allow Full Access. Without it, iOS does not let a keyboard record.")
        }
        Section {
          TextEditor(text: $text)
            .frame(minHeight: 120)
            .accessibilityIdentifier("try")
        } header: {
          Text("3. Try it")
        } footer: {
          Text("Tap the field, hold the globe key and choose YatYat.")
        }
      }
      .navigationTitle("YatYat")
    }
    .onChange(of: scenePhase) { setup.refresh() }
  }
}
