import XCTest

/// What the tests of the keyboard have in common.
///
/// `EVENTS` is the folder where the keyboard writes its events. script/test passes it.
@MainActor
class KeyboardTestCase: XCTestCase {
  let app = XCUIApplication()
  let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")

  override func setUp() async throws { continueAfterFailure = false }

  /// Opens our app, which has a text field to try the keyboard in.
  func openTryField() -> XCUIElement {
    app.launch()
    return app.textViews["try"]
  }

  /// Opens the first conversation in Apple's Messages. A new simulator comes with some.
  func openMessageField() -> XCUIElement {
    messages.terminate()
    messages.launch()
    for title in ["Continue", "OK", "Not Now"] where messages.buttons[title].waitForExistence(timeout: 2) {
      messages.buttons[title].tap()
    }
    XCTAssertTrue(messages.cells.firstMatch.waitForExistence(timeout: 10))
    messages.cells.firstMatch.tap()
    return messages.descendants(matching: .any).matching(identifier: "messageBodyField").firstMatch
  }

  func showKeyboard(in host: XCUIApplication, field: XCUIElement) {
    XCTAssertTrue(field.waitForExistence(timeout: 20), "no text field")
    field.tap()
    let microphone = host.buttons["microphone"]
    // iOS shows the keyboard that was used last, so an earlier test can have left Apple's.
    if !microphone.waitForExistence(timeout: 15) { host.buttons["Next keyboard"].tap() }
    XCTAssertTrue(microphone.waitForExistence(timeout: 15), "our keyboard does not appear")
  }

  func waitForButton(_ state: String, in host: XCUIApplication, timeout: TimeInterval = 8) {
    let button = host.buttons["microphone"]
    let reached = expectation(for: NSPredicate(format: "value == %@", state), evaluatedWith: button)
    if XCTWaiter().wait(for: [reached], timeout: timeout) != .completed {
      XCTFail("the button says \(button.value ?? "nothing") instead of \(state). Status: \(host.staticTexts["status"].label)")
    }
  }

  func waitForStatus(_ start: String, in host: XCUIApplication, timeout: TimeInterval = 8) {
    let status = host.staticTexts["status"]
    let reached = expectation(for: NSPredicate(format: "label BEGINSWITH %@", start), evaluatedWith: status)
    if XCTWaiter().wait(for: [reached], timeout: timeout) != .completed { XCTFail("the keyboard says: \(status.label)") }
  }

  // MARK: Events

  struct Event: Decodable {
    var event: String
    var reason: String?
    var loudest: Double?
    var words: Int?
    var field_known: Bool?
  }

  func events() throws -> [Event] {
    try eventText().split(separator: "\n").map { try JSONDecoder().decode(Event.self, from: Data($0.utf8)) }
  }

  func eventText() throws -> String {
    let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["EVENTS"], "run the tests with script/test")
    return (try? String(contentsOfFile: folder + "/keyboard.jsonl", encoding: .utf8)) ?? ""
  }

  /// The keyboard writes an event a moment after the screen has changed. Returns all events after the first `count`.
  func waitForEvent(_ name: String, after count: Int) throws -> [Event] {
    let written = expectation(for: NSPredicate { [self] _, _ in
      MainActor.assumeIsolated { (try? events().dropFirst(count).contains { $0.event == name }) ?? false }
    }, evaluatedWith: nil)
    wait(for: [written], timeout: 8)
    return Array(try events().dropFirst(count))
  }
}
