import Testing
import UIKit
import YatCore

@testable import YatYat

/// The preview in the app.
@MainActor
struct StageTests {
  private let stage = StageView()

  /// What is chosen can be seen at once, with its second page. All other keys are only a picture.
  @Test func showsTheChosenLayoutAndItsPages() async throws {
    stage.show(.init(.pages))
    layOut()
    try await Task.sleep(for: .seconds(0.4))
    #expect(key("emoji") == nil)
    for (name, isHit) in [("more keys", true), ("dictate", false), ("stop", false)] {
      let key = try #require(key(name))
      #expect((stage.hitTest(stage.convert(key.bounds.center, from: key), with: nil) === key) == isHit, "\(name)")
    }
    stage.show(.init(.all))
    layOut()
    #expect(key("emoji") != nil && key("more keys") == nil)
  }

  /// As in the keyboard: every key begins and ends at a whole pixel, or its edges would be soft.
  @Test func itsKeysHaveSharpEdges() throws {
    stage.show(.init())
    layOut()
    for name in ["emoji", "dictate", "delete", "return", "cancel", "stop"] {
      let key = try #require(key(name)), place = stage.convert(key.bounds, from: key)
      for edge in [place.minX, place.maxX] { #expect(abs(stage.pixel(edge) - edge) < 0.01, "\(name): \(edge)") }
    }
  }

  /// The made-up dictation goes on for as long as somebody is in another app.
  @Test func theTimeBeginsAnewAfterAVisitToAnotherApp() async throws {
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
    defer { window.isHidden = true }
    window.isHidden = false
    window.addSubview(stage)
    stage.show(.init())
    layOut()
    let timer = try #require(key("timer") as? UILabel)
    #expect(timer.text == "0:07")
    try await Task.sleep(for: .seconds(1.5))
    #expect(timer.text == "0:08")
    NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
    #expect(timer.text == "0:07")
  }

  private func layOut() {
    stage.frame = CGRect(x: 0, y: 0, width: 402, height: stage.height)
    stage.setNeedsLayout()
    stage.layoutIfNeeded()
  }

  private func key(_ name: String) -> UIView? {
    func all(in view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + all(in: $0) } }
    return all(in: stage).first { $0.accessibilityIdentifier == name && !$0.isHidden }
  }
}
