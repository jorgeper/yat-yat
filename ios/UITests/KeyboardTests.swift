import XCTest

/// Uses the keyboard as a person does. script/simulator has switched it on before, and script/test has put the speech
/// model in place, because without one the keyboard does not record. A recorded sentence takes the place of the microphone.
final class KeyboardTests: KeyboardTestCase {
  // The first two open Messages and not our own app: when the app that contains the keyboard opens again on a simulated
  // iPhone Duo, iOS 27.2 ends the keyboard with an error inside ExtensionFoundation. A keyboard with a single key and
  // nothing of ours shows the same.

  func testOneRowThatNeverChangesItsHeight() {
    showKeyboard(in: messages, field: openMessageField())
    let keyboard = messages.otherElements["keyboard"], frame = keyboard.frame
    let left = (isDuo ? ["next keyboard"] : []) + ["hide keyboard", "dictate"]
    XCTAssertEqual(keys(of: keyboard), left + ["delete", "return"])

    messages.buttons["dictate"].tap()
    waitForKey("Listening", in: messages)
    XCTAssertEqual(keys(of: keyboard), left + ["cancel", "return"])
    XCTAssertEqual(keyboard.frame, frame, "the height changes while it listens")

    messages.buttons["cancel"].tap()
    XCTAssertTrue(messages.buttons["undo"].appears(within: 5), "a cancelled dictation cannot come back")
    XCTAssertEqual(keys(of: keyboard), left + ["undo", "delete", "return"])
    XCTAssertEqual(keyboard.frame, frame, "the height changes after listening")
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
    messages.buttons["dictate"].tap()
    waitForKey("Listening", in: messages)
    messages.buttons["dictate"].tap()

    let new = try waitForEvent("mic.closed", after: before)
    XCTAssertEqual(
      new.map(\.event).filter { $0.hasPrefix("mic.") }, ["mic.start", "mic.opened", "mic.first_sound", "mic.stop", "mic.closed"])
    let closed = try XCTUnwrap(new.last { $0.event == "mic.closed" })
    XCTAssertEqual(closed.reason, "stopped")
    XCTAssertGreaterThan(closed.loudest ?? 0, 0.01, "this is silence")
    XCTAssertEqual(app.state, .notRunning)
  }

  // MARK: Leaving

  /// iOS reports these three in different ways, see ViewsOnScreen.swift.
  func testLeavingTheKeyboardReleasesTheMicrophone() throws {
    let field = openMessageField()
    showKeyboard(in: messages, field: field)
    // On the Duo, the globe is one of our keys.
    try listen(in: messages, reason: isDuo ? "globe" : "hidden", until: messages.buttons["Next keyboard"].tap)
    showKeyboard(in: messages, field: field)  // in a new view of the same process
    try listen(in: messages, until: leaveApp)
    showKeyboard(in: messages, field: openMessageField())
    try listen(in: messages, until: messages.terminate)
  }

  /// The home button does nothing on a simulated Duo. For the keyboard, another app is the same.
  private func leaveApp() {
    if isDuo { XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate() } else { XCUIDevice.shared.press(.home) }
  }

  func testSwipingTheKeyboardAwayReleasesTheMicrophone() throws {
    showKeyboard(in: messages, field: openMessageField())
    try listen(in: messages) {
      let conversation = messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
      conversation.press(forDuration: 0.05, thenDragTo: messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
    }
  }

  private func listen(in host: XCUIApplication, reason: String = "hidden", until leave: () -> Void) throws {
    XCTAssertTrue(host.buttons["dictate"].appears(within: 10))
    host.buttons["dictate"].tap()
    waitForKey("Listening", in: host)
    let before = try events().count
    leave()
    let new = try waitForEvent("mic.closed", after: before)
    // WebKit also closes a microphone that nobody can see. The keyboard must not rely on that.
    XCTAssertEqual(new.first { $0.event == "mic.stop" }?.reason, reason)
  }

  /// iOS makes a new view each time and keeps the old ones. If their keys stayed, the memory would run out one day.
  func testOldViewsHaveNoKeys() throws {
    let field = openTryField()
    showKeyboard(in: app, field: field)
    let before = try events().count
    for _ in 0..<5 {
      app.buttons["Next keyboard"].tap()
      XCTAssertTrue(app.keys["space"].appears(within: 5), "our keyboard does not go away")
      showKeyboard(in: app, field: field)
    }
    let views = try events().dropFirst(before).compactMap(\.views)
    XCTAssertGreaterThanOrEqual(views.count, 5)
    XCTAssertLessThanOrEqual(views.max() ?? 0, 2, "old views still have their keys: \(views)")
  }
}

/// script/test runs this by itself, after it has switched Full Access off.
final class NoFullAccessTests: KeyboardTestCase {
  func testSaysWhereToTurnItOn() {
    showKeyboard(in: app, field: openTryField())
    app.buttons["dictate"].tap()
    waitForKey("Full Access off", in: app, timeout: 15)
    let text = app.buttons["dictate"].value as? String ?? ""
    XCTAssertTrue(text.contains("Settings, Apps, YatYat, Keyboards"), text)
  }
}
