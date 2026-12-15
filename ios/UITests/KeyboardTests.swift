import XCTest

/// Uses the keyboard as a person does. script/simulator has switched it on before, and script/test has put the speech
/// model in place, because without one the keyboard does not record. A recorded sentence takes the place of the microphone.
final class KeyboardTests: KeyboardTestCase {
  // Most open Messages and not our own app: when the app that contains the keyboard opens again on a simulated iPhone Duo,
  // iOS 27.2 ends the keyboard with an error inside ExtensionFoundation. A keyboard with a single key and nothing of ours
  // shows the same.

  func testTheKeysMakeRoomForTheVoice() throws {
    showKeyboard(in: messages, field: openMessageField())
    let keyboard = messages.otherElements["keyboard"], bottom = keyboard.frame.maxY
    let all = (isDuo ? ["next keyboard"] : []) + ["emoji", "dictate", "delete", "return"]
    let height = messages.frame.width < 410 ? 51.0 : 60, edge = isDuo ? 7 : 6.67
    let first = messages.buttons[all[0]].frame, last = messages.buttons["return"].frame
    XCTAssertEqual(first.minX, edge, accuracy: 0.4, "Apple's first key begins elsewhere")
    XCTAssertEqual(messages.frame.width - last.maxX, edge, accuracy: 0.4, "Apple's last key ends elsewhere")
    XCTAssertEqual(last.height, messages.frame.width < 410 ? 43 : 45, accuracy: 0.4)
    for showsPreview in [true, false] {
      try choose { $0["live_transcription"] = showsPreview }
      XCTAssertEqual(keys(of: keyboard), all)
      XCTAssertEqual(keyboard.frame.height, height, accuracy: 0.5)

      try startDictation(in: messages)
      XCTAssertEqual(keys(of: keyboard), ["cancel", "stop"])
      XCTAssertEqual(keyboard.frame.height, height + (showsPreview ? 55 : 0), accuracy: showsPreview ? 5 : 0.5)
      XCTAssertEqual(keyboard.frame.maxY, bottom, accuracy: 0.5, "the key that stops moves away from the thumb")
      XCTAssertEqual(messages.staticTexts["preview"].exists, showsPreview)

      try cancelDictation(in: messages)
      XCTAssertTrue(messages.buttons["dictate"].appears(within: 5), "the keys do not come back")
      XCTAssertEqual(keys(of: keyboard), all)
    }
  }

  /// A wide key to dictate, and the others one tap or one swipe away.
  func testTheOtherKeysAreOnASecondPage() throws {
    try choose { $0["layout"] = "pages" }
    let field = openMessageField()
    showKeyboard(in: messages, field: field)
    let keyboard = messages.otherElements["keyboard"], globe = isDuo ? ["next keyboard"] : []
    let first = globe + ["dictate", "more keys"], second = globe + ["back", "emoji", "settings", "delete", "return"]
    func expect(_ names: [String], line: UInt = #line) {
      // While the keys slide, those of both pages are there.
      XCTAssertTrue(wait(upTo: 3) { keyboard.buttons.count == names.count }, "there are too many or too few keys", line: line)
      XCTAssertEqual(keys(of: keyboard), names, line: line)
    }
    expect(first)
    messages.buttons["more keys"].tap()
    expect(second)
    messages.buttons["emoji"].tap()
    let emoji = keyboard.staticTexts["😀"].firstMatch
    XCTAssertTrue(emoji.appears(within: 5), "there are no emoji")
    emoji.tap()
    XCTAssertTrue(wait(upTo: 3) { field.value as? String == "😀" }, "the field says: \(field.value ?? "nothing")")
    messages.buttons["delete"].tap()
    XCTAssertTrue(wait(upTo: 3) { field.value as? String != "😀" }, "nobody can delete it")
    messages.buttons["back"].tap()
    expect(first)
    XCTAssertFalse(emoji.exists, "the emoji stay although the key that takes them away is gone")

    messages.buttons["more keys"].swipeLeft()
    expect(second)
    messages.buttons["return"].swipeLeft()  // there is nothing on that side
    messages.buttons["delete"].swipeRight()  // who holds it and slips wants to delete
    expect(second)
    for key in ["return", "settings"] {
      if !messages.buttons["back"].exists { messages.buttons["more keys"].tap() }
      messages.buttons[key].swipeRight()
      expect(first)
    }
    XCTAssertEqual(messages.state, .runningForeground, "a swipe is a tap, too")
    XCTAssertFalse((field.value as? String ?? "").contains("\n"), "a swipe is a tap, too")

    try startDictation(in: messages)
    try cancelDictation(in: messages)
    XCTAssertTrue(messages.buttons["dictate"].appears(within: 5), "the keys do not come back")
    expect(first)

    messages.buttons["more keys"].tap()
    expect(second)
    messages.buttons["settings"].tap()
    XCTAssertTrue(app.navigationBars["Preferences"].waitForExistence(timeout: 15), "the app does not open its preferences")

    showKeyboard(in: app, field: openTryField())  // the setup lies on the preferences, and goes away for them
    app.buttons["more keys"].tap()
    Thread.sleep(forTimeInterval: 1.2)  // so long this key ignores taps
    app.buttons["settings"].tap()
    XCTAssertTrue(tryField.waitForNonExistence(timeout: 5), "in the setup, the key does nothing")
    XCTAssertTrue(app.navigationBars["Preferences"].exists)
  }

  /// Without the emoji key, a dictation can begin at the left edge, above iOS's globe. There ✕ comes up, and whoever taps
  /// the same place again wants to stop.
  func testATapWhereItBeganThrowsNothingAway() throws {
    try XCTSkipIf(isDuo, "our own globe is there")
    try choose { $0["layout"] = "noEmoji" }
    let field = openMessageField()
    showKeyboard(in: messages, field: field)
    let key = messages.buttons["dictate"].frame  // the key itself is gone while somebody speaks
    let start = messages.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: key.minX + 35, dy: key.midY))
    let question = messages.staticTexts["Tap ✕ again to discard"], before = try events().count
    start.doubleTap()  // many do that, and the second tap may neither end anything nor ask
    _ = try waitForEvent("mic.first_sound", after: before)
    Thread.sleep(forTimeInterval: 1)
    start.doubleTap()
    XCTAssertTrue(question.appears(within: 1), "nothing asks, or the second tap is an answer")
    XCTAssertTrue(wait(upTo: 4) { !question.exists }, "the question stays")
    XCTAssertTrue(messages.buttons["stop"].exists, "the words are gone")
    withoutWaiting {
      start.tap()
      Thread.sleep(forTimeInterval: 0.9)  // the keyboard can see the first tap a little later than this test
      start.tap()
    }
    XCTAssertTrue(messages.buttons["dictate"].appears(within: 5), "nobody can cancel")
    let new = try waitForEvent("mic.closed", after: before)
    XCTAssertEqual(new.filter { $0.event == "mic.stop" }.map(\.reason), ["cancelled"])
    Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(try events().dropFirst(before).contains { $0.event == "text.ready" }, "the words were kept")
  }

  func testTheEmojiKeyOpensAPicker() {
    let field = openMessageField()
    showKeyboard(in: messages, field: field)
    let keyboard = messages.otherElements["keyboard"], key = messages.buttons["emoji"]
    let emoji = keyboard.staticTexts["😀"].firstMatch  // there is a second one under the last used
    let (place, height) = (key.frame, keyboard.frame.height)
    key.tap()
    XCTAssertTrue(emoji.appears(within: 5), "there are no emoji")
    XCTAssertEqual(key.frame, place, "the key moves away from the finger")
    emoji.tap()
    XCTAssertTrue(wait(upTo: 3) { field.value as? String == "😀" }, "the field says: \(field.value ?? "nothing")")
    messages.buttons["delete"].tap()
    XCTAssertTrue(wait(upTo: 3) { field.value as? String != "😀" }, "nobody can delete it")
    key.tap()
    XCTAssertTrue(wait(upTo: 3) { !emoji.exists && keyboard.frame.height == height }, "the picker stays")
  }

  /// What the keys are called, from left to right.
  private func keys(of keyboard: XCUIElement) -> [String] {
    let keys = keyboard.buttons.allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
    XCTAssertEqual(Set(keys.map { "\($0.frame.minY), \($0.frame.height)" }).count, 1, "this is more than one row")
    // For a moment, new keys ignore the second tap of a quick finger.
    for key in keys { XCTAssertTrue(wait(upTo: 2) { key.isHittable }, "nobody can touch \(key.identifier)") }
    return keys.map(\.identifier)
  }

  func testDeleteAndReturnChangeTheField() {
    let field = openTryField()
    showKeyboard(in: app, field: field)
    field.typeText("abc")
    app.buttons["delete"].tap()
    app.buttons["return"].tap()
    XCTAssertTrue(wait(upTo: 3) { field.value as? String == "ab\n" }, "the field says: \(field.value ?? "nothing")")

    field.typeText("0123456789")
    app.buttons["delete"].press(forDuration: 2)
    XCTAssertLessThan((field.value as? String ?? "").count, 5, "delete does not repeat while it is held")
  }

  func testRecordsInMessagesWhileOurAppIsNotRunning() throws {
    app.terminate()
    showKeyboard(in: messages, field: openMessageField())
    let before = try events().count
    try startDictation(in: messages)
    Thread.sleep(forTimeInterval: 1)  // the recorded sentence begins with a pause
    messages.buttons["stop"].tap()

    let new = try waitForEvent("mic.closed", after: before)
    XCTAssertEqual(
      new.map(\.event).filter { $0.hasPrefix("mic.") }, ["mic.start", "mic.opened", "mic.first_sound", "mic.stop", "mic.closed"])
    let closed = try XCTUnwrap(new.last { $0.event == "mic.closed" })
    XCTAssertEqual(closed.reason, "stopped")
    XCTAssertGreaterThan(closed.loudest ?? 0, 0.01, "this is silence")
    XCTAssertEqual(app.state, .notRunning)
    _ = try waitForEvent("text.ready", after: before)  // or the keyboard would offer these words in the next test
  }

  /// First the model has to be downloaded. Then iOS has to get it ready, and after every update once more. That takes a
  /// minute on an iPhone, and some seconds on a Mac.
  func testThereAreNoKeysBeforeTheModelIsReady() throws {
    showKeyboard(in: messages, field: openMessageField())
    try endProcess(currentProcess())
    try deletePreparedModel()
    try takeTheModelAway()
    let report = #"{"at": 0, "readyModel": "v3, an older version"}"#
    try Data(report.utf8).write(to: folder("settings").appending(path: "keyboard.json"))

    showKeyboard(in: messages, field: openMessageField(), isReady: false)
    XCTAssertEqual(setupLine(in: messages).label, "One-time setup, open Yat Yat to finish it")
    try checkThereAreNoKeys(in: messages)

    try bringTheModelBack()
    XCTAssertTrue(setupLine("One-time setup, please wait", in: messages).appears(within: 10), "it does not see that the model is there")
    try checkThereAreNoKeys(in: messages)
    XCTAssertTrue(messages.buttons["dictate"].waitForExistence(timeout: 60), "the keys do not come")
    XCTAssertFalse(setupLine(in: messages).exists)
  }

  /// iOS keeps what it has prepared in a folder of the keyboard, which is next to the shared one.
  private func deletePreparedModel() throws {
    let containers = try folder("../../../../Data/PluginKitPlugin").standardizedFileURL
    let caches = try FileManager.default.contentsOfDirectory(at: containers, includingPropertiesForKeys: nil).map {
      $0.appending(path: "Library/Caches/com.yatyat.mobile.keyboard/com.apple.e5rt.e5bundlecache")
    }.filter { FileManager.default.fileExists(atPath: $0.path) }
    XCTAssertFalse(caches.isEmpty, "nothing is prepared")
    for cache in caches { try FileManager.default.removeItem(at: cache) }
  }

  // MARK: Leaving

  /// iOS reports these in different ways, see ViewsOnScreen.swift.
  func testLeavingTheKeyboardReleasesTheMicrophone() throws {
    app.launchArguments = ["-setupComplete", "YES"]  // its pages have no keyboard
    app.launch()  // the first time, XCTest installs our app again, and iOS ends the keyboard for that
    let globe = messages.buttons["Next keyboard"]
    showKeyboard(in: messages, field: openMessageField())
    if !isDuo {  // there, the globe is one of our keys, and it is not there while somebody speaks
      try listen(in: messages, until: globe.tap)
      globe.tap()  // back to ours, in a new view of the same process
    }
    try listen(in: messages, until: leaveApp)
    showKeyboard(in: messages, field: openMessageField())
    try listen(in: messages, until: app.launch)  // without a keyboard
    showKeyboard(in: messages, field: openMessageField())
    try listen(in: messages, until: messages.terminate)
    try endProcess(currentProcess())  // it still reads these words, and would offer them in the next test
  }

  /// When another app starts, iOS often forgets to take our view away. After the way back, it would drop what that view
  /// types, and nobody would know why.
  func testTypingArrivesAfterTheWayBack() throws {
    for _ in 0..<3 {
      let field = openTryField()
      showKeyboard(in: app, field: field)
      messages.terminate()
      messages.launch()
      Thread.sleep(forTimeInterval: 3)  // so long iOS takes to put our app to sleep
      withoutWaiting {
        app.activate()
        XCTAssertTrue(app.buttons["return"].appears(within: 8), "our keyboard does not come back")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["return"].tap()
        XCTAssertTrue(wait(upTo: 3) { field.value as? String == "\n" }, "the field says: \(field.value ?? "nothing")")
      }
    }
  }

  func testSwipingTheKeyboardAwayReleasesTheMicrophone() throws {
    showKeyboard(in: messages, field: openMessageField())
    try listen(in: messages) {
      let conversation = messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
      conversation.press(forDuration: 0.05, thenDragTo: messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
    }
    try endProcess(currentProcess())  // as above
  }

  private func listen(in host: XCUIApplication, until leave: () -> Void) throws {
    XCTAssertTrue(host.buttons["dictate"].appears(within: 10))
    try startDictation(in: host)
    let before = try events().count
    leave()
    let new = try waitForEvent("mic.closed", after: before)
    // WebKit also closes a microphone that nobody can see, and the keyboard must not rely on that. But a simulator with much
    // to do can stop the keyboard before it has noticed. Then the page misses its signs of life, which is meant for that.
    let reasons = [new.first { $0.event == "mic.stop" }?.reason, new.last { $0.event == "mic.closed" }?.reason]
    XCTAssertTrue(reasons.contains("hidden") || reasons.contains("no sign of life"), "\(reasons)")
  }

  // MARK: Memory

  /// iOS makes a new view each time and keeps the old ones. If their keys stayed, the memory would run out one day.
  func testOldViewsHaveNoKeys() throws {
    let views = try openAgain(5).compactMap(\.views)
    XCTAssertGreaterThanOrEqual(views.count, 5)
    XCTAssertLessThanOrEqual(views.max() ?? 0, 2, "old views still have their keys: \(views)")
  }

  /// At first iOS fills its caches, which took about 20 to 34 openings in the runs seen. After that, the memory
  /// stayed the same for 300 openings. A leak goes on growing until the end.
  func testManyOpeningsNeedNoMoreMemory() throws {
    try XCTSkipUnless(isDuo, "once is enough, and script/test has the time for it on the iPhone Duo")
    let used = try openAgain(60).filter { $0.event == "keyboard.hidden" }.compactMap(\.used_mb)
    XCTAssertEqual(used.count, 60)
    let (before, end) = (used[40..<50].sorted()[5], used[50..<60].sorted()[5])
    XCTAssertLessThan(end, before + 0.7, "\(used)")
  }

  /// Changes to Apple's keyboard and back. Returns what ours has written meanwhile.
  private func openAgain(_ times: Int) throws -> ArraySlice<Event> {
    let field = openTryField()
    showKeyboard(in: app, field: field)
    let before = try events().count
    for _ in 0..<times {
      app.buttons["Next keyboard"].tap()
      XCTAssertTrue(app.keys["space"].appears(within: 5), "our keyboard does not go away")
      showKeyboard(in: app, field: field)
    }
    return try events().dropFirst(before)
  }
}

/// script/test runs this by itself, after it has switched Full Access off.
final class NoFullAccessTests: KeyboardTestCase {
  /// Only an open keyboard can see it, so the setup opens ours by itself.
  func testTheSetupAndTheKeyboardSayWhatIsMissing() throws {
    try endProcess(currentProcess())
    try? FileManager.default.removeItem(at: folder("settings").appending(path: "keyboard.json"))
    app.launchArguments = ["-setup", "list"]
    app.launch()
    showKeyboard(in: app, isReady: false)
    XCTAssertEqual(setupLine(in: app).label, "One-time setup, allow Full Access")
    try checkThereAreNoKeys(in: app)
    let hint = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Turn on Full Access'")).firstMatch
    XCTAssertTrue(hint.appears(within: 15), "the setup believes a keyboard without Full Access")
    XCTAssertTrue(app.buttons["Open Settings"].isHittable, "the keyboard hides the only button")
  }
}
