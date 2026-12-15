import Testing
import UIKit
import YatCore

/// The words of a dictation go to the cursor while the operator speaks, and stand in a text field once at the end.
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
  func typesWhileTheOperatorSpeaks(field: UUID?) async throws {
    controller.field.number = field
    controller.field.before = "Hello"
    let id = begin(1)
    hear(1, id, "And good", "And good buy", "And good buy")
    #expect(controller.field.before == "Hello and good buy")
    try end(1, id, "And goodbye.")
    #expect(controller.field.before == "Hello and goodbye.")
    try await aMoment()
    #expect(delivery.offer == nil)
    #expect(journal.waiting().isEmpty)
  }

  @Test func insertsAtTheEndWhatNobodyHasTypedYet() async throws {
    let id = begin(1)
    try end(1, id, "Yes.")
    #expect(controller.field.before == "Yes.")
    try await aMoment()
    #expect(journal.waiting().isEmpty)
  }

  /// Apple's dictation does the same.
  @Test func theWordsFollowTheCursor() throws {
    let id = begin(1)
    hear(1, id, "My name is", "My name is", "My name is")
    let first = controller.field.before
    controller.field.number = UUID()
    controller.field.before = ""
    hear(1, id, "My name is Ann Lee", "My name is Ann Lee")
    try end(1, id, "My name is Ann Lee.")
    #expect(first == "My name is")
    #expect(controller.field.before == "Ann Lee.")
  }

  enum Change: CaseIterable { case leftAndBack, gone, otherField }

  @Test(arguments: Change.allCases)
  func keepsTheTextWhenTheOperatorIsSomewhereElse(change: Change) async throws {
    let id = begin(1)
    switch change {
    case .leftAndBack: delivery.left()
    case .gone: controller.isShown = false
    case .otherField: controller.field.number = UUID()
    }
    try end(1, id, "First.")
    #expect(controller.field.before == "", "the text came by itself")

    controller.isShown = true
    delivery.refresh()
    #expect(delivery.offer == Delivery.Offer(id: id, text: "First."))
    delivery.insert()
    #expect(controller.field.before == "First.")
    #expect(delivery.offer == nil)
    #expect(journal.waiting().map(\.isClaimed) == [true], "if iOS ends the keyboard now, the text is lost")
    try await aMoment()
    #expect(delivery.offer == nil)
    #expect(journal.waiting().isEmpty, "the next keyboard offers it again")
  }

  @Test func completesTheTextWhenTheOperatorIsBack() async throws {
    let id = begin(1)
    hear(1, id, "See you", "See you")
    controller.isShown = false
    delivery.left()
    try end(1, id, "See you tomorrow.")
    #expect(controller.field.before == "See you")
    controller.isShown = true
    controller.field.before = ""  // iOS can tell a moment later what is in the field
    delivery.refresh()
    #expect(delivery.offer?.id == id)
    controller.field.before = "See you"
    delivery.refresh()
    #expect(controller.field.before == "See you tomorrow.")
    #expect(delivery.offer == nil, "a tap would insert the text twice")
    try await aMoment()
    #expect(delivery.offer == nil)
    #expect(journal.waiting().isEmpty)
  }

  /// Two messages can begin with the same words.
  @Test func aWaitingTextStaysOutOfTheNextDictation() throws {
    let first = begin(1)
    hear(1, first, "I will come", "I will come")
    delivery.left()
    try end(1, first, "I will come later.")
    controller.field.number = UUID()
    controller.field.before = ""
    let second = begin(2)
    hear(2, second, "I will come", "I will come")
    delivery.refresh()  // the keyboard does this every two seconds
    #expect(controller.field.before == "I will come")
    try end(2, second, "I will come tomorrow.")
    #expect(controller.field.before == "I will come tomorrow.")
  }

  /// iOS has ended the process that typed the first words.
  @Test func completesWhatAnotherKeyboardHasBegun() async throws {
    let id = begin(1)
    hear(1, id, "See you", "See you")
    try store("See you tomorrow.", id)
    let next = Delivery(events: Events(process: "test", in: folder), journal: journal) { [controller] in controller }
    next.refresh()
    #expect(controller.field.before == "See you tomorrow.")
  }

  @Test func elsewhereItOffersOnlyWhatIsMissing() throws {
    let id = begin(1)
    hear(1, id, "See you", "See you", "See you")
    controller.field.before = ""  // sent
    hear(1, id, "See you Then I", "See you Then I")
    delivery.left()
    controller.field.before = "Another field"
    try end(1, id, "See you. Then I go home.")
    #expect(delivery.offer?.text == "Then I go home.")
    delivery.insert()
    #expect(controller.field.before == "Another field then I go home.")
  }

  @Test func noticesThatTheMessageWasSent() {
    let id = begin(1)
    #expect(!delivery.wasSent(1), "an empty field at the start is no sent message")
    hear(1, id, "Yes", "Yes")
    #expect(!delivery.wasSent(1))  // the field has changed, so the keyboard asks
    let number = controller.field.number
    (controller.field.number, controller.field.before) = (UUID(), "")
    #expect(!delivery.wasSent(1), "the operator has only tapped into another field")
    controller.field.number = number
    #expect(!delivery.wasSent(2))
    #expect(delivery.wasSent(1))
  }

  /// Many apps close their text field with the message. The whole text has another sign or word, but nobody needs it.
  @Test(arguments: [("See you tomorrow.", nil), ("See you. Bye.", "Bye.")] as [(String, String?)])
  func doesNotOfferWhatWasSent(text: String, offered: String?) throws {
    let id = begin(1)
    hear(1, id, "See yo tomorrow", "See yo tomorrow")
    if offered != nil { hear(1, id, "See you", "See you") }
    #expect(!delivery.wasSent(1))
    controller.field.before = ""
    #expect(delivery.wasSent(1))
    delivery.left()
    try end(1, id, text)
    #expect(delivery.offer?.text == offered)
  }

  @Test func aCancelTakesTheWordsBack() throws {
    controller.field.before = "Hello"
    let id = begin(1)
    hear(1, id, "And good", "And good")
    delivery.cancelled(1)
    #expect(controller.field.before == "Hello")
    hear(1, id, "And goodbye", "And goodbye")
    #expect(controller.field.before == "Hello", "words of a cancelled dictation appear")
    delivery.ended(1, .dropped)
    #expect(controller.field.before == "Hello")
    #expect(delivery.offer == nil && delivery.note == nil)
  }

  /// ✕ can come a moment after the dictation has ended by itself. Then its text is already on the way.
  @Test func aTextThatComesAfterACancelIsGone() async throws {
    let id = begin(1)
    hear(1, id, "And good", "And good")
    delivery.cancelled(1)
    try end(1, id, "And goodbye.")
    try await aMoment()
    #expect(controller.field.before == "" && delivery.offer == nil)
  }

  /// What was sent is gone, or stands in the line above.
  @Test func aCancelTakesOnlyTheWordsInThisLine() {
    let id = begin(1)
    hear(1, id, "Hi Ann", "Hi Ann", "Hi Ann")
    controller.field.before += "\n"
    hear(1, id, "Hi Ann, how are", "Hi Ann, how are")
    #expect(controller.field.before == "Hi Ann\nhow are")
    delivery.cancelled(1)
    #expect(controller.field.before == "Hi Ann\n")
  }

  /// iOS drops an edit without an error while it takes the keyboard away.
  @Test(arguments: [true, false], [true, false])
  func offersATextAgainThatMayNotHaveArrived(isBack: Bool, isTapped: Bool) async throws {
    let id = begin(1)
    if isTapped { delivery.left() }
    controller.field.isDeaf = !isTapped
    try end(1, id, "First.")
    if isTapped {
      controller.field.isDeaf = true
      delivery.insert()
    }
    try await Task.sleep(for: .milliseconds(20))
    if isBack { delivery.left() } else { controller.isShown = false }
    try await aMoment()
    #expect(delivery.offer == Delivery.Offer(id: id, text: "First."))
  }

  @Test func insertsNothingThatAnotherKeyboardInserts() throws {
    let id = begin(1)
    try store("First.", id)
    #expect(journal.claim(id))
    delivery.ended(1, .text(id, "First."))
    #expect(controller.field.before == "")
    #expect(delivery.offer?.text == "First.")
    let events = try String(contentsOf: folder.folder("events").appending(path: "test.jsonl"), encoding: .utf8)
    #expect(events.contains("text.waits"))
  }

  /// What is on screen can be two seconds old.
  @Test func aTapInsertsNothingThatAnotherKeyboardHasJustInserted() throws {
    let id = UUID()
    try store("First.", id)
    delivery.refresh()
    #expect(delivery.offer?.id == id)
    journal.finish(id)
    delivery.insert()
    #expect(controller.field.before == "")
    #expect(delivery.offer == nil)
  }

  @Test func withoutAKeyboardATextWaits() throws {
    let id = begin(1)
    controller.isShown = false
    try end(1, id, "First.")
    delivery.insert()
    #expect(delivery.offer?.text == "First.")
  }

  @Test func textsWaitInTheirOrder() async throws {
    for (number, text) in ["First.", "Second.", "Third."].enumerated() {
      let id = begin(number)
      delivery.left()
      try end(number, id, text)
    }
    #expect(delivery.offer?.text == "First.")
    delivery.discard()
    #expect(delivery.offer?.text == "Second.")
    delivery.insert()
    #expect(controller.field.before == "Second.")
    try await aMoment()
    #expect(delivery.offer?.text == "Third.")
    #expect(journal.waiting().map(\.text) == ["Third."])
  }

  @Test func aSecondDictationGoesBehindTheFirst() throws {
    let first = begin(1)
    hear(1, first, "First", "First")
    let second = begin(2)
    try end(1, first, "First.")
    hear(2, second, "And second", "And second")
    try end(2, second, "And second.")
    #expect(controller.field.before == "First. And second.")
  }

  @Test func theTextFitsTheField() throws {
    for (number, (after, returnKey, keyboard, expected)) in ([
      ("", .default, .default, "New shoes."), (" for me", .default, .default, "New shoes"),
      ("", .send, .default, "New shoes."), ("", .next, .default, "New shoes"), ("", .search, .default, "New shoes"),
      ("", .default, .URL, "New shoes"),
    ] as [(String, UIReturnKeyType, UIKeyboardType, String)]).enumerated() {
      controller.field.before = ""
      controller.field.after = after
      controller.field.returnKeyType = returnKey
      controller.field.keyboardType = keyboard
      let id = begin(number)
      hear(number, id, "New shoe", "New shoes")
      try end(number, id, "New shoes.")
      #expect(controller.field.before == expected)
    }
  }

  /// Typed words would take the place of the selected ones, and a correction would then delete something else.
  @Test func aSelectionIsReplacedOnlyAtTheEnd() throws {
    controller.field.selected = "old words"
    let id = begin(1)
    hear(1, id, "New words", "New words")
    #expect(controller.field.before == "")
    try end(1, id, "New words.")
    #expect(controller.field.before == "New words.")
  }

  @Test func saysWhenThereIsNoText() async throws {
    let id = begin(1)
    hear(1, id, "Hm", "Hm")
    delivery.ended(1, .nothingHeard)
    #expect(delivery.note == .nothingHeard)
    #expect(controller.field.before == "", "a wrong guess stays")
    _ = begin(2)
    #expect(delivery.note == nil)
    delivery.left()
    delivery.ended(2, .nothingHeard)
    #expect(delivery.note == nil, "the next app shows that nothing was heard in this one")
    _ = begin(3)
    delivery.ended(3, .dropped)
    #expect(delivery.note == nil)
    delivery.ended(0, .failed(CancellationError()))
    #expect(delivery.note == .failed("CancellationError()"))
    try end(0, UUID(), "It was read after all.")
    #expect(delivery.note == nil)
    _ = begin(4)
    delivery.ended(4, .nothingHeard)
    try await Task.sleep(for: .seconds(1.4))
    #expect(delivery.note == nil, "it stays for ever")
    delivery.ended(0, .failed(CancellationError()))
    delivery.left()
    #expect(delivery.note == nil)
  }

  // MARK: With a preview

  @Test func aPreviewKeepsTheGuessesOutOfTheField() async throws {
    controller.field.before = "Hello"
    let id = begin(1, showsPreview: true)
    #expect(delivery.preview?.isEmpty == true)
    hear(1, id, "And good", "And good buy", "And good buy")
    #expect(delivery.preview?.settled == "And good")
    #expect(delivery.preview?.open == "buy")
    #expect(controller.field.before == "Hello")
    #expect(!delivery.wasSent(1))
    try end(1, id, "And goodbye.")
    #expect(controller.field.before == "Hello and goodbye.")
    try await aMoment()
    #expect(journal.waiting().isEmpty)
    _ = begin(2)
    #expect(delivery.preview == nil, "the words of the last dictation stand beside the next one")
  }

  /// The text needs a moment, and the operator looks at the field already.
  @Test func aStopTypesWhatThePreviewShows() async throws {
    controller.field.before = "Hello"
    let id = begin(1, showsPreview: true)
    hear(1, id, "And good", "And good buy", "And good buy")
    delivery.stopped(1)
    #expect(controller.field.before == "Hello and good buy")
    hear(1, id, "And goodbye", "And goodbye")  // from a read that had begun before
    try end(1, id, "And goodbye.")
    #expect(controller.field.before == "Hello and goodbye.")
    try await aMoment()
    #expect(journal.waiting().isEmpty)
  }

  /// iOS can end the keyboard before the text is there. The next one completes it.
  @Test func whatAStopHasTypedIsCompletedLater() throws {
    let id = begin(1, showsPreview: true)
    hear(1, id, "See you", "See you")
    delivery.stopped(1)
    #expect(controller.field.before == "See you")
    let next = Delivery(events: Events(process: "test", in: folder), journal: journal) { [controller] in controller }
    try store("See you tomorrow.", id)
    next.refresh()
    #expect(controller.field.before == "See you tomorrow.")
  }

  /// Thrown away, and then an impatient tap.
  @Test func aStopTypesNothingThatWasCancelled() {
    let id = begin(1, showsPreview: true)
    hear(1, id, "See you", "See you")
    delivery.cancelled(1)
    delivery.stopped(1)
    #expect(controller.field.before == "")
  }

  @Test func aStopWithoutWordsTypesNothing() throws {
    let id = begin(1, showsPreview: true)
    delivery.stopped(1)
    #expect(controller.field.before == "")
    try end(1, id, "Yes.")
    #expect(controller.field.before == "Yes.")
  }

  /// None of the words stands in the first field, so nothing is torn apart.
  @Test func aPreviewedTextGoesWhereTheCursorIs() throws {
    let id = begin(1, showsPreview: true)
    hear(1, id, "My name is", "My name is")
    controller.field.number = UUID()
    controller.field.before = "Dear Ann,"
    try end(1, id, "My name is Lee.")
    #expect(controller.field.before == "Dear Ann, my name is Lee.")
    #expect(delivery.offer == nil)
  }

  @Test(arguments: [true, false])
  func aPreviewedTextWaitsWhenTheOperatorHasLeft(isSameField: Bool) async throws {
    let id = begin(1, showsPreview: true)
    hear(1, id, "See you", "See you")
    delivery.left()
    if !isSameField { controller.field.number = UUID() }
    try end(1, id, "See you tomorrow.")
    delivery.refresh()
    #expect(controller.field.before == "", "nobody knows whether it belongs here")
    #expect(delivery.offer?.text == "See you tomorrow.")
    delivery.insert()
    #expect(controller.field.before == "See you tomorrow.")
  }

  @Test func aCancelledPreviewLeavesTheFieldAlone() {
    controller.field.before = "Hello"
    let id = begin(1, showsPreview: true)
    hear(1, id, "And good", "And good")
    delivery.cancelled(1)
    delivery.ended(1, .dropped)
    #expect(controller.field.before == "Hello")
  }

  /// The text of the first can come while somebody speaks already again.
  @Test func thePreviewBelongsToTheNewestDictation() throws {
    let first = begin(1, showsPreview: true)
    hear(1, first, "First", "First")
    let second = begin(2, showsPreview: true)
    hear(1, first, "First things", "First things")
    #expect(delivery.preview?.isEmpty == true)
    hear(2, second, "Second", "Second")
    #expect(delivery.preview?.open == "Second")
    try end(1, first, "First.")
    #expect(delivery.preview?.open == "Second")
    try end(2, second, "Second.")
    #expect(controller.field.before == "First. Second.")
  }

  // MARK: While iOS swaps the field

  /// iOS does that on another thread, and who reads the field meanwhile can end the keyboard.
  @Test func nobodyTouchesTheFieldMeanwhile() throws {
    let id = begin(1)
    hear(1, id, "See you", "See you")
    delivery.fieldWillChange(of: controller)
    controller.uses = 0
    hear(1, id, "See you soon", "See you soon")
    #expect(!delivery.wasSent(1))
    delivery.stopped(1)
    try end(1, id, "See you tomorrow.")
    let next = begin(2)
    hear(2, next, "And then", "And then")
    delivery.cancelled(2)
    delivery.ended(2, .dropped)
    delivery.refresh()
    delivery.insert()
    #expect(controller.uses == 0)
    #expect(journal.waiting().map(\.isClaimed) == [false], "if iOS ends the keyboard now, the text is lost")
    delivery.fieldDidChange(of: controller)
    #expect(controller.field.before == "See you tomorrow.")
    #expect(delivery.offer == nil, "a tap would insert the text twice")
  }

  @Test func theDictationGoesOnAfterwards() {
    delivery.fieldWillChange(of: controller)
    let id = begin(1)
    delivery.fieldDidChange(of: controller)
    hear(1, id, "See you", "See you")
    #expect(controller.field.before == "See you")
  }

  /// The operator is back, and nobody speaks.
  @Test func aTextThatWaitsDoesNotTouchItEither() throws {
    let id = begin(1)
    hear(1, id, "See you", "See you")
    controller.isShown = false
    delivery.left()
    try end(1, id, "See you tomorrow.")
    controller.isShown = true
    delivery.fieldWillChange(of: controller)
    controller.uses = 0
    delivery.refresh()
    #expect(controller.uses == 0 && delivery.offer?.id == id)
    delivery.fieldDidChange(of: controller)
    delivery.refresh()
    #expect(controller.field.before == "See you tomorrow.")
  }

  /// iOS promises that it says when it is done. Nothing may wait for that for good.
  @Test func goesOnWhenIOSForgetsToSayThatItIsDone() async throws {
    let id = begin(1)
    delivery.fieldWillChange(of: controller)
    try end(1, id, "Yes.")
    #expect(controller.field.before == "")
    try await Task.sleep(for: .seconds(1.3))
    #expect(controller.field.before == "Yes.")
    #expect(!delivery.isFieldChanging)
  }

  /// iOS can tell an older view about its field while a newer one is in use.
  @Test func waitsForTheFieldsOfAllViews() {
    let (older, id) = (FakeController(), begin(1))
    for controller in [older, controller] { delivery.fieldWillChange(of: controller) }
    delivery.fieldDidChange(of: older)
    hear(1, id, "Yes", "Yes")
    #expect(controller.field.before == "")
    delivery.fieldDidChange(of: controller)
    hear(1, id, "Yes", "Yes")
    #expect(controller.field.before == "Yes")
  }

  // MARK: Helpers

  private func begin(_ number: Int, showsPreview: Bool = false) -> UUID {
    delivery.began(number, showsPreview: showsPreview)
    let id = UUID()
    try? journal.append([0], to: id)
    return id
  }

  private func hear(_ number: Int, _ id: UUID, _ guesses: String...) {
    for guess in guesses { delivery.heard(number, id, guess) }
  }

  private func store(_ text: String, _ id: UUID) throws {
    try journal.append([0], to: id)
    try journal.store(text, for: id)
  }

  private func end(_ number: Int, _ id: UUID, _ text: String) throws {
    try store(text, id)
    delivery.ended(number, .text(id, text))
  }

  private func aMoment() async throws { try await Task.sleep(for: Delivery.arrival * 2) }
}

private final class FakeController: UIInputViewController {
  let field = FakeField()
  var isShown = true
  /// How often somebody has asked for the field.
  var uses = 0
  override var textDocumentProxy: any UITextDocumentProxy {
    uses += 1
    return field
  }
}

final class FakeField: NSObject, UITextDocumentProxy {
  nonisolated(unsafe) var number: UUID? = UUID()
  var before = "", after = ""
  var selected: String?
  /// As while iOS takes the keyboard away.
  var isDeaf = false
  var returnKeyType = UIReturnKeyType.default
  var keyboardType = UIKeyboardType.default

  func insertText(_ text: String) {
    if !isDeaf { (before, selected) = (before + text, nil) }
  }
  func deleteBackward() { if !isDeaf { before.removeLast() } }
  var hasText: Bool { !(before + after).isEmpty }
  var documentContextBeforeInput: String? { before }
  var documentContextAfterInput: String? { after }
  var selectedText: String? { selected }
  var documentInputMode: UITextInputMode? { nil }
  /// iOS says that this always exists, but in some apps it does not.
  var documentIdentifier: UUID { number! }
  override func value(forKey key: String) -> Any? { key == "documentIdentifier" ? number : super.value(forKey: key) }
  func adjustTextPosition(byCharacterOffset offset: Int) {}
  func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
  func unmarkText() {}
}
