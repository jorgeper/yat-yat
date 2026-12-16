import UIKit

/// Knows which keyboard view is in use, and when the operator has left the keyboard.
///
/// iOS makes a new view controller almost every time the keyboard appears, and keeps old ones for a while. How it
/// reports that one is gone depends on the way the operator leaves. Seen in the simulator of iOS 27.2:
///
/// | | `viewWillDisappear` | `viewDidDisappear` | scene disconnected |
/// |---|---|---|---|
/// | Home, lock | yes | yes | yes |
/// | The keyboard is swiped away, or our globe key | yes | not always | yes |
/// | The host app ends | never | never | yes |
/// | Another app, with its keyboard open already | 0.7 s after the next view, or never | not always | not always |
/// | Another app, without a keyboard | not always | not always | not always |
///
/// In the last two cases, the old view can keep its window, as if it were still on the screen. So only the newest view
/// counts. When its app comes back, iOS shows the old view again and tells it nothing. If the app was out of sight
/// meanwhile, iOS even drops whatever that view types. But iOS does say when the app of a view goes out of sight, and
/// when somebody uses it again.
@MainActor
final class ViewsOnScreen {
  /// Another view is in use now.
  var onChange: (UIInputViewController) -> Void = { _ in }
  var onLeave: () -> Void = {}
  /// A view is in use again, with its app.
  var onReturn: (UIInputViewController) -> Void = { _ in }

  /// For another field of the same app, iOS hides the old view and then shows the next one. Only after this time without one,
  /// the operator has left.
  private static let replacing = Duration.seconds(0.5)

  private(set) var current: UIInputViewController?
  /// What iOS has shown and not taken away, also in apps that are out of sight.
  private let open = NSHashTable<UIInputViewController>.weakObjects()
  private var observers: [any NSObjectProtocol] = []
  /// When the view went away. Nil while there is one, and when the operator has left.
  private var emptySince: ContinuousClock.Instant?

  init() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneDisconnected), name: UIScene.didDisconnectNotification, object: nil)
    observe(.NSExtensionHostDidEnterBackground) { [weak self] in self?.end($0) }
    observe(.NSExtensionHostDidBecomeActive) { [weak self] in  // also after a look at the Control Center
      if $0 !== self?.current, $0.viewIfLoaded?.isOnScreen == true { self?.onReturn($0) }
    }
  }

  isolated deinit {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
  }

  /// What iOS says about the app of an open view.
  private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (UIInputViewController) -> Void) {
    let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
      let app = (note.object as AnyObject?).map(ObjectIdentifier.init)
      MainActor.assumeIsolated {
        let view = self?.open.allObjects.first { app != nil && $0.extensionContext.map(ObjectIdentifier.init) == app }
        if let view { action(view) }
      }
    }
    observers.append(observer)
  }

  func appeared(_ controller: UIInputViewController) {
    leaveWhenDue()
    // The old one is still there, so this one belongs to another app. What somebody says for the first must not go there.
    if let current, current !== controller { onLeave() }
    emptySince = nil
    current = controller
    open.add(controller)
    onChange(controller)
  }

  func willDisappear(_ controller: UIInputViewController) {
    open.remove(controller)
    if controller === current { currentIsGone() }
  }

  /// Its app is out of sight, and iOS has forgotten to take the view away. After this, iOS makes a new one for the app.
  private func end(_ controller: UIInputViewController) {
    open.remove(controller)
    if controller === current { leave() }
    controller.extensionContext?.completeRequest(returningItems: nil)
  }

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
    if let emptySince, ContinuousClock.now - emptySince >= Self.replacing { leave() }
  }

  private func leave() {
    (current, emptySince) = (nil, nil)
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
