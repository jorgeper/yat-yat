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
/// | Another app opens over the first | not always | not always | not always |
///
/// In the last case, the keyboard of the next app can take over the scene. The old view then keeps its window, as if it
/// were still on the screen. So only the newest view counts.
@MainActor
final class ViewsOnScreen {
  /// Another view is in use now.
  var onChange: (UIInputViewController) -> Void = { _ in }
  var onLeave: () -> Void = {}

  /// iOS replaces a controller by hiding the old one first. Only after this time without one, the operator has left.
  private static let replacing = Duration.seconds(0.5)

  private(set) var current: UIInputViewController?
  /// When the view went away. Nil while there is one, and when the operator has left.
  private var emptySince: ContinuousClock.Instant?

  init() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneDisconnected), name: UIScene.didDisconnectNotification, object: nil)
  }

  func appeared(_ controller: UIInputViewController) {
    leaveWhenDue()
    emptySince = nil
    current = controller
    onChange(controller)
  }

  func willDisappear(_ controller: UIInputViewController) { if controller === current { currentIsGone() } }

  @objc private func sceneDisconnected() { if let current, current.viewIfLoaded?.isOnScreen != true { currentIsGone() } }

  private func currentIsGone() {
    current = nil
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
