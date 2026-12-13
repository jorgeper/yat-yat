import Testing
import UIKit
import YatCore

/// A text goes into the field where the dictation began, or nowhere until the operator says so.
@MainActor
struct DeliveryTests {
  private let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
  private let controller = FakeController()
  private let journal: Journal
  private let delivery: Delivery

  init() {
    journal = Journal(folder)
    delivery = Delivery(events: Events(process: "test", in: folder), journal: journal) { [controller] in
      controller.isShown ? controller : nil
    }
  }

  @Test(arguments: [UUID(), nil])
  func insertsWhereTheDictationBegan(field: UUID?) async throws {
    controller.field.number = field
    controller.field.before = "Hello"
    delivery.began(1)
    try end(1, "And goodbye.")
    #expect(controller.field.before == "Hello and goodbye.")
    #expect(delivery.last == .inserted("And goodbye."))
    try await aMoment()
    #expect(delivery.waiting.isEmpty)
    #expect(journal.waiting().isEmpty)
    delivery.left()
    #expect(delivery.last == nil, "the next app shows what was said in this one")
  }

  enum Change: CaseIterable { case leftAndBack, gone, otherField }

  @Test(arguments: Change.allCases)
  func keepsTheTextWhenTheOperatorIsSomewhereElse(change: Change) async throws {
    delivery.began(1)
    switch change {
    case .leftAndBack: delivery.left()
    case .gone: controller.isShown = false
    case .otherField: controller.field.number = UUID()
    }
    try end(1, "First.")
    #expect(controller.field.before == "", "the text came by itself")
    #expect(waiting == ["First."])

    controller.isShown = true
    delivery.insert()
    #expect(controller.field.before == "First.")
    #expect(waiting.isEmpty)
    #expect(journal.waiting().map(\.isClaimed) == [true], "if iOS ends the keyboard now, the text is lost")
    try await aMoment()
    #expect(waiting.isEmpty)
    #expect(journal.waiting().isEmpty, "the next keyboard offers it again")
  }

  @Test func withoutAKeyboardATextWaits() throws {
    controller.isShown = false
    delivery.began(1)
    try end(1, "First.")
    delivery.insert()
    #expect(waiting == ["First."])
  }

  /// iOS drops a text without an error while it takes the keyboard away.
  @Test(arguments: [true, false], [true, false])
  func offersATextAgainThatMayNotHaveArrived(isBack: Bool, isTapped: Bool) async throws {
    delivery.began(1)
    if isTapped { delivery.left() }
    try end(1, "First.")
    if isTapped { delivery.insert() }
    if isBack { delivery.left() } else { controller.isShown = false }
    try await aMoment()
    #expect(waiting == ["First."])
    #expect(delivery.waiting.first?.isClaimed == true)
  }

  @Test func insertsNothingThatAnotherKeyboardInserts() throws {
    delivery.began(1)
    let id = UUID()
    try store("First.", id)
    #expect(journal.claim(id))
    delivery.ended(1, .text(id, "First."))
    #expect(controller.field.before == "")
    #expect(waiting == ["First."])
    let events = try String(contentsOf: folder.folder("events").appending(path: "test.jsonl"), encoding: .utf8)
    #expect(events.contains("text.waits"))
  }

  @Test func findsWhatAnotherKeyboardHasLeftBehind() throws {
    try store("First.", UUID())
    #expect(waiting.isEmpty)
    delivery.refresh()
    #expect(waiting == ["First."])
  }

  @Test func theTextFitsTheField() throws {
    for (number, (after, returnKey, keyboard, expected)) in ([
      ("", .default, .default, "New shoes."), (" for me", .default, .default, "New shoes"),
      ("", .search, .default, "New shoes"), ("", .default, .URL, "New shoes"),
    ] as [(String, UIReturnKeyType, UIKeyboardType, String)]).enumerated() {
      controller.field.before = ""
      controller.field.after = after
      controller.field.returnKeyType = returnKey
      controller.field.keyboardType = keyboard
      delivery.began(number)
      try end(number, "New shoes.")
      #expect(controller.field.before == expected)
    }
  }

  /// What is on screen can be two seconds old.
  @Test(arguments: [true, false])
  func aTapInsertsNothingThatAnotherKeyboardHasJustInserted(isConfirmed: Bool) throws {
    let id = UUID()
    try store("First.", id)
    delivery.refresh()
    #expect(journal.claim(id))
    if isConfirmed { journal.finish(id) }
    delivery.insert()
    #expect(controller.field.before == "")
    #expect(delivery.waiting.map(\.isClaimed) == (isConfirmed ? [] : [true]), "the operator decides, now that they know")
  }

  @Test func textsWaitInTheirOrder() async throws {
    for (number, text) in ["First.", "Second.", "Third."].enumerated() {
      delivery.began(number)
      delivery.left()
      try end(number, text)
    }
    #expect(waiting == ["First.", "Second.", "Third."])
    delivery.discard()
    delivery.insert()
    #expect(controller.field.before == "Second.")
    #expect(waiting == ["Third."])
    try await aMoment()
    #expect(waiting == ["Third."])
    #expect(journal.waiting().map(\.text) == ["Third."])
  }

  @Test func aSecondDictationGoesWhereItBegan() throws {
    delivery.began(1)
    delivery.left()
    delivery.began(2)
    try end(1, "First.")
    try end(2, "Second.")
    #expect(controller.field.before == "Second.")
    #expect(waiting.first == "First.")
  }

  @Test func theLastTextCanBeInsertedAgain() async throws {
    delivery.insert()
    #expect(controller.field.before == "")
    delivery.began(1)
    try end(1, "First.")
    try await aMoment()
    controller.field.before = ""  // as if the app had dropped it
    delivery.insert()
    #expect(controller.field.before == "First.")
  }

  @Test func saysWhenThereIsNoText() {
    delivery.began(1)
    delivery.ended(1, .nothingHeard)
    #expect(delivery.last == .nothingHeard)
    delivery.began(2)
    #expect(delivery.last == nil)
    delivery.left()
    delivery.ended(2, .nothingHeard)
    #expect(delivery.last == nil, "the next app shows that nothing was heard in this one")
    delivery.began(3)
    delivery.ended(3, .dropped)
    #expect(delivery.last == nil)
    delivery.ended(0, .failed(CancellationError()))
    #expect(delivery.last == .failed("CancellationError()"))
    #expect(controller.field.before == "")
  }

  // MARK: Helpers

  private var waiting: [String] { delivery.waiting.map(\.text) }

  private func store(_ text: String, _ id: UUID) throws {
    try journal.append([0], to: id)
    try journal.store(text, for: id)
  }

  private func end(_ dictation: Int, _ text: String) throws {
    let id = UUID()
    try store(text, id)
    delivery.ended(dictation, .text(id, text))
  }

  private func aMoment() async throws { try await Task.sleep(for: .milliseconds(50)) }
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
