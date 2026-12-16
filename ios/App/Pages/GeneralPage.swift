import SwiftUI
import YatCore

struct GeneralPage: View {
  @Bindable var choices: Choices
  let history: History
  let rerunSetup: () -> Void
  @State private var asksToDelete = false

  var body: some View {
    Page {
      LivePreview(choices: choices)
      Section {
        Toggle("Instant start", isOn: $choices.keepsMicrophoneReady)
      } footer: {
        Text("Opens the microphone with the keyboard. Records only after you tap.")
      }
      Section {
        Toggle("Keep history", isOn: keepsHistory)
          .confirmationDialog("Delete the saved texts?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Delete and turn off", role: .destructive) {
              choices.keepsHistory = false
              history.clear()
            }
          }
      } footer: {
        Text("Your last 20 texts, only on this iPhone.")
      }
      Section {
        Button("Re-run setup", systemImage: "arrow.clockwise", action: rerunSetup)
      }
      Section("About") {
        LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        NavigationLink("Licenses") { LicensesPage() }
      }
    }
  }

  private var keepsHistory: Binding<Bool> {
    Binding {
      choices.keepsHistory
    } set: {
      if $0 || history.entries().isEmpty { choices.keepsHistory = $0 } else { asksToDelete = true }
    }
  }
}
