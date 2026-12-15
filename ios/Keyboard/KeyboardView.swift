import UIKit
import YatCore

/// Connects the keys with the dictation.
final class KeyboardView: KeyPanel {
  private let process: KeyboardProcess
  private let touch = UIImpactFeedbackGenerator(style: .medium)
  private var wasListening: Bool
  private var clock: Task<Void, Never>?
  /// Since when the keyboard asks whether the words shall really go, and what ends that.
  private var question: (since: ContinuousClock.Instant, end: Task<Void, Never>)? { didSet { setNeedsUpdateProperties() } }

  init(
    process: KeyboardProcess, onTap: @escaping () -> Void, onInsert: @escaping () -> Void,
    onDelete: @escaping @MainActor (_ word: Bool) -> Void, onType: @escaping (String) -> Void, onSettings: @escaping () -> Void
  ) {
    self.process = process
    wasListening = process.center.listeningSince != nil
    super.init()
    accessibilityIdentifier = "keyboard"
    row.onDictate = onTap
    row.newline.addAction(UIAction { _ in onType("\n") }, for: .touchUpInside)
    row.emoji.addAction(UIAction { [weak self] _ in self?.toggle { EmojiPicker(onType) } }, for: .touchUpInside)
    row.discard.addAction(UIAction { _ in process.delivery.discard() }, for: .touchUpInside)
    row.accept.addAction(UIAction { _ in onInsert() }, for: .touchUpInside)
    row.settings.addAction(UIAction { _ in onSettings() }, for: .touchUpInside)
    // Before the first sound, there is nothing to write.
    recording.stop.addAction(UIAction { _ in process.center.phase == .starting ? process.cancel() : onTap() }, for: .touchDown)
    recording.cancel.addAction(UIAction { [weak self] _ in self?.cancel() }, for: .touchUpInside)
    repeatWhileHeld(row.delete, onDelete)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// What is cancelled is gone. A finger that wants to stop where it began must not do that by mistake, and the second tap of
  /// a quick one is no answer. Who uses VoiceOver has heard what the key does.
  private func cancel() {
    guard beganAtCancel, process.center.phase != .starting, !UIAccessibility.isVoiceOverRunning else { return process.cancel() }
    if let question {
      if ContinuousClock.now - question.since > Self.longDoubleTap { process.cancel() }
      return
    }
    question = (.now, Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled { self?.question = nil }
    })
  }

  /// UIKit calls this again whenever something changes that it read from the dictation.
  override func updateProperties() {
    super.updateProperties()
    let status = Status.now(process.center, process.writer, process.delivery, missing: process.missing())
    if status.recording == nil, let asked = question { asked.end.cancel(); question = nil }
    (recording.words, recording.notice) = (process.delivery.preview, question == nil ? status.notice : "Tap ✕ again to discard")
    (row.dictate.content, row.missing) = (status.key, status.missing)
    if status.recording == nil { offer = status.offer }  // otherwise other keys would flash up where it was
    if status.missing != nil { above = nil }
    if state != nil, status.recording == nil { process.effectHasEnded(recording.effect.pace) }
    state = status.recording

    // With the first sound, because words spoken before it would be lost.
    let isListening = process.center.listeningSince != nil
    if isListening, !wasListening { touch.impactOccurred() }
    wasListening = isListening

    clock?.cancel()
    guard status.isMoving else { return }
    clock = Task { [weak self] in  // the key says how long it takes
      try? await Task.sleep(for: .seconds(0.5))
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
