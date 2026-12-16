import SwiftUI
import YatDownload

/// The speech models on this iPhone. The keyboard uses one of them, so one switch is always on.
struct ModelsPage: View {
  let store: ModelStore
  @State private var toDelete: SpeechModel?
  @Environment(\.dynamicTypeSize) private var letters

  var body: some View {
    Page {
      let others = store.models.filter { !store.isHere($0) }
      let note = Text(store.isLoading ? "Keep Yat Yat open until the download is done." : "Download once, then use it offline.")
      Section {
        ForEach(store.models.filter(store.isHere)) { ModelRow(model: $0, store: store) }
      } footer: {
        if others.isEmpty { note }
      }
      // In a card of its own: beside a menu, Apple's check takes the texts above for cut off.
      if !others.isEmpty {
        Section {
          Menu {
            ForEach(others) { model in
              Button { store.load(model) } label: {
                Text(model.name)
                Text("\(model.about) · \(model.bytes.size)")
              }
            }
          } label: {
            // With the largest letters, the plus would leave too little room for "Download".
            if letters.isAccessibilitySize { Text("Download model") } else { Label("Download model", systemImage: "plus") }
          }
          .disabled(store.isLoading)
        } footer: {
          note
        }
      }
      let spare = store.models.filter(store.canDelete)
      if !spare.isEmpty {
        Section {
          ForEach(spare) { model in
            Button("Delete \(model.name)", systemImage: "trash") { toDelete = model }
              .deletes()
              .confirmationDialog(
                "Delete \(model.name)?", isPresented: Binding { toDelete?.id == model.id } set: { if !$0 { toDelete = nil } },
                titleVisibility: .visible
              ) {
                Button("Delete", role: .destructive) { store.delete(model) }
              }
          }
        }
      }
    }
    .sensoryFeedback(.selection, trigger: store.chosen)
  }
}

private struct ModelRow: View {
  let model: SpeechModel
  let store: ModelStore

  var body: some View {
    Group {
      switch store.states[model.id] {
      case .loading(let arrived):
        let part = Double(arrived) / Double(model.bytes)
        LabeledContent {
          Button("Cancel", systemImage: "xmark", action: store.stop).labelStyle(.iconOnly)
        } label: {
          label(part < 1 ? "Downloading · \(part.percent)" : "Checking…")
        }
      case .missing(let arrived):
        LabeledContent {
          Button("Resume") { store.load(model) }.disabled(store.isLoading)
        } label: {
          label("Paused · \((Double(arrived) / Double(model.bytes)).percent)", problem: store.problems[model.id])
        }
      case .ready, nil:
        Toggle(isOn: Binding { model.id == store.chosen } set: { store.use(model, $0) }) {
          label("\(model.about) · \(model.bytes.size)")
        }
      }
    }
    .labeledContentStyle(.automatic)  // its buttons keep their color
    .accessibilityIdentifier(model.id)
  }

  private func label(_ state: String, problem: String? = nil) -> some View {
    Label {
      VStack(alignment: .leading, spacing: 2) {
        Text(model.name)
        Text(problem ?? state).font(.footnote).foregroundStyle(problem == nil ? Color.muted : .danger)
      }
    } icon: {
      Image(systemName: "waveform").foregroundStyle(Color.muted)
    }
  }
}

extension Double {
  fileprivate var percent: String { formatted(.percent.precision(.fractionLength(0))) }
}

extension Int {
  /// Of so many bytes.
  var size: String { "\(self / 1_000_000) MB" }
}
