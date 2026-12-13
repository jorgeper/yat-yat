import UIKit

/// Knows which keyboard view is in use, and when the operator has left the keyboard.
///
/// iOS makes a new view controller almost every time the keyboard appears, and keeps old ones for a while. How it
/// reports that one is gone depends on the way the operator leaves. Seen in the simulator of iOS 27.2:
///
/// | | `viewWillDisappear` | `viewDidDisappear` | scene disconnected |
/// |---|---|---|---|
/// | Home, lock, another app | yes | yes | yes |
/// | The keyboard is swiped away, or our globe key | yes | not always | yes |
/// | The host app ends | never | never | yes |
@MainActor
final class ViewsOnScreen {
  /// Another view is in use now.
  var onChange: (UIInputViewController) -> Void = { _ in }
  var onLeave: () -> Void = {}

  private var controllers: [UIInputViewController] = []
  private var leaving: Task<Void, Never>?

  init() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneDisconnected), name: UIScene.didDisconnectNotification, object: nil)
  }

  var current: UIInputViewController? { controllers.last }

  func appeared(_ controller: UIInputViewController) {
    leaving?.cancel()
    controllers.removeAll { $0 === controller || $0.viewIfLoaded?.isOnScreen != true }
    controllers.append(controller)
    onChange(controller)
  }

  func willDisappear(_ controller: UIInputViewController) { remove(controller) }

  @objc private func sceneDisconnected() { remove(nil) }

  private func remove(_ controller: UIInputViewController?) {
    let last = current
    controllers.removeAll { $0 === controller || $0.viewIfLoaded?.isOnScreen != true }
    guard current !== last else { return }
    if let current { return onChange(current) }
    // iOS replaces a controller by hiding the old one first. That is not leaving.
    leaving = Task {
      try? await Task.sleep(for: .seconds(0.5))
      if !Task.isCancelled { onLeave() }
    }
  }
}

extension UIView {
  /// A view that iOS has taken away can keep its window, but not the scene.
  var isOnScreen: Bool {
    guard let scene = window?.windowScene else { return false }
    return scene.activationState != .unattached
  }
}
