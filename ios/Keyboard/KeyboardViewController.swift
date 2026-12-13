import UIKit

/// Puts the keyboard on the screen. iOS finds this class by its name in Info.plist.
@objc(KeyboardViewController)
final class KeyboardViewController: UIInputViewController {
  private var height: NSLayoutConstraint?

  override func viewDidLoad() {
    super.viewDidLoad()
    let keyboard = KeyboardView(
      process: KeyboardProcess.shared,
      onTap: { [weak self] in self.map(KeyboardProcess.shared.tapped) },
      onInsert: { KeyboardProcess.shared.delivery.insertWaiting() },
      onDelete: { [weak self] in self?.textDocumentProxy.deleteBackward() },
      onReturn: { [weak self] in self?.textDocumentProxy.insertText("\n") })
    if needsInputModeSwitchKey {  // iPhones with a home button: iOS draws no globe key there
      keyboard.addGlobeKey { $0.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents) }
    }
    keyboard.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(keyboard)

    let height = view.heightAnchor.constraint(equalToConstant: wantedHeight)
    height.priority = .init(999)  // iOS adds a required height of its own for a moment
    self.height = height
    // Fixed to the bottom, the content stays in place while iOS corrects the height.
    NSLayoutConstraint.activate([
      height,
      keyboard.heightAnchor.constraint(equalTo: view.heightAnchor),
      keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }

  /// Called with a window before anything is drawn, and again after a rotation.
  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    if height?.constant != wantedHeight { height?.constant = wantedHeight }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    hasDictationKey = true  // so that iOS leaves out its own microphone key. It has no effect before the view appears
    KeyboardProcess.shared.appeared(self)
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

  /// As high as Apple's keyboard, so that switching between the two does not move the host app.
  private var wantedHeight: CGFloat {
    if traitCollection.verticalSizeClass == .compact { return 204 }
    let screen = view.window?.windowScene?.screen.bounds.size ?? .zero
    switch max(screen.width, screen.height) {
    case 900...: return 272
    case 844..<900: return 253
    default: return 260
    }
  }
}
