import XCTest

/// Speaks a recorded sentence into the keyboard and looks for its text. script/test puts the recording and the speech
/// model in place.
///
/// `SPEECH` holds the words of the recording, in capital letters and without punctuation.
final class DictationTests: KeyboardTestCase {
  private let spoken = ProcessInfo.processInfo.environment["SPEECH"] ?? ""

  /// They wait for the moment to end the keyboard, see `endSoon`.
  private var watchers: [Thread] = []

  override func tearDown() async throws {
    for watcher in watchers { watcher.cancel() }  // after a failed test, they would end the keyboard of the next one
    try await super.tearDown()
  }

  /// The proof that the whole thing works: our app is not running, the keyboard shows the words, and the text ends up in
  /// somebody else's app, in one piece.
  func testShowsTheWordsAndWritesTheTextIntoMessages() throws {
    try choose(preview)
    app.terminate()
    let field = openEmptyField()
    let before = try events().count
    let shown = try dictate(into: field, seconds: 9)
    XCTAssertEqual(shown.field.count, 1, "the field changes while the operator speaks: \(shown.field)")
    expectToGrow(shown.preview)

    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
    XCTAssertFalse(messages.staticTexts["preview"].exists, "the words are still in the keyboard")
    XCTAssertEqual(app.state, .notRunning)

    let effect = try XCTUnwrap(waitForEvent("effect.ended", after: before).last { $0.event == "effect.ended" })
    XCTAssertEqual(effect.preview, true)
    XCTAssertGreaterThan(effect.longest_gap_ms ?? 0, 0, "the effect has not moved")
    let new = try waitForEvent("text.inserted", after: before)
    XCTAssertEqual(new.last { $0.event == "text.ready" }?.words, spoken.split(separator: " ").count)
    XCTAssertEqual(new.last { $0.event == "text.inserted" }?.field_known, true, "iOS does not say which field this is")
    let written = try eventText().uppercased()
    for word in Set(spoken.split(separator: " ")) where word.count > 6 {
      XCTAssertFalse(written.contains(word), "a spoken word is in the events: \(word)")
    }
  }

  func testWritesIntoMessagesWhileSomebodySpeaks() throws {
    let field = openEmptyField()
    let shown = try dictate(into: field, seconds: 9)
    expectToGrow(shown.field)
    XCTAssertEqual(shown.preview, [], "the words are in the keyboard, too")
    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
  }

  /// Opening the microphone takes iOS about a second. So the keyboard does that when it appears, and not after the tap,
  /// unless the operator does not want it. After ten seconds without a tap, it lets the microphone go again.
  func testHearsFromTheMomentOfTheTap() throws {
    _ = openEmptyField()  // before the model has worked once, the microphone waits for the tap
    // XCTest needs seconds to find a key in Messages, and the keyboard keeps a prepared microphone for ten seconds only.
    // So the test learns its place here, and taps there without asking XCTest again.
    let key = messages.buttons["dictate"].frame, corner = messages.coordinate(withNormalizedOffset: .zero)
    // Ready and tapped at once; not wanted; ready, but tapped after the ten seconds for which the keyboard keeps it.
    for (isReady, pause) in [(true, 0.6), (false, 3.0), (true, 12.0)] {
      try choose { $0["keepsMicrophoneReady"] = isReady }
      let before = try events().count, field = openMessageField()  // Messages can bring the keyboard back by itself
      XCTAssertTrue(field.appears(within: 20), "no text field")
      withoutWaiting { field.tap() }
      let came = wait(upTo: 8) { (try? events().dropFirst(before).contains { $0.event == "keyboard.shown" }) ?? false }
      if !came { showKeyboard(in: messages) }  // iOS can bring Apple's keyboard first
      if isReady { _ = try waitForEvent("web.prepared", after: before) }
      Thread.sleep(forTimeInterval: pause)  // a key that has just come takes no tap for 0.35 s
      withoutWaiting { corner.withOffset(CGVector(dx: key.midX, dy: key.midY)).tap() }
      _ = try waitForEvent("mic.first_sound", after: before)
      let new = try events().dropFirst(before), opened = new.last { $0.event == "web.opened" }
      let prepared = new.last { $0.event == "web.prepared" }?.date, age = opened?.date.flatMap { at in prepared.map(at.timeIntervalSince) }
      let said = "trouble: \(opened?.trouble ?? "none"), \(age ?? 0) s after it was prepared"
      if let age, age > 10.5 {
        XCTAssertEqual(opened?.was_prepared, false, "it does not let go of the microphone, \(said)")
      } else if (age ?? 0) < 9.5 {
        XCTAssertEqual(opened?.was_prepared, isReady, said)
      }
      XCTAssertEqual(new.contains { $0.event == "web.prepared" }, isReady)
      try cancelDictation(in: messages)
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
    try leaveWhileDictating(into: field, leaveApp)
    comeBack()
    // Messages can give the same draft a new document identifier on return. Only a tap may
    // complete it then. The button must offer exactly what is missing from this draft.
    if messages.buttons["accept"].waitForExistence(timeout: 5) {
      let standing = words(field.value as? String ?? "")
      XCTAssertFalse(standing.isEmpty)
      let ending = acceptOffer(in: messages)
      XCTAssertEqual(standing + " " + ending, spoken)
    }
    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
  }

  /// No word of it stands there yet. So only the operator knows whether it still belongs there.
  func testAfterAPreviewTheTextWaitsForATap() throws {
    try choose(preview)
    let field = openEmptyField()
    try leaveWhileDictating(into: field, seconds: 4, leaveApp)
    comeBack()
    XCTAssertTrue(messages.buttons["accept"].waitForExistence(timeout: 30), "nobody offers the text")
    Thread.sleep(forTimeInterval: 1.1)  // so long these keys ignore taps
    withoutWaiting(messages.buttons["discard"].tap)
    expectNoOffer(in: messages)
    XCTAssertTrue(isEmpty(field), "the field says: \(field.value ?? "nothing")")

    // After the way back, XCTest can wait a minute before each tap, and the sentence would be over before anybody leaves.
    try withoutWaiting { try leaveWhileDictating(into: field, leaveApp) }
    comeBack()
    acceptOffer(in: messages)
    waitForWords(spoken, in: field)
    expectNoOffer(in: messages)
  }

  /// iOS likes to end a keyboard that nobody sees. That is no reason for a pause.
  func testTheTextCompletesItselfAfterAnotherKeyboard() throws {
    try XCTSkipIf(isDuo, "there, the globe is one of our keys, and it is not there while somebody speaks")
    let field = openEmptyField()
    try leaveWhileDictating(into: field, globe.tap)
    try endProcess(currentProcess())
    showKeyboard(in: messages, field: field)
    waitForWords(spoken, in: field)
    XCTAssertEqual(try events().last { $0.event == "process.start" }?.endings, 0)
  }

  /// In another app, only the operator knows whether the text belongs there. iOS shows the keyboard of that app before it
  /// takes away the one that still records.
  func testATextWaitsInAnotherApp() throws {
    let other = openTryField()
    showKeyboard(in: app, field: other)
    let field = openEmptyField()
    try withoutWaiting {
      // In the middle of the sentence. At its end, all words could stand in the field already.
      try leaveWhileDictating(into: field, seconds: 5, app.activate)
      let offered = acceptOffer(in: app) { XCTAssertEqual(other.value as? String, "", "the text came by itself") }
      let whole = offered.split(separator: " ").dropLast()  // the last word can be cut off
      XCTAssertGreaterThan(whole.count, 5)
      XCTAssertTrue(spoken.hasPrefix(whole.joined(separator: " ")), "the keyboard offers: \(offered)")
      waitForWords(offered, in: other)
      expectNoOffer(in: app)
    }
  }

  func testWordsSurviveWhenIOSEndsTheKeyboardWhileItRecords() throws {
    try endTheKeyboard { field, process in _ = try dictate(into: field, seconds: 9) { self.endProcess(process) } }
  }

  func testWordsSurviveWhenIOSEndsTheKeyboardWhileItReads() throws {
    try endTheKeyboard { field, process in
      let before = (try? events().count) ?? 0
      endSoon { [self] in (try? events())?.dropFirst(before).last?.event == "mic.closed" ? process : nil }
      _ = try dictate(into: field, seconds: 9)
    }
  }

  /// iOS does this when it needs memory, without a word to anybody.
  private func endTheKeyboard(_ end: (XCUIElement, pid_t?) throws -> Void) throws {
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
    func isPaused() -> Bool { key.exists && (key.value as? String ?? "").hasPrefix("The model did not load") }
    for _ in 0..<40 {
      if isPaused() { break }
      Thread.sleep(forTimeInterval: 1.5)
      if !key.exists { (globe.exists ? globe : field).tap() }  // iOS has put Apple's keyboard in its place, or none at all
    }
    XCTAssertTrue(isPaused(), "it loads the model again and again. The key says \(key.value ?? "nothing")")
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

  func testACancelTakesTheWordsBack() throws {
    let field = openEmptyField()
    field.typeText("Hello.")
    let shown = try dictate(into: field, seconds: 9, end: messages.buttons["cancel"].tap)
    XCTAssertGreaterThanOrEqual(shown.field.count, 3)
    let gone = expectation(for: NSPredicate(format: "value == 'Hello.'"), evaluatedWith: field)
    XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the field says: \(field.value ?? "nothing")")
    Thread.sleep(forTimeInterval: 3)
    XCTAssertEqual(field.value as? String, "Hello.", "words of a cancelled dictation come back")
  }

  /// Apple's dictation does the same: what comes after the tap goes to the new place.
  func testTheWordsFollowTheCursorIntoAnotherField() throws {
    let contacts = XCUIApplication(bundleIdentifier: "com.apple.MobileAddressBook")
    contacts.terminate()
    contacts.launch()
    contacts.buttons["Add"].firstMatch.tap()
    let first = contacts.textFields["First name"], second = contacts.textFields["Last name"]
    showKeyboard(in: contacts, field: first)
    waitForModel(in: contacts)
    _ = try dictate(in: contacts, into: first, seconds: 5) { [self] in
      // On a busy Mac, the first word can take longer.
      let hasWord = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { !self.isEmpty(first) } }, evaluatedWith: nil)
      XCTAssertEqual(XCTWaiter().wait(for: [hasWord], timeout: 10), .completed, "no word came into the first field")
      second.tap()
    }
    Thread.sleep(forTimeInterval: 4)
    contacts.buttons["stop"].tap()
    let reached = expectation(for: NSPredicate { [self] _, _ in
      MainActor.assumeIsolated { words([first, second].map { $0.value as? String ?? "" }.joined(separator: " ")) == spoken }
    }, evaluatedWith: nil)
    if XCTWaiter().wait(for: [reached], timeout: 30) != .completed {
      XCTFail("the fields say: \(first.value ?? "nothing") | \(second.value ?? "nothing")")
    }
  }

  // MARK: Helpers

  /// The other version of the live words, which shows them in the keyboard.
  private func preview(_ settings: inout [String: Any]) { settings["live_transcription"] = true }

  /// Words come while somebody speaks, and none of them is there twice.
  private func expectToGrow(_ shown: [String]) {
    XCTAssertGreaterThanOrEqual(shown.count, 3, "the words do not grow: \(shown)")
    XCTAssertFalse(shown.contains { words($0).count > spoken.count + 10 }, "words are there twice: \(shown)")
  }

  /// Waits for a text that the keyboard offers, and takes it. Returns its words.
  @discardableResult
  private func acceptOffer(in host: XCUIApplication, before: () -> Void = {}) -> String {
    let accept = host.buttons["accept"]
    XCTAssertTrue(accept.waitForExistence(timeout: 30), "nobody offers the text")
    let offered = words(accept.label.replacing("Insert", with: "")).trimmingCharacters(in: .whitespaces)
    before()
    Thread.sleep(forTimeInterval: 1.1)  // the keyboard ignores taps on a key that has just appeared
    withoutWaiting(accept.doubleTap)  // after the way back, XCTest would wait two minutes for an animation
    XCTAssertFalse(host.buttons["stop"].appears(within: 1), "the second tap has opened the microphone")
    return offered
  }

  private func leaveWhileDictating(into field: XCUIElement, seconds: TimeInterval = 9, _ leave: @escaping () -> Void) throws {
    let before = try events().count
    _ = try dictate(into: field, seconds: seconds, end: leave)
    _ = try waitForEvent("mic.closed", after: before)  // who is back within a second has not left
  }

  private func comeBack() {
    if isDuo { return withoutWaiting(messages.activate) }
    XCUIApplication(bundleIdentifier: "com.apple.springboard").icons["Messages"].firstMatch.tap()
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

  /// Returns what stood in the field and in the keyboard meanwhile. Ends with a tap on the key that stops, if nobody wants
  /// something else.
  @discardableResult
  private func dictate(
    in host: XCUIApplication? = nil, into field: XCUIElement, seconds: TimeInterval, end: (() -> Void)? = nil
  ) throws -> (field: [String], preview: [String]) {
    let host = host ?? messages, preview = host.staticTexts["preview"]
    try startDictation(in: host)
    var shown: (field: [String], preview: [String]) = ([], [])
    let hasPreview = preview.exists, end = end ?? host.buttons["stop"].tap
    let stop = Date(timeIntervalSinceNow: seconds)
    while Date.now < stop {
      let text = field.value as? String ?? ""
      if text != shown.field.last { shown.field.append(text) }
      let words = hasPreview && preview.exists ? preview.label : nil  // once the dictation is over, it is gone
      if let words, words != shown.preview.last { shown.preview.append(words) }
    }
    end()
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
