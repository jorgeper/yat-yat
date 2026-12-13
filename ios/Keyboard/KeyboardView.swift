import UIKit
import YatCore

/// What the operator sees: text on top, and below it the big button between delete and return.
final class KeyboardView: UIView {
  private let process: KeyboardProcess
  private let text = LiveText()
  private let insert = KeyboardView.key("text.insert", label: "Insert")
  private let microphone = MicrophoneButton()
  private let delete = KeyboardView.key("delete.left", label: "Delete")
  private let newline = KeyboardView.key("return", label: "Return")
  private let left: UIStackView
  private let touch = UIImpactFeedbackGenerator(style: .medium)
  private var wasListening = false
  private var clock: Task<Void, Never>?

  init(
    process: KeyboardProcess, onTap: @escaping () -> Void, onInsert: @escaping () -> Void,
    onDelete: @escaping @MainActor () -> Void, onReturn: @escaping () -> Void
  ) {
    self.process = process
    left = UIStackView(arrangedSubviews: [delete])
    super.init(frame: .zero)

    accessibilityIdentifier = "keyboard"
    backgroundColor = .black.withAlphaComponent(0.001)  // iOS drops touches that land on nothing drawn
    text.accessibilityIdentifier = "status"
    insert.addAction(UIAction { _ in onInsert() }, for: .touchUpInside)
    // On touch-down: a dictation should not lose the time a finger needs to lift.
    microphone.addAction(UIAction { _ in onTap() }, for: .touchDown)
    newline.addAction(UIAction { _ in onReturn() }, for: .touchUpInside)
    repeatWhileHeld(delete, onDelete)

    left.axis = .vertical
    left.distribution = .fillEqually
    left.spacing = 8
    let keys = UIStackView(arrangedSubviews: [left, microphone, newline])
    keys.spacing = 8
    let top = UIStackView(arrangedSubviews: [text, insert])
    top.spacing = 8
    let stack = UIStackView(arrangedSubviews: [top, keys])
    stack.axis = .vertical
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 8),
      stack.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -8),
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
      keys.heightAnchor.constraint(equalTo: heightAnchor, multiplier: 0.54),
      insert.widthAnchor.constraint(equalToConstant: 64),
      left.widthAnchor.constraint(equalToConstant: 52),
      newline.widthAnchor.constraint(equalToConstant: 52),
    ])
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func addGlobeKey(connect: (UIButton) -> Void) {
    let globe = Self.key("globe", label: "Next keyboard")
    connect(globe)
    left.addArrangedSubview(globe)
  }

  /// UIKit calls this again whenever something changes that it read from the dictation.
  override func updateProperties() {
    super.updateProperties()
    let dictation = process.center
    microphone.show(dictation.phase, level: dictation.level, since: dictation.listeningSince)
    text.text = Self.styled(StatusText.text(for: dictation, process.writer, process.delivery))
    insert.isHidden = process.delivery.waiting.isEmpty || dictation.phase != .ready || process.writer.isFinishing

    let isListening = dictation.phase == .listening
    if isListening, !wasListening { touch.impactOccurred() }
    wasListening = isListening

    clock?.cancel()
    guard case .loading = process.writer.model else { return }
    clock = Task { [weak self] in  // the text says how long it takes
      try? await Task.sleep(for: .seconds(1))
      if !Task.isCancelled { self?.setNeedsUpdateProperties() }
    }
  }

  private static func styled(_ preview: Transcript.Preview) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for (text, color) in [(preview.settled, UIColor.label), (preview.tentative, .secondaryLabel)] where !text.isEmpty {
      if result.length > 0 { result.append(NSAttributedString(string: " ")) }
      result.append(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 20), .foregroundColor: color]))
    }
    return result
  }

  private func repeatWhileHeld(_ button: UIButton, _ action: @escaping @MainActor () -> Void) {
    var repeating: Task<Void, Never>?
    button.addAction(
      UIAction { press in
        action()
        repeating = Task { [weak key = press.sender as? UIView] in
          try? await Task.sleep(for: .seconds(0.4))
          while !Task.isCancelled, key?.window != nil {  // iOS can take the keyboard away under the finger
            action()
            try? await Task.sleep(for: .seconds(0.08))
          }
        }
      }, for: .touchDown)
    button.addAction(UIAction { _ in repeating?.cancel() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
  }

  private static func key(_ symbol: String, label: String) -> UIButton {
    var configuration = UIButton.Configuration.gray()
    configuration.image = UIImage(systemName: symbol)
    configuration.baseForegroundColor = .label
    let button = UIButton(configuration: configuration)
    button.accessibilityLabel = label
    button.accessibilityIdentifier = label.lowercased()
    return button
  }
}
