import Testing
import UIKit

/// While the keyboard appears, iOS swaps what it knows of the text field on another thread. Who reads it at that moment
/// ends the keyboard: on an iPhone Duo, that happened twice within six minutes.
@MainActor
struct KeyboardViewControllerTests {
  private let controller = WatchedController()

  /// iOS often tells what is in the field before the view appears, and then once more.
  @Test(arguments: [true, false])
  func readsTheFieldOnlyWhenIOSHasSwappedIt(isEarly: Bool) throws {
    controller.loadViewIfNeeded()
    controller.field.returnKeyType = .send
    if isEarly { controller.textDidChange(nil) }
    controller.reads = []
    controller.viewWillAppear(false)
    controller.view.layoutIfNeeded()
    #expect(controller.reads.isEmpty)
    if !isEarly { controller.textDidChange(nil) }
    let key = try #require(find("return", in: controller.view) as? UIButton)
    #expect(key.configuration?.image == UIImage(systemName: "arrow.up"))
  }

  private func find(_ name: String, in view: UIView) -> UIView? {
    view.accessibilityIdentifier == name ? view : view.subviews.lazy.compactMap { find(name, in: $0) }.first
  }
}

private final class WatchedController: KeyboardViewController {
  let field = FakeField()
  var reads: [String] = []
  override var textDocumentProxy: any UITextDocumentProxy {
    reads.append("the field")
    return field
  }
  override var needsInputModeSwitchKey: Bool {
    reads.append("the globe")
    return false
  }
}
