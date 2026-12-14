import UIKit
import YatCore

/// Connects the keys with the dictation.
final class KeyboardView: UIView {
  private let process: KeyboardProcess
  private let row: KeyRow
  private let touch = UIImpactFeedbackGenerator(style: .medium)
  private var wasListening: Bool
  private var clock: Task<Void, Never>?

  init(
    process: KeyboardProcess, hasGlobe: Bool, onTap: @escaping () -> Void, onDelete: @escaping @MainActor (_ word: Bool) -> Void,
    onReturn: @escaping () -> Void
  ) {
    self.process = process
    wasListening = process.center.listeningSince != nil
    row = KeyRow(hasGlobe: hasGlobe)
    super.init(frame: .zero)

    accessibilityIdentifier = "keyboard"
    backgroundColor = .black.withAlphaComponent(0.001)  // iOS drops touches that land on nothing drawn
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
      row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    row.onDictate = onTap
    row.newline.addAction(UIAction { _ in onReturn() }, for: .touchUpInside)
    row.hide.addAction(UIAction { _ in process.hide() }, for: .touchUpInside)
    row.cancel.addAction(UIAction { _ in process.cancel() }, for: .touchUpInside)
    row.discard.addAction(UIAction { _ in process.delivery.discard() }, for: .touchUpInside)
    row.onAccept = { process.accept($0) }
    repeatWhileHeld(row.delete, onDelete)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  var globe: UIButton { row.globe }
  var returnKey: UIReturnKeyType {
    get { row.returnKey }
    set { if row.returnKey != newValue { row.returnKey = newValue } }
  }
  var theme: Theme {
    get { row.theme }
    set { if row.theme != newValue { row.theme = newValue } }
  }

  /// UIKit calls this again whenever something changes that it read from the dictation.
  override func updateProperties() {
    super.updateProperties()
    let status = Status.now(process.center, process.writer, process.delivery)
    row.dictate.content = status.key
    row.offer = status.offer
    row.isRecording = process.center.isRecording

    // From the first sound until the microphone is closed. It can close by itself, and the operator may look elsewhere.
    let isListening = process.center.listeningSince != nil
    if isListening != wasListening { touch.impactOccurred() }
    wasListening = isListening

    clock?.cancel()
    guard case .loading = process.writer.model else { return }
    clock = Task { [weak self] in  // the key says how long it takes
      try? await Task.sleep(for: .seconds(1))
      if !Task.isCancelled { self?.setNeedsUpdateProperties() }
    }
  }

  /// First characters, then whole words, as on Apple's keyboard.
  private func repeatWhileHeld(_ button: UIButton, _ action: @escaping @MainActor (_ word: Bool) -> Void) {
    var repeating: Task<Void, Never>?
    button.addAction(
      UIAction { press in
        action(false)
        repeating = Task { [weak key = press.sender as? UIView] in
          try? await Task.sleep(for: .seconds(0.4))
          var count = 0
          while !Task.isCancelled, key?.isOnScreen == true {  // iOS can take the keyboard away under the finger
            count += 1
            action(count > 20)
            try? await Task.sleep(for: .seconds(count > 20 ? 0.15 : 0.08))
          }
        }
      }, for: .touchDown)
    button.addAction(UIAction { _ in repeating?.cancel() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
  }
}
