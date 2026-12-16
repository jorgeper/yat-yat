import Testing
import UIKit
import YatCore

/// While the keyboard appears, iOS swaps what it knows of the text field on another thread. Who reads it at that moment
/// ends the keyboard: on an iPhone Duo, that happened twice within six minutes.
///
/// Each test ends the swap that it has begun. All of them share one keyboard process, and it waits for every view.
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
    let key = try #require(find("return", in: controller.view) as? UIButton), send = UIImage(systemName: "arrow.up")
    #expect((key.configuration?.image == send) == isEarly)
    controller.textDidChange(nil)
    #expect(key.configuration?.image == send)
  }

  /// What somebody taps in these milliseconds is not lost. The keyboard also appears in them.
  @Test func typesWhenIOSHasSwappedTheField() throws {
    controller.loadViewIfNeeded()
    controller.viewWillAppear(false)
    let key = try #require(find("return", in: controller.view) as? UIButton)
    for count in 0..<2 {
      controller.reads = []
      key.sendActions(for: .touchUpInside)
      #expect(controller.reads.isEmpty && controller.field.before.count == 2 * count)
      controller.textDidChange(nil)
      #expect(controller.field.before.count == 2 * count + 1)
      key.sendActions(for: .touchUpInside)
      #expect(controller.field.before.count == 2 * count + 2)
      controller.textWillChange(nil)
    }
    controller.textDidChange(nil)
  }

  /// Deleting reads and changes the field, too.
  @Test func deletesWhenIOSHasSwappedTheField() throws {
    controller.loadViewIfNeeded()
    controller.viewWillAppear(false)
    controller.field.before = "abc"
    let key = try #require(find("delete", in: controller.view) as? UIButton)
    controller.reads = []
    for event in [UIControl.Event.touchDown, .touchUpInside] { key.sendActions(for: event) }
    #expect(controller.reads.isEmpty && controller.field.before == "abc")
    controller.textDidChange(nil)
    #expect(controller.field.before == "ab")
  }

  /// On its side, an iPhone has lower keys.
  @Test func theKeysFollowTheScreen() throws {
    controller.loadViewIfNeeded()
    controller.viewWillAppear(false)
    let keyboard = try #require(controller.view.subviews.first { $0 is KeyboardView } as? KeyboardView)
    let heights = [UIUserInterfaceSizeClass.compact, .regular].map { height in
      controller.traitOverrides.verticalSizeClass = height
      controller.updateTraitsIfNeeded()
      controller.view.setNeedsLayout()
      controller.view.layoutIfNeeded()
      #expect(keyboard.look.isLow == (height == .compact))
      return keyboard.look.height
    }
    #expect(heights[0] < heights[1] * 0.8, "\(heights)")
    controller.textDidChange(nil)
  }

  /// Sometimes iOS shows the same view again.
  @Test func whoComesBackFindsDictate() throws {
    controller.loadViewIfNeeded()
    controller.viewWillAppear(false)
    let keyboard = try #require(controller.view.subviews.first { $0 is KeyboardView } as? KeyboardView)
    keyboard.look = Look(.init(.pages))
    keyboard.row.turn(to: 1)
    keyboard.above = UIView()
    controller.viewWillAppear(false)
    #expect(keyboard.row.page == 0 && keyboard.above == nil)
    controller.textDidChange(nil)
  }

  /// iOS makes a new controller almost every time the keyboard appears. Its own class would keep each of these views.
  @Test func nothingStaysOfAnOldController() {
    weak var view: UIView?
    autoreleasepool {
      let controller = KeyboardViewController()
      controller.viewWillAppear(false)
      KeyboardProcess.shared.delivery.fieldDidChange(of: controller)
      view = controller.view
      #expect(view?.subviews.isEmpty == false)
    }
    #expect(view == nil)
  }

  /// The keys know what to do, and whoever tells them must not hold them for ever.
  @Test func nothingStaysOfOldKeys() {
    weak var row: UIView?
    autoreleasepool {
      let keyboard = KeyboardView(process: .shared, onTap: {}, onInsert: {}, onDelete: { _ in }, onType: { _ in }, onSettings: {})
      keyboard.layoutIfNeeded()
      row = keyboard.row
      #expect(row != nil)
    }
    #expect(row == nil)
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
