import XCTest

/// Speaks a recorded sentence into the keyboard and looks for its text. script/test puts the recording and the speech
/// model in place.
///
/// `SPEECH` holds the words of the recording, in capital letters and without punctuation.
final class DictationTests: KeyboardTestCase {
  private let spoken = ProcessInfo.processInfo.environment["SPEECH"] ?? ""
  private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

  /// The proof that the whole thing works: our app is not running, and the text is in somebody else's app.
  func testWritesWhatWasSaidIntoMessages() throws {
    app.terminate()
    let field = openEmptyField()
    let before = try events().count
    let shown = dictate(seconds: 9)
    XCTAssertGreaterThanOrEqual(shown.count, 3, "the text does not grow while the operator speaks: \(shown)")

    waitForWords(spoken, in: field)
    XCTAssertEqual(messages.staticTexts["status"].label, field.value as? String, "the keyboard shows something else")
    XCTAssertFalse(messages.buttons["insert"].exists, "the text could be inserted twice")
    XCTAssertEqual(app.state, .notRunning)

    let new = try waitForEvent("text.inserted", after: before)
    XCTAssertEqual(new.last { $0.event == "text.ready" }?.words, spoken.split(separator: " ").count)
    XCTAssertEqual(new.last { $0.event == "text.inserted" }?.field_known, true, "iOS does not say which field this is")
    let written = try eventText().uppercased()
    for word in Set(spoken.split(separator: " ")) where word.count > 6 {
      XCTAssertFalse(written.contains(word), "a spoken word is in the events: \(word)")
    }
  }

  func testTextWaitsWhileAnotherKeyboardIsInUse() throws {
    let globe = messages.buttons["Next keyboard"]
    try leaveWhileDictating(leave: globe.tap, comeBack: globe.tap)
  }

  func testTextWaitsWhileTheOperatorIsOnTheHomeScreen() throws {
    try leaveWhileDictating(leave: { XCUIDevice.shared.press(.home) }, comeBack: home.icons["Messages"].firstMatch.tap)
  }

  private func leaveWhileDictating(leave: @escaping () -> Void, comeBack: () -> Void) throws {
    let field = openEmptyField()
    let before = try events().count
    _ = dictate(seconds: 9, end: leave)
    _ = try waitForEvent("mic.closed", after: before)  // who is back within half a second has not left
    comeBack()
    checkThatTheTextWaits(for: field, in: messages)
  }

  /// The keyboard stays and goes on recording, so only iOS's number of the field shows the difference.
  func testTextWaitsWhenAnotherFieldIsChosen() {
    let contacts = XCUIApplication(bundleIdentifier: "com.apple.MobileAddressBook")
    contacts.terminate()
    contacts.launch()
    contacts.buttons["Add"].firstMatch.tap()
    let first = contacts.textFields["First name"], second = contacts.textFields["Last name"]
    showKeyboard(in: contacts, field: first)
    waitForModel(in: contacts)
    _ = dictate(in: contacts, seconds: 9, end: second.tap)
    contacts.buttons["microphone"].tap()
    checkThatTheTextWaits(for: second, in: contacts)
    XCTAssertTrue(isEmpty(first), "the text went into the first field")
  }

  /// Words that were spoken somewhere else are not lost, and they do not appear where nobody expects them.
  private func checkThatTheTextWaits(for field: XCUIElement, in host: XCUIApplication) {
    let insert = host.buttons["insert"], status = host.staticTexts["status"]
    XCTAssertTrue(insert.waitForExistence(timeout: 30), "nobody offers the text: \(status.label)")
    XCTAssertEqual(words(status.label), spoken)
    XCTAssertTrue(isEmpty(field), "the text came by itself")
    // Back from the Home Screen, a tap in Messages can wait for minutes until Xcode believes that nothing moves there.
    let place = CGVector(dx: insert.frame.midX, dy: insert.frame.midY)
    home.coordinate(withNormalizedOffset: .zero).withOffset(place).tap()
    waitForWords(spoken, in: field)
    XCTAssertFalse(insert.exists, "the text could be inserted twice")
  }

  /// Shows our keyboard in an empty message.
  private func openEmptyField() -> XCUIElement {
    let field = openMessageField()
    showKeyboard(in: messages, field: field)
    if !isEmpty(field), let left = field.value as? String {  // by an earlier test
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: left.count))
    }
    waitForModel(in: messages)
    return field
  }

  private func waitForModel(in host: XCUIApplication) {
    XCTAssertFalse(spoken.isEmpty, "run the tests with script/test")
    waitForStatus("Tap and speak.", in: host, timeout: 60)
  }

  /// Returns the texts that were shown meanwhile. Ends with a tap on the button, if nobody wants something else.
  private func dictate(in host: XCUIApplication? = nil, seconds: TimeInterval, end: (() -> Void)? = nil) -> [String] {
    let host = host ?? messages
    let button = host.buttons["microphone"], status = host.staticTexts["status"]
    button.tap()
    waitForButton("Listening", in: host)
    var shown: [String] = []
    let stop = Date(timeIntervalSinceNow: seconds)
    while Date.now < stop {
      let text = status.label
      if text != shown.last { shown.append(text) }
    }
    (end ?? button.tap)()
    return shown
  }

  private func isEmpty(_ field: XCUIElement) -> Bool { [nil, "", field.placeholderValue].contains(field.value as? String) }

  /// Equal words also mean that the text is there once.
  private func waitForWords(_ expected: String, in field: XCUIElement) {
    let reached = expectation(for: NSPredicate { [self] _, _ in
      MainActor.assumeIsolated { words(field.value as? String ?? "") == expected }
    }, evaluatedWith: nil)
    if XCTWaiter().wait(for: [reached], timeout: 30) != .completed { XCTFail("the field says: \(field.value ?? "nothing")") }
  }

  private func words(_ text: String) -> String { text.uppercased().filter { $0.isLetter || $0 == " " || $0 == "'" } }
}
