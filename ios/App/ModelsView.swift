import SwiftUI
import YatDownload

/// The speech models, and which one the keyboard uses.
struct ModelsView: View {
  let store: ModelStore

  var body: some View {
    List {
      Section {
        ForEach(store.models) { model in
          ModelRow(model: model, store: store)
            .swipeActions(allowsFullSwipe: false) {
              // Not a destructive role: the row stays, only its files go.
              if store.canDelete(model) { Button("Delete", systemImage: "trash") { store.delete(model) }.tint(.red) }
            }
        }
      } footer: {
        Text("Everything you say is turned into text on this iPhone. Only getting a model needs the internet.")
      }
    }
    .sensoryFeedback(.selection, trigger: store.chosen)
  }
}

private struct ModelRow: View {
  let model: SpeechModel
  let store: ModelStore

  var body: some View {
    let state = store.states[model.id] ?? .missing(0)
    Button { if state == .ready { store.use(model) } } label: {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text(model.name).font(.headline)
          Text(model.about).font(.subheadline).foregroundStyle(.secondary)
          if let problem = store.problems[model.id] { Text(problem).font(.footnote).foregroundStyle(.red) }
          if case .loading = state { Text("Keep YatYat open until it is here.").font(.footnote).foregroundStyle(.secondary) }
        }
        Spacer()
        switch state {
        case .ready:
          Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).opacity(model.id == store.chosen ? 1 : 0)
        case .loading(let arrived): stop(Double(arrived) / Double(model.bytes))
        case .missing(let arrived): get(isBegun: arrived > 0)
        }
      }
      .padding(.vertical, 4)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(model.id)
    .accessibilityAddTraits(state == .ready && model.id == store.chosen ? .isSelected : [])
  }

  private func get(isBegun: Bool) -> some View {
    VStack(spacing: 4) {
      Button(isBegun ? "Resume" : "Get") { store.load(model) }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .fontWeight(.semibold)
        .disabled(store.isLoading)
      Text(Int64(model.bytes), format: .byteCount(style: .file)).font(.caption2).foregroundStyle(.secondary)
    }
  }

  /// As in the App Store: a ring that fills, with a stop key in it.
  private func stop(_ part: Double) -> some View {
    Button { store.stop() } label: {
      ZStack {
        Circle().stroke(.quaternary, lineWidth: 3)
        Circle().trim(from: 0, to: part).stroke(.tint, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
        Image(systemName: "stop.fill").font(.caption2).foregroundStyle(.tint)
      }
      .frame(width: 30, height: 30)
      .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel("Stop")
    .accessibilityValue(Text(part, format: .percent.precision(.fractionLength(0))))
  }
}
