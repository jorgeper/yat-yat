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
  func testWritesIntoMessagesWhileSomebodySpeaks() throws {
    app.terminate()
    let field = openEmptyField()
    let before = try events().count
    let shown = dictate(into: field, seconds: 9)
    XCTAssertGreaterThanOrEqual(shown.count, 3, "the text does not grow while the operator speaks: \(shown)")
    XCTAssertFalse(shown.contains { words($0).count > spoken.count + 10 }, "words are there twice: \(shown)")

    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
    XCTAssertEqual(app.state, .notRunning)

    let new = try waitForEvent("text.inserted", after: before)
    XCTAssertEqual(new.last { $0.event == "text.ready" }?.words, spoken.split(separator: " ").count)
    XCTAssertEqual(new.last { $0.event == "text.inserted" }?.field_known, true, "iOS does not say which field this is")
    let written = try eventText().uppercased()
    for word in Set(spoken.split(separator: " ")) where word.count > 6 {
      XCTAssertFalse(written.contains(word), "a spoken word is in the events: \(word)")
    }
  }

  /// Nobody stops a dictation before tapping "Send". What is sent must not appear again, and the microphone must close,
  /// even when the message is gone before the keyboard has guessed a second time.
  func testSendingEndsTheDictation() throws {
    let field = openEmptyField()
    let before = try events().count
    messages.buttons["dictate"].tap()
    XCTAssertTrue(wait(upTo: 15) { !isEmpty(field) }, "no words appear")
    let sent = words(field.value as? String ?? "").split(separator: " ")
    messages.buttons["sendButton"].tap()
    let new = try waitForEvent("mic.closed", after: before)
    XCTAssertEqual(new.last { $0.event == "mic.stop" }?.reason, "sent")
    waitForKey("Dictate", in: messages)
    let left = isEmpty(field) ? "" : words(field.value as? String ?? "")
    XCTAssertFalse(sent.isEmpty)
    XCTAssertTrue(left.isEmpty || !left.hasPrefix(sent.prefix(2).joined(separator: " ")), "the message is there again: \(left)")
    expectNoOffer(in: messages)
  }

  func testTheTextCompletesItselfAfterTheHomeScreen() throws {
    let field = openEmptyField()
    try leaveWhileDictating(into: field) { XCUIDevice.shared.press(.home) }
    home.icons["Messages"].firstMatch.tap()
    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
  }

  /// iOS likes to end a keyboard that nobody sees. That is no reason for a pause.
  func testTheTextCompletesItselfAfterAnotherKeyboard() throws {
    let field = openEmptyField()
    try leaveWhileDictating(into: field, globe.tap)
    try endProcess(currentProcess())
    showKeyboard(in: messages, field: field)
    waitForWords(spoken, in: field)
    XCTAssertEqual(try events().last { $0.event == "process.start" }?.endings, 0)
  }

  /// In another app, only the operator knows whether the text belongs there.
  func testATextWaitsInAnotherApp() throws {
    let field = openEmptyField()
    // In the middle of the sentence. At its end, all words could stand in the field already.
    try leaveWhileDictating(into: field, seconds: 5) { XCUIDevice.shared.press(.home) }
    let other = openTryField()
    showKeyboard(in: app, field: other)
    let accept = app.buttons["accept"]
    XCTAssertTrue(accept.waitForExistence(timeout: 30), "nobody offers the text")
    let offered = words(accept.label.replacing("Insert", with: "")).trimmingCharacters(in: .whitespaces)
    let whole = offered.split(separator: " ").dropLast()  // the last word can be cut off
    XCTAssertGreaterThan(whole.count, 5)
    XCTAssertTrue(spoken.hasPrefix(whole.joined(separator: " ")), "the keyboard offers: \(offered)")
    XCTAssertEqual(other.value as? String, "", "the text came by itself")
    Thread.sleep(forTimeInterval: 0.5)  // the keyboard ignores taps on a key that has just appeared
    accept.doubleTap()
    waitForWords(offered, in: other)
    expectNoOffer(in: app)
  }

  func testWordsSurviveWhenIOSEndsTheKeyboardWhileItRecords() throws {
    try endTheKeyboard { field, process in _ = dictate(into: field, seconds: 9) { self.endProcess(process) } }
  }

  func testWordsSurviveWhenIOSEndsTheKeyboardWhileItReads() throws {
    try endTheKeyboard { field, process in
      let before = (try? events().count) ?? 0
      endSoon { [self] in (try? events())?.dropFirst(before).last?.event == "mic.closed" ? process : nil }
      _ = dictate(into: field, seconds: 9)
    }
  }

  /// iOS does this when it needs memory, without a word to anybody.
  private func endTheKeyboard(_ end: (XCUIElement, pid_t?) -> Void) throws {
    let field = openEmptyField()
    let start = try events().count
    globe.tap()
    _ = try waitForEvent("keyboard.hidden", after: start)
    showKeyboard(in: messages, field: field)  // from here on, an ending counts again
    let old = try folder("journal").appending(path: "\(UUID().uuidString).done")
    try Data().write(to: old)
    try FileManager.default.setAttributes([.modificationDate: Date.now - 8 * 86_400], ofItemAtPath: old.path)

    let before = try events().count
    try end(field, currentProcess())
    showKeyboard(in: messages, field: field)  // iOS has put Apple's in its place
    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
    XCTAssertFalse(FileManager.default.fileExists(atPath: old.path), "spoken words stay for ever")

    let new = try events().dropFirst(before).filter { ["process.start", "text.ready"].contains($0.event) }
    XCTAssertEqual(new.map(\.event), ["process.start", "text.ready"], "the first process had read the sound already")
    XCTAssertEqual(new.first?.endings, 1)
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
    let key = messages.buttons["dictate"]
    func isPaused() -> Bool { key.exists && (key.value as? String ?? "").hasPrefix("Try again") }
    for _ in 0..<40 where !isPaused() {
      Thread.sleep(forTimeInterval: 1.5)
      if !key.exists { (globe.exists ? globe : field).tap() }  // iOS has put Apple's keyboard in its place, or none at all
    }
    XCTAssertTrue((key.value as? String ?? "").contains("ended the keyboard twice"), "\(key.value ?? "nothing")")
    key.tap()
    waitForModel(in: messages)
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

  func testACancelledDictationCanComeBack() {
    let field = openEmptyField()
    field.typeText("Hello.")
    let shown = dictate(into: field, seconds: 9, end: messages.buttons["cancel"].tap)
    XCTAssertGreaterThanOrEqual(shown.count, 3)
    let gone = expectation(for: NSPredicate(format: "value == 'Hello.'"), evaluatedWith: field)
    XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the field says: \(field.value ?? "nothing")")
    Thread.sleep(forTimeInterval: 0.5)
    messages.buttons["undo"].tap()
    waitForWords("HELLO " + spoken, in: field)
  }

  /// Once the keyboard is gone, nobody can finish the text.
  func testHidingTheKeyboardFinishesTheText() throws {
    let field = openEmptyField()
    let before = try events().count
    _ = dictate(into: field, seconds: 9, end: messages.buttons["hide keyboard"].tap)
    waitForWords(spoken, in: field)
    XCTAssertTrue(messages.buttons["dictate"].waitForNonExistence(timeout: 3), "the keyboard is still there")
    XCTAssertEqual(try waitForEvent("keyboard.hidden", after: before).last { $0.event == "mic.stop" }?.reason, "hide")

    showKeyboard(in: messages, field: field)
    messages.buttons["hide keyboard"].tap()
    XCTAssertTrue(messages.buttons["dictate"].waitForNonExistence(timeout: 3), "the keyboard is still there")
  }

  /// Apple's dictation does the same: what comes after the tap goes to the new place.
  func testTheWordsFollowTheCursorIntoAnotherField() {
    let contacts = XCUIApplication(bundleIdentifier: "com.apple.MobileAddressBook")
    contacts.terminate()
    contacts.launch()
    contacts.buttons["Add"].firstMatch.tap()
    let first = contacts.textFields["First name"], second = contacts.textFields["Last name"]
    showKeyboard(in: contacts, field: first)
    waitForModel(in: contacts)
    _ = dictate(in: contacts, into: first, seconds: 5, end: second.tap)
    Thread.sleep(forTimeInterval: 4)
    contacts.buttons["dictate"].tap()
    let reached = expectation(for: NSPredicate { [self] _, _ in
      MainActor.assumeIsolated { words([first, second].map { $0.value as? String ?? "" }.joined(separator: " ")) == spoken }
    }, evaluatedWith: nil)
    if XCTWaiter().wait(for: [reached], timeout: 30) != .completed {
      XCTFail("the fields say: \(first.value ?? "nothing") | \(second.value ?? "nothing")")
    }
  }

  // MARK: Helpers

  private func leaveWhileDictating(into field: XCUIElement, seconds: TimeInterval = 9, _ leave: @escaping () -> Void) throws {
    let before = try events().count
    _ = dictate(into: field, seconds: seconds, end: leave)
    _ = try waitForEvent("mic.closed", after: before)  // who is back within a second has not left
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
    Thread.sleep(forTimeInterval: 2.5)  // for the first two seconds, the key does not say that the model is loading
    let ready = expectation(for: NSPredicate(format: "value == 'Dictate'"), evaluatedWith: host.buttons["dictate"])
    XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 60), .completed, "\(host.buttons["dictate"].value ?? "nothing")")
  }

  /// Returns what stood in the field meanwhile. Ends with a tap on the wide key, if nobody wants something else.
  private func dictate(
    in host: XCUIApplication? = nil, into field: XCUIElement, seconds: TimeInterval, end: (() -> Void)? = nil
  ) -> [String] {
    let host = host ?? messages
    let key = host.buttons["dictate"]
    key.tap()
    waitForKey("Listening", in: host)
    var shown: [String] = []
    let stop = Date(timeIntervalSinceNow: seconds)
    while Date.now < stop {
      let text = field.value as? String ?? ""
      if text != shown.last { shown.append(text) }
    }
    (end ?? key.tap)()
    return shown
  }

  /// The text is the app's and the key is the keyboard's, so one can change a moment before the other.
  private func expectNoOffer(in host: XCUIApplication) {
    XCTAssertTrue(host.buttons["accept"].waitForNonExistence(timeout: 2), "the text could be inserted twice")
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
