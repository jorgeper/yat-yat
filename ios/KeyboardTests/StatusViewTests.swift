import Testing
import UIKit

@MainActor
final class StatusViewTests {
  private var chosen: [Status.Offer] = []
  private lazy var view = StatusView { [unowned self] in chosen.append($0) }

  /// The second tap of a quick finger would hit a button that the operator has not even seen.
  @Test func ignoresTapsOnAButtonThatHasJustAppeared() async throws {
    show("One.")
    try tap("insert")
    #expect(chosen.isEmpty)
    try await Task.sleep(for: .seconds(0.4))
    show("One.")  // the keyboard says this whenever anything changes
    try tap("insert")
    #expect(chosen == [.insert])
    show("Two.")  // looks the same, but inserts something else
    try tap("insert")
    #expect(chosen == [.insert])
  }

  @Test func offersNothingThatIsOver() async throws {
    show("One.")
    view.show(Status(text: .init(settled: "One."), offers: [.insertAgain]))
    #expect(button("insert") == nil)
    #expect(button("discard") == nil)
    try await Task.sleep(for: .seconds(0.4))
    try tap("insert again")
    #expect(chosen == [.insertAgain])
  }

  private func show(_ text: String) { view.show(Status(text: .init(settled: text), offers: [.insert, .discard])) }

  private func tap(_ name: String) throws { try #require(button(name)).performPrimaryAction() }

  private func button(_ name: String) -> UIButton? {
    func find(in view: UIView) -> UIButton? {
      view.accessibilityIdentifier == name ? view as? UIButton : view.subviews.lazy.compactMap(find).first
    }
    return find(in: view)
  }
}
