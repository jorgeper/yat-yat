import UIKit
import YatCore

/// Puts the keyboard on the screen. iOS finds this class by its name in Info.plist. Not final, so that a test can see
/// what it reads.
@objc(KeyboardViewController)
class KeyboardViewController: UIInputViewController {
  /// iOS makes a new one almost every time the keyboard appears, and keeps many of the old ones for hours.
  private static let all = NSHashTable<KeyboardViewController>.weakObjects()
  static var withKeys: Int { all.allObjects.count { $0.keyboard != nil } }

  private var height: NSLayoutConstraint?
  private var keysHeight: NSLayoutConstraint?
  private var keyboard: KeyboardView?
  private var returnKey = UIReturnKeyType.default { didSet { keyboard?.returnKey = returnKey } }

  override func viewDidLoad() {
    super.viewDidLoad()
    Self.all.add(self)
    let height = view.heightAnchor.constraint(equalToConstant: wantedHeight)
    height.priority = .init(999)  // iOS adds a required height of its own for a moment
    height.isActive = true
    self.height = height
  }

  private func addKeys() {
    guard keyboard == nil else { return }
    let keyboard = KeyboardView(
      process: KeyboardProcess.shared,
      // All other iPhones without a home button have one below the keyboard. iOS must not be asked: see `viewWillAppear`.
      hasGlobe: Device.isDuo,
      onTap: { [weak self] in self.map(KeyboardProcess.shared.tapped) },
      onDelete: { [weak self] in self?.delete(word: $0) },
      onReturn: { [weak self] in self?.textDocumentProxy.insertText("\n") })
    keyboard.globe.addTarget(self, action: #selector(touchedGlobe), for: .allTouchEvents)
    keyboard.returnKey = returnKey
    keyboard.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(keyboard)
    self.keyboard = keyboard
    // In the first moment the view is much higher, until iOS takes the height from above. With a height of their own at
    // the bottom, the keys are in their place from the start.
    let height = keyboard.heightAnchor.constraint(equalToConstant: wantedHeight)
    keysHeight = height
    NSLayoutConstraint.activate([
      height,
      keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }

  /// Called with a window before anything is drawn, and again after a rotation.
  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    for height in [height, keysHeight] where height?.constant != wantedHeight { height?.constant = wantedHeight }
  }

  private func delete(word: Bool) {
    let before = textDocumentProxy.documentContextBeforeInput ?? ""
    let end = before.reversed().drop(while: \.isWhitespace).drop { !$0.isWhitespace }
    for _ in 0..<(word ? max(1, before.count - end.count) : 1) { textDocumentProxy.deleteBackward() }
  }

  /// A long press shows the list of keyboards, and only iOS can do that. While somebody speaks, the text comes first.
  @objc private func touchedGlobe(_ globe: UIView, with event: UIEvent) {
    guard KeyboardProcess.shared.center.isRecording else { return handleInputModeList(from: globe, with: event) }
    guard event.allTouches?.first?.phase == .ended else { return }
    KeyboardProcess.shared.leave(because: "globe") { [weak self] in self?.advanceToNextInputMode() }
  }

  /// Puts on the theme that was chosen in the app.
  func dress(_ choices: Settings.Values) { keyboard?.theme = .named(choices.theme) }

  /// Nothing here may read the text field. iOS swaps all that it knows of the field several times in these milliseconds,
  /// on another thread, and who reads at that moment ends the keyboard. `needsInputModeSwitchKey` is read from there, too.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    addKeys()
    KeyboardProcess.shared.willAppear(self)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    hasDictationKey = true  // so that iOS leaves out its own microphone key. It has no effect before the view appears
    for old in Self.all.allObjects where old !== self && old.viewIfLoaded?.isOnScreen != true { old.removeKeys() }
    KeyboardProcess.shared.appeared(self)
  }

  /// Nobody sees them, but they would take memory and draw everything that the new ones draw.
  private func removeKeys() {
    keyboard?.removeFromSuperview()
    keyboard = nil
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    KeyboardProcess.shared.willDisappear(self)
  }

  override func didReceiveMemoryWarning() {
    super.didReceiveMemoryWarning()
    KeyboardProcess.shared.lowMemory()
  }

  isolated deinit {
    // iOS 27 never releases the input view of a released controller, so at least its content has to go.
    viewIfLoaded?.subviews.forEach { $0.removeFromSuperview() }
  }

  private var wantedHeight: CGFloat { KeyRow.height(isLow: traitCollection.verticalSizeClass == .compact) }

  /// Between these two calls, iOS swaps what it knows of the text field.
  override func textWillChange(_ textInput: (any UITextInput)?) {
    super.textWillChange(textInput)
    KeyboardProcess.shared.delivery.isFieldChanging = true
  }

  /// The text or the cursor has changed, no matter who did it. Also called whenever the keyboard appears.
  override func textDidChange(_ textInput: (any UITextInput)?) {
    super.textDidChange(textInput)
    KeyboardProcess.shared.delivery.isFieldChanging = false
    returnKey = textDocumentProxy.returnKeyType ?? .default
    KeyboardProcess.shared.textChanged()
  }
}
