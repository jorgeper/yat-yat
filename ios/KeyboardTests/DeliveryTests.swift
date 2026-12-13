import Testing
import UIKit
import YatCore

/// A text goes into the field where the dictation began, or nowhere until the operator says so.
@MainActor
struct DeliveryTests {
  private let controller = FakeController()
  private let delivery: Delivery

  init() {
    let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
    delivery = Delivery(events: Events(process: "test", in: folder)) { [controller] in controller.isShown ? controller : nil }
  }

  @Test(arguments: [UUID(), nil])
  func insertsWhereTheDictationBegan(field: UUID?) {
    controller.field.number = field
    controller.field.before = "Hello"
    delivery.began(1)
    delivery.finished(1, .success("And goodbye."))
    #expect(controller.field.before == "Hello and goodbye.")
    #expect(delivery.last == .inserted("And goodbye."))
    #expect(delivery.waiting.isEmpty)
    delivery.left()
    #expect(delivery.last == nil, "the next app shows what was said in this one")
  }

  enum Change: CaseIterable { case leftAndBack, gone, otherField }

  @Test(arguments: Change.allCases)
  func keepsTheTextWhenTheOperatorIsSomewhereElse(change: Change) {
    delivery.began(1)
    switch change {
    case .leftAndBack: delivery.left()
    case .gone: controller.isShown = false
    case .otherField: controller.field.number = UUID()
    }
    delivery.finished(1, .success("First."))
    #expect(controller.field.before == "", "the text came by itself")
    #expect(delivery.waiting == ["First."])

    controller.isShown = true
    delivery.insertWaiting()
    delivery.insertWaiting()
    #expect(controller.field.before == "First.", "a text is there twice, or not at all")
    #expect(delivery.waiting.isEmpty)
  }

  @Test func withoutAKeyboardATextWaits() {
    controller.isShown = false
    delivery.began(1)
    delivery.finished(1, .success("First."))
    delivery.insertWaiting()
    #expect(delivery.waiting == ["First."])
  }

  @Test func theTextFitsTheField() {
    for (after, returnKey, keyboard, expected) in [
      ("", .default, .default, "New shoes."), (" for me", .default, .default, "New shoes"),
      ("", .search, .default, "New shoes"), ("", .default, .URL, "New shoes"),
    ] as [(String, UIReturnKeyType, UIKeyboardType, String)] {
      controller.field.before = ""
      controller.field.after = after
      controller.field.returnKeyType = returnKey
      controller.field.keyboardType = keyboard
      delivery.began(1)
      delivery.finished(1, .success("New shoes."))
      #expect(controller.field.before == expected)
    }
  }

  @Test func textsWaitInTheirOrder() {
    delivery.began(1)
    delivery.left()
    delivery.began(2)
    delivery.left()
    delivery.finished(1, .success("First."))
    delivery.finished(2, .success("Second."))
    #expect(delivery.waiting == ["First.", "Second."])
    delivery.insertWaiting()
    #expect(controller.field.before == "First.")
  }

  @Test func aSecondDictationGoesWhereItBegan() {
    delivery.began(1)
    delivery.left()
    delivery.began(2)
    delivery.finished(1, .success("First."))
    delivery.finished(2, .success("Second."))
    #expect(controller.field.before == "Second.")
    #expect(delivery.waiting == ["First."])
  }

  @Test func saysWhenThereIsNoText() {
    delivery.began(1)
    delivery.finished(1, .success(""))
    #expect(delivery.last == .nothingHeard)
    delivery.began(2)
    #expect(delivery.last == nil)
    delivery.left()
    delivery.finished(2, .success(""))
    #expect(delivery.last == nil, "the next app shows that nothing was heard in this one")
    delivery.began(3)
    delivery.finished(3, .failure(CancellationError()))
    #expect(delivery.last == .failed("CancellationError()"))
    #expect(controller.field.before == "")
  }
}

private final class FakeController: UIInputViewController {
  let field = FakeField()
  var isShown = true
  override var textDocumentProxy: any UITextDocumentProxy { field }
}

private final class FakeField: NSObject, UITextDocumentProxy {
  nonisolated(unsafe) var number: UUID? = UUID()
  var before = "", after = ""
  var returnKeyType = UIReturnKeyType.default
  var keyboardType = UIKeyboardType.default

  func insertText(_ text: String) { before += text }
  func deleteBackward() { before.removeLast() }
  var hasText: Bool { !before.isEmpty }
  var documentContextBeforeInput: String? { before }
  var documentContextAfterInput: String? { after }
  var selectedText: String? { nil }
  var documentInputMode: UITextInputMode? { nil }
  /// iOS says that this always exists, but in some apps it does not.
  var documentIdentifier: UUID { number! }
  override func value(forKey key: String) -> Any? { key == "documentIdentifier" ? number : super.value(forKey: key) }
  func adjustTextPosition(byCharacterOffset offset: Int) {}
  func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
  func unmarkText() {}
}
