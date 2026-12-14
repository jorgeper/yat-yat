import XCTest

/// The first start of the app. In the simulator, script/simulator has switched the keyboard on already.
final class WelcomeTests: KeyboardTestCase {
  func testLeadsThroughTheSetupOnce() throws {
    try forgetTheSetup()
    app.launch()
    app.buttons["Continue"].tap()
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch  // iOS lists it twice
    XCTAssertTrue(allow.appears(within: 10), "iOS does not ask for the microphone")
    allow.tap()

    showKeyboard(in: app, field: app.descendants(matching: .any).matching(identifier: "try").firstMatch)
    XCTAssertTrue(app.buttons["Done"].appears(within: 10), "the app does not notice that the keyboard works")
    app.buttons["Done"].tap()
    XCTAssertTrue(app.buttons["Setup"].firstMatch.appears(within: 10), "the welcome does not go away")

    app.launch()
    XCTAssertTrue(app.buttons["Setup"].firstMatch.appears(within: 10), "the welcome is there again")
  }

  /// iOS has to ask for the microphone again, and no keyboard has ever noted down that it has Full Access.
  private func forgetTheSetup() throws {
    app.terminate()
    app.resetAuthorizationStatus(for: .microphone)
    try endProcess(currentProcess())  // its next words would go into the old file
    let file = try folder("events").appending(path: "keyboard.jsonl"), old = try? Data(contentsOf: file)
    try? FileManager.default.removeItem(at: file)
    addTeardownBlock {  // script/test looks at the events of all tests afterwards
      if let old { try (old + Data(contentsOf: file)).write(to: file) }
    }
  }
}
