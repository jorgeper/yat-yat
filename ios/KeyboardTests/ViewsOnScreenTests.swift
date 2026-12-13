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

  deinit {
    MainActor.assumeIsolated { window.isHidden = true }
  }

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

  @Test func leavesAlthoughIOSForgotToReportAnOlderView() async throws {
    let forgotten = show()
    let newer = show()
    forgotten.view.removeFromSuperview()
    hide(newer)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1)
  }

  /// As when the host app ends.
  @Test func leavesWhenIOSReportsOnlyTheScene() async throws {
    show().view.removeFromSuperview()
    NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: nil)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 1)
  }

  @Test func goesBackToAnOlderViewThatIsStillThere() async throws {
    let older = show(), newer = show()
    var used: UIViewController?
    views.onChange = { used = $0 }
    hide(newer)
    #expect(used === older)
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 0)
  }

  @Test func aLateReportDoesNotEndTheNextView() async throws {
    let forgotten = show(), last = show()
    forgotten.view.removeFromSuperview()
    hide(last)
    try await Task.sleep(for: .seconds(0.2))
    views.willDisappear(forgotten)
    let next = show()
    try await Task.sleep(for: .seconds(0.8))
    #expect(timesLeft == 0)
    #expect(views.current === next)
  }

  private func show() -> UIInputViewController {
    let controller = UIInputViewController()
    window.addSubview(controller.view)
    views.appeared(controller)
    return controller
  }

  private func hide(_ controller: UIInputViewController) {
    views.willDisappear(controller)
    controller.view.removeFromSuperview()
  }
}
