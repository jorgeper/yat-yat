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

  /// iOS replaces a controller by hiding the old one first. Only after this time without one, the operator has left.
  private static let replacing = Duration.seconds(0.5)

  private var controllers: [UIInputViewController] = []
  /// When the last view went away. Nil while there is one, and when the operator has left.
  private var emptySince: ContinuousClock.Instant?

  init() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneDisconnected), name: UIScene.didDisconnectNotification, object: nil)
  }

  var current: UIInputViewController? { controllers.last }

  func appeared(_ controller: UIInputViewController) {
    leaveWhenDue()
    emptySince = nil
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
    emptySince = .now
    Task {
      try? await Task.sleep(for: Self.replacing)
      leaveWhenDue()
    }
  }

  /// `appeared` asks, too, because iOS can freeze the keyboard before the time is over.
  private func leaveWhenDue() {
    guard let emptySince, ContinuousClock.now - emptySince >= Self.replacing else { return }
    self.emptySince = nil
    onLeave()
  }
}

extension UIView {
  /// A view that iOS has taken away can keep its window, but not the scene.
  var isOnScreen: Bool {
    guard let scene = window?.windowScene else { return false }
    return scene.activationState != .unattached
  }
}
