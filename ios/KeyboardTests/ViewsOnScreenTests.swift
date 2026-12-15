import Testing
import UIKit

/// The orders in which iOS reports its keyboard views, or forgets to.
@MainActor
final class ViewsOnScreenTests {
  private let window: UIWindow
  private let views = ViewsOnScreen()
  private var timesLeft = 0

  init() throws {
    let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    window = UIWindow(windowScene: scene)
    window.isHidden = false
    views.onLeave = { [weak self] in self?.timesLeft += 1 }
  }

  isolated deinit { window.isHidden = true }

  @Test func leavesOnceWhenTheLastViewIsGone() async throws {
    let view = show()
    hide(view)
    try await Task.sleep(for: .seconds(0.2))
    #expect(timesLeft == 0, "too early to know")
    try await Task.sleep(for: .seconds(0.6))
    #expect(timesLeft == 1)
    #expect(views.current == nil)
  }

  /// As when the operator lets go of the keyboard halfway while swiping it away.
  @Test(arguments: [(0.2, 0), (0.8, 1)])
  func aViewCanComeBack(after seconds: Double, timesLeft expected: Int) async throws {
    let view = show()
    views.willDisappear(view)
    try await Task.sleep(for: .seconds(seconds))
    views.appeared(view)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == expected)
    #expect(views.current === view)
  }

  @Test func aReplacedViewIsNotLeaving() async throws {
    let first = show()
    hide(first)
    let second = show()
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 0)
    #expect(views.current === second)
  }

  /// As when the operator goes to the Home Screen and comes back.
  @Test func leavesAlthoughIOSFreezesTheKeyboard() async throws {
    hide(show())
    usleep(600_000)  // nothing else runs meanwhile
    _ = show()
    #expect(timesLeft == 1)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1)
  }

  /// As when the operator changes to an app whose keyboard is open already. What was spoken for the first app must not go there.
  @Test func leavesAtOnceWhenTheNextAppShowsItsKeyboard() async throws {
    let first = show(), next = show()
    #expect(timesLeft == 1)
    #expect(views.current === next)
    try await Task.sleep(for: .seconds(0.7))
    hide(first)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1, "the late report is about a view that nobody uses")
    #expect(views.current === next)
  }

  @Test func theSameViewIsNoOtherApp() {
    views.appeared(show())
    #expect(timesLeft == 0)
  }

  /// iOS does not always report the view of the first app. It still has its window then.
  @Test func leavesAlthoughIOSForgotToReportAnOlderView() async throws {
    let forgotten = show(), newer = show()
    hide(newer)
    #expect(forgotten.view.isOnScreen && views.current == nil)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 2)
  }

  /// As when somebody taps a link, and the next app has no keyboard. iOS says nothing to the view. If it stayed, the app
  /// would show it again later, and nothing that it types would arrive.
  @Test func aViewEndsWhenItsAppGoesOutOfSight() {
    let older = show(), newest = show()
    report(.NSExtensionHostDidEnterBackground, of: newest)
    #expect(timesLeft == 2)
    #expect(views.current == nil)
    #expect(newest.context.isCompleted && !older.context.isCompleted)
    report(.NSExtensionHostDidEnterBackground, of: older)
    #expect(timesLeft == 2, "nobody used that one any more")
    #expect(older.context.isCompleted)
  }

  /// The app was never out of sight, and has kept its keyboard open.
  @Test func aViewComesBackWithItsApp() {
    var returned: [UIInputViewController] = []
    views.onReturn = { returned.append($0) }
    let first = show(), second = show()
    report(.NSExtensionHostDidBecomeActive, of: first)
    #expect(returned == [first])
    views.appeared(first)
    #expect(timesLeft == 2)
    report(.NSExtensionHostDidBecomeActive, of: first)  // after a look at the Control Center
    #expect(returned == [first])

    views.willDisappear(second)  // somebody has put its keyboard away, and it still has its window
    report(.NSExtensionHostDidBecomeActive, of: second)
    #expect(returned == [first])
  }

  /// As when the host app ends.
  @Test func leavesWhenIOSReportsOnlyTheScene() async throws {
    show().view.removeFromSuperview()
    NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: nil)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1)
  }

  @Test func aLateReportDoesNotEndTheNextView() async throws {
    let forgotten = show(), last = show()
    hide(last)
    try await Task.sleep(for: .seconds(0.2))
    views.willDisappear(forgotten)
    let next = show()
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1, "only when the second app came")
    #expect(views.current === next)
  }

  /// Both belong to a view or a scene that is not in use any more.
  @Test func lateReportsDoNotEndTheViewInUse() async throws {
    let forgotten = show(), current = show()
    views.willDisappear(forgotten)
    NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: nil)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1, "only when the second app came")
    #expect(views.current === current)
  }

  private final class Controller: UIInputViewController {
    let context = Context()
    override var extensionContext: NSExtensionContext? { context }
  }

  private final class Context: NSExtensionContext {
    private(set) var isCompleted = false
    override func completeRequest(returningItems items: [Any]?, completionHandler: ((Bool) -> Void)? = nil) { isCompleted = true }
  }

  private func report(_ name: Notification.Name, of controller: UIInputViewController) {
    NotificationCenter.default.post(name: name, object: controller.extensionContext)
  }

  private func show() -> Controller {
    let controller = Controller()
    window.addSubview(controller.view)
    views.appeared(controller)
    return controller
  }

  private func hide(_ controller: UIInputViewController) {
    views.willDisappear(controller)
    controller.view.removeFromSuperview()
  }
}
