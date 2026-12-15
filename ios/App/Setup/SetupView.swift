import SwiftUI
import YatCore

/// The first launch. All that Yat Yat needs is on one screen, with one button for the next part of it. Each part gets its
/// check mark from the app itself, and after the last one, only a text field is left to try it.
struct SetupView: View {
  let setup: Setup
  let models: ModelStore
  let screen: SetupScreen
  @State private var text = ""
  /// The same field is on both screens, so the keyboard stays where it is. On the first one, nobody sees it.
  @FocusState private var isFocused: Bool
  /// Our keyboard should have said something by now.
  @State private var isLate = false

  var body: some View {
    let isTrying = screen != .list && !facts.isModelWaiting
    NavigationStack {
      ScrollView {
        VStack(spacing: 28) {
          if screen == .list { list.transition(.opacity) } else { title.transition(.opacity) }
          TextField("Text", text: $text, prompt: Text("Your words"), axis: .vertical)
            .focused($isFocused)
            .tint(isTrying ? .accent : .clear)  // the cursor
            .accessibilityIdentifier("try")
            .accessibilityHidden(!isTrying)
            .lineLimit(1...6)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background { CardShape().opacity(isTrying ? 1 : 0) }
            .frame(height: isTrying ? nil : 1)
            .opacity(isTrying ? 1 : 0.02)
          if isTrying { WideButton(title: "Done", action: setup.finish).transition(.opacity) }
        }
        .padding(16)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
      }
      .defaultScrollAnchor(.center, for: .alignment)
      .scrollBounceBehavior(.basedOnSize)
      .safeAreaBar(edge: .bottom) { if screen == .list { nextPart.transition(.opacity) } }
      .background { Color.page.ignoresSafeArea().onTapGesture { isFocused = needsKeyboard } }
      .toolbar {
        if isTrying {
          ToolbarItem(placement: .topBarTrailing) { Button(role: .confirm, action: setup.finish).tint(.filled) }
        } else {
          ToolbarItem(placement: .topBarTrailing) { Button(role: .close, action: setup.finish).tint(.primary) }
        }
      }
    }
    .animation(.smooth, value: screen)
    .animation(.smooth, value: facts)
    .toolbarVerticalBehavior(.disabled)  // one icon, so the iPhone Duo need not keep a column free
    .beginsWithOwnKeyboard()
    .onChange(of: needsKeyboard, initial: true) { isFocused = $1 }
    .task(id: needsKeyboard) {
      isLate = false
      // After an update, iOS can need more than ten seconds to start the new keyboard.
      try? await Task.sleep(for: .seconds(screen == .update ? 15 : 5))
      isLate = needsKeyboard
    }
    .task(id: facts.isComplete) {
      models.resume()
      guard screen == .list, facts.isComplete else { return }
      try? await Task.sleep(for: .seconds(1))  // for the last check mark
      if !Task.isCancelled { setup.tryIt() }
    }
    .sensoryFeedback(.success, trigger: SetupStep.allCases.count(where: facts.has)) { $1 > $0 }
  }

  private var facts: SetupFacts { setup.facts }

  /// The first part that is missing, and that is not on its way yet.
  private var next: SetupStep? {
    SetupStep.allCases.first { !facts.has($0) && !($0 == .model && models.isLoading) && !($0 == .keyboard && isKeyboardWaiting) }
  }

  /// It is switched on. Whether it has Full Access can wait for the model, because nobody can use it before that.
  private var isKeyboardWaiting: Bool { facts.keyboardOn == true && !facts.model }

  /// Only the keyboard itself can see whether it has Full Access, and only an open one gets a model ready.
  private var needsKeyboard: Bool {
    facts.model && facts.keyboardOn != false && (screen != .list || next == .keyboard || facts.isComplete)
  }

  // MARK: The list

  private var list: some View {
    VStack(spacing: 28) {
      VStack(spacing: 4) {
        Image(.icon).resizable().frame(width: 76, height: 76).clipShape(.rect(cornerRadius: 18)).padding(.bottom, 12)
          .accessibilityHidden(true)
        Text("Yat Yat").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        Text("Talk instead of typing.").foregroundStyle(Color.muted)
      }
      VStack(spacing: 0) {
        ForEach(SetupStep.allCases, id: \.self) { step in
          if step != .microphone { Divider().overlay(Color.outline).padding(.leading, 54) }
          SetupRow(step: step, value: value(of: step), isDone: facts.has(step))
        }
      }
      .background { CardShape() }
    }
  }

  private func value(of step: SetupStep) -> String {
    switch step {
    case .microphone: ""
    case .model: modelValue
    case .keyboard: isKeyboardWaiting ? "On" : ""
    }
  }

  private var modelValue: String {
    let model = models.chosenModel
    guard case .loading(let arrived) = models.states[model.id] else { return model.bytes.size }
    return (Double(arrived) / Double(model.bytes)).formatted(.percent.precision(.fractionLength(0)))
  }

  private var nextPart: some View {
    VStack(spacing: 14) {
      hint.font(.footnote).multilineTextAlignment(.center)
      if let next, !isChecking {
        WideButton(title: name(of: next)) { begin(next) }
      }
    }
    .padding(.horizontal, 16)
    .padding(.bottom, 8)
    .frame(maxWidth: 440)
    .frame(maxWidth: .infinity)
    .background { Color.page.ignoresSafeArea() }  // with the largest letters, the list goes on behind it
  }

  /// Our keyboard comes by itself, and says after a moment that it has Full Access.
  private var isChecking: Bool { next == .keyboard && facts.keyboardOn == true && !isLate }

  private var hint: some View {
    Group {
      switch next {
      case .microphone where setup.wasRefused: Text("Turn on **Microphone**.")  // iOS asks only once
      case .microphone: Text("Your voice never leaves this iPhone.")
      case .model:
        if let problem = models.problems[models.chosen] {
          Text(problem).foregroundStyle(Color.danger)
        } else {
          Text("The only download. Then everything works offline.")
        }
      case .keyboard where isChecking: Text("Checking the keyboard…")
      case .keyboard where facts.keyboardOn == true: Text("Turn on **Full Access**, too. \(otherKeyboard)")
      case .keyboard: Text("Tap **Keyboards**. Turn on **Yat Yat**, then **Full Access**.")
      case nil: Text(facts.isComplete ? " " : "Stay here until the download is done.")
      }
    }
    .foregroundStyle(Color.muted)
  }

  private func name(of step: SetupStep) -> LocalizedStringKey {
    switch step {
    case .microphone where !setup.wasRefused: "Allow microphone"
    case .model: "Download model"
    case .microphone, .keyboard: "Open Settings"
    }
  }

  private func begin(_ step: SetupStep) {
    switch step {
    case .microphone where !setup.wasRefused: Task { await setup.askForMicrophone() }
    case .model: models.load(models.chosenModel)
    case .microphone, .keyboard: setup.openSettings()
    }
  }

  // MARK: The field

  private var title: some View {
    VStack(spacing: 4) {
      Text(facts.isModelWaiting ? "Getting ready" : "Try it").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
      Group {
        if !facts.isModelWaiting {
          Text("Tap **Dictate** and talk.")
        } else if let problem = setup.modelProblem {
          Text(problem).foregroundStyle(Color.danger)
          Text("Tap the wide key to try again.")
        } else if isLate, !setup.isGettingReady {
          otherKeyboard
        } else {
          // iOS prepares a model only for the program that uses it, and that is the keyboard. It shows how far it is.
          Text("About a minute, once after each update.")
        }
      }
      .foregroundStyle(Color.muted)
    }
    .multilineTextAlignment(.center)
  }

  private var otherKeyboard: Text { Text("Another keyboard? Hold \(Image(systemName: "globe")) and choose **Yat Yat**.") }
}

/// The one thing to do on a screen.
private struct WideButton: View {
  let title: LocalizedStringKey
  let action: () -> Void

  var body: some View {
    Button(action: action) { Text(title).fontWeight(.semibold).foregroundStyle(Color.page) }
      .buttonStyle(.glassProminent)
      .buttonSizing(.flexible)
      .controlSize(.extraLarge)
      .tint(.primary)
  }
}

private struct SetupRow: View {
  let step: SetupStep
  let value: String
  let isDone: Bool

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: symbol).frame(width: 20).accessibilityHidden(true)
      Text(name)
      Spacer(minLength: 0)
      if isDone {
        Image(systemName: "checkmark").fontWeight(.semibold).accessibilityLabel("Ready").transition(.symbolEffect(.drawOn))
      } else {
        Text(value).foregroundStyle(Color.muted).monospacedDigit().contentTransition(.numericText()).animation(.smooth, value: value)
      }
    }
    .padding(.horizontal, 20)
    .frame(minHeight: 54)
    .accessibilityElement(children: .combine)
  }

  private var name: LocalizedStringKey {
    switch step {
    case .microphone: "Microphone"
    case .model: "Speech model"
    case .keyboard: "Keyboard"
    }
  }

  private var symbol: String {
    switch step {
    case .microphone: "microphone"
    case .model: "waveform"
    case .keyboard: "keyboard"
    }
  }
}
