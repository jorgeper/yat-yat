import XCTest

/// Speaks a recorded sentence into the keyboard and looks for its text. script/test puts the recording and the speech
/// model in place.
///
/// `SPEECH` holds the words of the recording, in capital letters and without punctuation.
final class DictationTests: KeyboardTestCase {
  private let spoken = ProcessInfo.processInfo.environment["SPEECH"] ?? ""
  private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

  /// They wait for the moment to end the keyboard, see `endSoon`.
  private var watchers: [Thread] = []

  override func tearDown() async throws {
    for watcher in watchers { watcher.cancel() }  // after a failed test, they would end the keyboard of the next one
    try await super.tearDown()
  }

  /// What a failed test has left behind would make the next one fail, too.
  override func setUp() async throws {
    try await super.setUp()
    for name in ["journal", "endings"] {
      let files = try? FileManager.default.contentsOfDirectory(at: folder(name), includingPropertiesForKeys: nil)
      for file in files ?? [] { try? FileManager.default.removeItem(at: file) }
    }
  }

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

  func testTextWaitsWhileTheOperatorIsOnTheHomeScreen() throws {
    let field = openEmptyField()
    try leaveWhileDictating { XCUIDevice.shared.press(.home) }
    home.icons["Messages"].firstMatch.tap()
    checkThatTheTextWaits(for: field, in: messages)
  }

  /// iOS likes to end a keyboard that nobody sees. That is no reason for a pause.
  func testTextWaitsWhileAnotherKeyboardIsInUse() throws {
    let field = openEmptyField()
    try leaveWhileDictating(globe.tap)
    try endProcess(currentProcess())
    showKeyboard(in: messages, field: field)
    checkThatTheTextWaits(for: field, in: messages)
    XCTAssertEqual(try events().last { $0.event == "process.start" }?.endings, 0)
  }

  private func leaveWhileDictating(_ leave: @escaping () -> Void) throws {
    let before = try events().count
    _ = dictate(seconds: 9, end: leave)
    _ = try waitForEvent("mic.closed", after: before)  // who is back within half a second has not left
  }

  func testWordsSurviveWhenIOSEndsTheKeyboardWhileItRecords() throws {
    try endTheKeyboard { process in _ = dictate(seconds: 9) { self.endProcess(process) } }
  }

  /// Twice in a row is no accident. Then the keyboard leaves the model alone until the operator wants another try.
  func testPausesWhenIOSEndsTheKeyboardTwiceWhileItLoads() throws {
    let field = openMessageField()
    try endProcess(currentProcess())  // iOS likes to use it again, and it has the model already
    let before = try events().count
    for earlier in 0...1 {
      endSoon { [self] in
        let starts = (try? events())?.dropFirst(before).filter { $0.event == "process.start" } ?? []
        guard starts.count > earlier, let process = starts[earlier].process else { return nil }
        return isLoading(process) ? process : nil
      }
    }
    field.tap()
    let tryAgain = messages.buttons["try again"]
    for _ in 0..<12 where !tryAgain.waitForExistence(timeout: 5) {
      (globe.exists ? globe : field).tap()  // iOS has put Apple's keyboard in its place, or none at all
    }
    XCTAssertTrue(messages.staticTexts["status"].label.contains("ended the keyboard twice"), messages.staticTexts["status"].label)
    tryAgain.tap()
    waitForModel(in: messages)
  }

  func testWordsSurviveWhenIOSEndsTheKeyboardWhileItReads() throws {
    let before = try events().count
    try endTheKeyboard { process in
      endSoon { [self] in (try? events())?.dropFirst(before).last?.event == "mic.closed" ? process : nil }
      _ = dictate(seconds: 9)
    }
  }

  /// Before a keyboard loads the model, it writes its number down, and takes it out again afterwards.
  nonisolated private func isLoading(_ process: pid_t) -> Bool {
    let note = try? String(contentsOf: folder("endings").appending(path: "keyboard.json"), encoding: .utf8)
    return note?.contains("\"process\":\(process)") == true
  }

  /// Ends the process that `choose` names, as soon as it names one. A tap in a test would come too late.
  private func endSoon(_ choose: @escaping @Sendable () -> pid_t?) {
    let watcher = Thread { [self] in
      while !Thread.current.isCancelled {
        if let process = choose() { return endProcess(process) }
        usleep(20_000)
      }
    }
    watchers.append(watcher)
    watcher.start()
  }

  /// iOS does this when it needs memory, without a word to anybody.
  private func endTheKeyboard(_ end: (pid_t?) -> Void) throws {
    let field = openEmptyField()
    let start = try events().count
    globe.tap()
    _ = try waitForEvent("keyboard.hidden", after: start)
    showKeyboard(in: messages, field: field)  // from here on, an ending counts again
    let old = try folder("journal").appending(path: "\(UUID().uuidString).done")
    try Data().write(to: old)
    try FileManager.default.setAttributes([.modificationDate: Date.now - 8 * 86_400], ofItemAtPath: old.path)

    let before = try events().count
    end(try currentProcess())
    showKeyboard(in: messages, field: field)  // iOS has put Apple's in its place
    checkThatTheTextWaits(for: field, in: messages)
    XCTAssertFalse(FileManager.default.fileExists(atPath: old.path), "spoken words stay for ever")

    let new = try events().dropFirst(before).filter { ["process.start", "text.ready"].contains($0.event) }
    XCTAssertEqual(new.map(\.event), ["process.start", "text.ready"], "the first process had read the sound already")
    XCTAssertEqual(new.first?.endings, 1)
  }

  func testACancelledDictationCanComeBack() {
    let field = openEmptyField()
    _ = dictate(seconds: 9, end: messages.buttons["cancel"].tap)
    waitForStatus("Cancelled.", in: messages)
    XCTAssertTrue(isEmpty(field))
    messages.buttons["undo"].tap()
    waitForWords(spoken, in: field)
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
    Thread.sleep(forTimeInterval: 0.5)  // the keyboard ignores taps on a button that has just appeared
    home.coordinate(withNormalizedOffset: .zero).withOffset(place).doubleTap()
    waitForWords(spoken, in: field)
    XCTAssertFalse(insert.exists, "the text could be inserted twice")
  }

  private var globe: XCUIElement { messages.buttons["Next keyboard"] }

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
