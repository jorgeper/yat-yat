import SwiftUI

/// The first screen. It leads through what iOS lets only the operator do.
struct WelcomeView: View {
  let setup: Setup
  let models: ModelStore
  let onDone: () -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: 36) {
        VStack(spacing: 6) {
          Image(.parakeet).resizable().scaledToFit().frame(height: 110).accessibilityHidden(true)
          Text("Say it with YatYat").font(.largeTitle.bold())
          Text("Your words appear where you type.").foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        SetupSteps(setup: setup, models: models)
        if setup.isKeyboardOn, isModelReady, !setup.hadFullAccess {
          Button("Is Full Access on? Open Settings") { setup.openSettings() }.font(.footnote)
        }
      }
      .padding(.horizontal, 28)
      .padding(.vertical)
      .frame(maxWidth: 480)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaBar(edge: .bottom) {
      if let title {
        Button(action: next) { Text(title).frame(maxWidth: 320) }
          .buttonStyle(.glassProminent)
          .controlSize(.extraLarge)
          .padding()
      }
    }
    .toolbarVerticalBehavior(.disabled)  // no icons here, so the iPhone Duo need not keep a column free
  }

  private var isModelReady: Bool { models.states[models.chosen] == .ready }

  /// There is one thing to do at a time. The last step happens in the text field.
  private var title: LocalizedStringKey? {
    if !setup.mayUseMicrophone { return setup.wasRefused ? "Open Settings" : "Continue" }
    if !setup.isKeyboardOn { return "Open Settings" }
    return switch models.states[models.chosen] {
    case .ready: setup.isComplete ? "Done" : nil
    case .loading: nil
    case .missing(1...): "Resume"
    case .missing, nil: "Get the Speech Model"
    }
  }

  private func next() {
    if !setup.mayUseMicrophone {
      Task { await setup.askForMicrophone() }
    } else if !setup.isKeyboardOn {
      setup.openSettings()
    } else if !isModelReady {
      models.load(models.chosenModel)
    } else {
      onDone()
    }
  }
}

/// The same steps later on, behind the gear.
struct SetupSheet: View {
  let setup: Setup
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 28) {
          SetupSteps(setup: setup)
          Button("Open Settings") { setup.openSettings() }
        }
        .padding(28)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
      }
      .navigationTitle("Setup")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
      .toolbarVerticalBehavior(.disabled)
    }
  }
}

private struct SetupSteps: View {
  let setup: Setup
  /// Only for the welcome. Later on, the models have a page of their own.
  var models: ModelStore?
  @State private var text = ""
  @FocusState private var isTrying: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      step(
        "mic.fill", "Microphone", setup.wasRefused ? "In Settings, switch on Microphone." : "What you say stays on this iPhone.",
        isDone: setup.mayUseMicrophone)
      step("keyboard.fill", "Keyboard", "In Settings, open Keyboards. Switch on YatYat and Full Access.", isDone: setup.isKeyboardOn)
      if let models { step("waveform", "Speech model", about(models), isDone: models.states[models.chosen] == .ready) }
      step("globe", "Try it", "Touch and hold the globe key, then choose YatYat.", isDone: setup.hadFullAccess)
      if setup.mayUseMicrophone && setup.isKeyboardOn && models.map({ $0.states[$0.chosen] == .ready }) != false {
        TextField("Your words", text: $text, axis: .vertical)
          .lineLimit(2...5)
          .padding(14)
          .background(.quinary, in: .rect(cornerRadius: 18))
          .focused($isTrying)
          .accessibilityIdentifier("try")
          .onAppear { isTrying = !setup.hadFullAccess }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func about(_ models: ModelStore) -> LocalizedStringKey {
    let model = models.chosenModel, size = Int64(model.bytes).formatted(.byteCount(style: .file))
    if let problem = models.problems[model.id] { return "\(problem)" }
    guard case .loading(let arrived) = models.states[model.id] else { return "It turns your voice into text. \(size), only once." }
    let part = (Double(arrived) / Double(model.bytes)).formatted(.percent.precision(.fractionLength(0)))
    return "\(part) of \(size). Keep YatYat open until it is here."
  }

  private func step(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, isDone: Bool) -> some View {
    HStack(spacing: 16) {
      Image(systemName: isDone ? "checkmark.circle.fill" : symbol)
        .font(.title2)
        .foregroundStyle(isDone ? .green : .accentColor)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: 36)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .animation(.smooth, value: isDone)
    .accessibilityElement(children: .combine)
    .accessibilityValue(isDone ? "Done" : "")
  }
}
