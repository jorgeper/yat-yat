import UIKit
import YatCore

/// What the operator sees: text on top, and below it the big button between delete and return.
final class KeyboardView: UIView {
  private let dictation: DictationCenter
  private let status = UILabel()
  private let microphone = MicrophoneButton()
  private let delete = KeyboardView.key("delete.left", label: "Delete")
  private let newline = KeyboardView.key("return", label: "Return")
  private let left: UIStackView
  private let touch = UIImpactFeedbackGenerator(style: .medium)
  private var wasListening = false

  init(
    dictation: DictationCenter, onTap: @escaping () -> Void, onDelete: @escaping @MainActor () -> Void, onReturn: @escaping () -> Void
  ) {
    self.dictation = dictation
    left = UIStackView(arrangedSubviews: [delete])
    super.init(frame: .zero)

    accessibilityIdentifier = "keyboard"
    backgroundColor = .black.withAlphaComponent(0.001)  // iOS drops touches that land on nothing drawn
    status.font = .systemFont(ofSize: 20)
    status.numberOfLines = 3
    status.accessibilityIdentifier = "status"
    // On touch-down: a dictation should not lose the time a finger needs to lift.
    microphone.addAction(UIAction { _ in onTap() }, for: .touchDown)
    newline.addAction(UIAction { _ in onReturn() }, for: .touchUpInside)
    repeatWhileHeld(delete, onDelete)

    left.axis = .vertical
    left.distribution = .fillEqually
    left.spacing = 8
    let keys = UIStackView(arrangedSubviews: [left, microphone, newline])
    keys.spacing = 8
    let stack = UIStackView(arrangedSubviews: [status, keys])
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
    microphone.show(dictation.phase, level: dictation.level, since: dictation.listeningSince)
    status.text = StatusText.text(for: dictation)

    let isListening = dictation.phase == .listening
    if isListening, !wasListening { touch.impactOccurred() }
    wasListening = isListening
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
