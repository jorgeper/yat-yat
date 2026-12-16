import UIKit
import YatCore

/// Puts the keyboard on the screen. iOS finds this class by its name in Info.plist. Not final, so that a test can see
/// what it reads.
@objc(KeyboardViewController)
class KeyboardViewController: UIInputViewController {
  /// iOS makes a new one almost every time the keyboard appears, and keeps many of the old ones for hours.
  private static let all = NSHashTable<KeyboardViewController>.weakObjects()
  static var count: Int { all.allObjects.count }
  static var withKeys: Int { all.allObjects.count { $0.keyboard != nil } }

  private var height: NSLayoutConstraint?
  private var keysHeight: NSLayoutConstraint?
  private var keyboard: KeyboardView?
  private var returnKey = UIReturnKeyType.default { didSet { keyboard?.row.returnKey = returnKey } }

  override func viewDidLoad() {
    super.viewDidLoad()
    Self.all.add(self)
    KeyboardProcess.shared.readSettings()
    let height = view.heightAnchor.constraint(equalToConstant: KeyPanel.height(look))
    height.priority = .init(999)  // iOS adds a required height of its own for a moment
    height.isActive = true
    self.height = height
  }

  private func addKeys() {
    guard keyboard == nil else { return }
    let keyboard = KeyboardView(
      process: KeyboardProcess.shared,
      onTap: { [weak self] in self.map(KeyboardProcess.shared.tapped) },
      onInsert: { [weak self] in self.map(KeyboardProcess.shared.insertOffer) },
      onDelete: { [weak self] in self?.delete(word: $0) },
      onType: { [weak self] in self?.type($0) },
      onSettings: { [weak self] in self?.openApp() })
    keyboard.row.globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    keyboard.look = look
    keyboard.row.returnKey = returnKey
    keyboard.onResize = { [weak self] in self?.view.setNeedsLayout() }
    keyboard.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(keyboard)
    self.keyboard = keyboard
    // In the first moment the view is much higher, until iOS takes the height from above. With a height of their own at
    // the bottom, the keys are in their place from the start.
    let height = keyboard.heightAnchor.constraint(equalToConstant: keyboard.height)
    keysHeight = height
    NSLayoutConstraint.activate([
      height,
      keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }

  /// Called with a window before anything is drawn, and again after a rotation. iOS gives a keyboard another height in one
  /// jump, whatever it is asked for.
  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    if keyboard?.look != look { keyboard?.look = look }
    let wanted = keyboard?.height ?? KeyPanel.height(look)
    for height in [height, keysHeight] where height?.constant != wanted { height?.constant = wanted }
  }

  private func type(_ text: String) {
    KeyboardProcess.shared.delivery.whenReadable { [weak self] in self?.textDocumentProxy.insertText(text) }
  }

  private func delete(word: Bool) {
    KeyboardProcess.shared.delivery.whenReadable { [weak self] in
      guard let field = self?.textDocumentProxy else { return }
      let before = word ? field.documentContextBeforeInput ?? "" : ""
      let end = before.reversed().drop(while: \.isWhitespace).drop { !$0.isWhitespace }
      for _ in 0..<max(1, before.count - end.count) { field.deleteBackward() }
    }
  }

  /// Undocumented: the application object of a keyboard is in the responder chain, and opens addresses like any other.
  private func openApp() {
    var next: UIResponder? = self
    while let responder = next, !(responder is UIApplication) { next = responder.next }
    guard let iOS = next as? UIApplication, let app = URL(string: "yatyat://preferences") else { return }
    iOS.open(app, options: [:], completionHandler: nil)
  }

  /// Something may have been chosen in the app.
  func lookMayHaveChanged() { if keyboard?.look != look { view.setNeedsLayout() } }

  /// What the look depends on. The screen is another one when an iPhone is turned or unfolded.
  private struct Cause: Equatable {
    var choices: Settings.Values, screen: AppleKeys.Screen, letters: UIContentSizeCategory
  }
  private var known: (cause: Cause, look: Look)?

  /// Asking iOS for the height of its keys takes half a millisecond, too long while something moves.
  private var look: Look {
    let size = view.window?.windowScene?.screen.bounds.size ?? .zero
    let screen = AppleKeys.Screen(size: size, traits: traitCollection)
    let cause = Cause(choices: KeyboardProcess.shared.choices, screen: screen, letters: traitCollection.preferredContentSizeCategory)
    if let known, known.cause == cause { return known.look }
    let look = Look(cause.choices, on: screen, for: traitCollection)
    known = (cause, look)
    return look
  }

  func hear(_ levels: [Double]) { keyboard?.recording.hear(levels) }

  /// Nothing here may read the text field. iOS swaps all that it knows of the field several times in these milliseconds,
  /// on another thread, and who reads at that moment ends the keyboard. `needsInputModeSwitchKey` is read from there, too.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    KeyboardProcess.shared.willAppear(self)
    addKeys()
    keyboard?.above = nil  // who comes back wants to speak
    keyboard?.row.turn(to: 0, isAnimated: false)
    lookMayHaveChanged()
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

  isolated deinit { if let view = viewIfLoaded { Self.release(view) } }

  /// Since iOS 27, the input view of a released controller stays for ever: it owns two views that own it.
  static func release(_ view: UIView) {
    for part in view.subviews { part.removeFromSuperview() }
    for name in ["_leftContentView", "_rightContentView"] {
      guard view is UIInputView, let part = class_getInstanceVariable(UIInputView.self, name),
        ivar_getTypeEncoding(part).map({ String(cString: $0) })?.hasPrefix("@") == true
      else { continue }
      object_setIvar(view, part, nil)
    }
  }

  /// Between these two calls, iOS swaps what it knows of the text field.
  override func textWillChange(_ textInput: (any UITextInput)?) {
    super.textWillChange(textInput)
    KeyboardProcess.shared.delivery.fieldWillChange(of: self)
  }

  /// The text or the cursor has changed, no matter who did it. Also called whenever the keyboard appears.
  override func textDidChange(_ textInput: (any UITextInput)?) {
    super.textDidChange(textInput)
    KeyboardProcess.shared.fieldDidChange(of: self)
    returnKey = textDocumentProxy.returnKeyType ?? .default
  }
}
