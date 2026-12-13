import XCTest

/// Uses the keyboard as a person does. script/simulator has switched it on before. There is no speech model yet.
final class KeyboardTests: KeyboardTestCase {
  func testOneBigButtonAndNoLetters() {
    showKeyboard(in: app, field: openTryField())
    let keyboard = app.otherElements["keyboard"]
    let frame = keyboard.frame
    let button = keyboard.buttons["microphone"].frame
    XCTAssertGreaterThan(button.width * button.height, frame.width * frame.height / 3)
    waitForStatus("The speech model does not work: it is missing.", in: app)
    for key in ["delete", "microphone", "return", "try again"] { XCTAssertTrue(keyboard.buttons[key].isHittable, key) }
    XCTAssertEqual(keyboard.buttons.count, 4, "a key nobody asked for")

    app.buttons["microphone"].tap()
    waitForButton("Listening", in: app)
    XCTAssertEqual(keyboard.frame, frame, "the height changes while listening")
    app.buttons["microphone"].tap()
    waitForButton("Dictate", in: app)
    XCTAssertEqual(keyboard.frame, frame, "the height changes after listening")
  }

  func testDeleteAndReturnChangeTheField() {
    let field = openTryField()
    showKeyboard(in: app, field: field)
    field.typeText("abc")
    app.buttons["delete"].tap()
    app.buttons["return"].tap()
    XCTAssertEqual(field.value as? String, "ab\n")

    field.typeText("0123456789")
    app.buttons["delete"].press(forDuration: 2)
    XCTAssertLessThan((field.value as? String ?? "").count, 5, "delete does not repeat while it is held")
  }

  func testRecordsInMessagesWhileOurAppIsNotRunning() throws {
    app.terminate()
    showKeyboard(in: messages, field: openMessageField())

    let before = try events().count
    messages.buttons["microphone"].tap()
    waitForButton("Listening", in: messages)
    messages.buttons["microphone"].tap()
    waitForButton("Dictate", in: messages)
    waitForStatus("The speech model does not work: it is missing.", in: messages)
    XCTAssertEqual(app.state, .notRunning)

    let new = try waitForEvent("mic.closed", after: before)
    XCTAssertEqual(new.map(\.event).filter { $0.hasPrefix("mic.") }, ["mic.start", "mic.opened", "mic.first_sound", "mic.stop", "mic.closed"])
    let closed = try XCTUnwrap(new.last { $0.event == "mic.closed" })
    XCTAssertEqual(closed.reason, "stopped")
    XCTAssertGreaterThan(closed.loudest ?? 0, 0.01, "in a simulator, WebKit supplies a tone")
  }

  /// iOS reports these three in different ways, see ViewsOnScreen.swift.
  func testLeavingTheKeyboardReleasesTheMicrophone() throws {
    showKeyboard(in: app, field: openTryField())
    try listen(in: app) { app.buttons["Next keyboard"].tap() }
    app.buttons["Next keyboard"].tap()  // back to ours, in a new view of the same process
    try listen(in: app) { XCUIDevice.shared.press(.home) }
    showKeyboard(in: app, field: openTryField())
    try listen(in: app) { app.terminate() }
  }

  func testSwipingTheKeyboardAwayReleasesTheMicrophone() throws {
    showKeyboard(in: messages, field: openMessageField())
    try listen(in: messages) {
      let conversation = messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
      conversation.press(forDuration: 0.05, thenDragTo: messages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
    }
  }

  private func listen(in host: XCUIApplication, until leave: () -> Void) throws {
    XCTAssertTrue(host.buttons["microphone"].waitForExistence(timeout: 10))
    host.buttons["microphone"].tap()
    waitForButton("Listening", in: host)
    let before = try events().count
    leave()
    let new = try waitForEvent("mic.closed", after: before)
    // WebKit also closes a microphone that nobody can see. The keyboard must not rely on that.
    XCTAssertEqual(new.first { $0.event == "mic.stop" }?.reason, "hidden")
  }
}

/// script/test runs this by itself, after it has switched Full Access off.
final class NoFullAccessTests: KeyboardTestCase {
  func testSaysWhereToTurnItOn() {
    showKeyboard(in: app, field: openTryField())
    app.buttons["microphone"].tap()
    waitForButton("Not possible", in: app, timeout: 10)
    XCTAssertTrue(app.staticTexts["status"].label.contains("Full Access"))
  }
}
