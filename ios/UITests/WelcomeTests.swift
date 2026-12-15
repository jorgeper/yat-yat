import XCTest

/// The setup. In the simulator, script/simulator has switched the keyboard on already, so the tests hide that at first.
final class WelcomeTests: KeyboardTestCase {
  private let fresh = ["-setupComplete", "NO"], isOff = ["-AppleKeyboards", "(en_US)"]

  /// It has to end with the button above the last screen, or the setup would open in all tests that follow.
  func testLeadsFromAFreshInstallToTheFirstDictation() throws {
    useApplesKeyboard()
    app.terminate()
    app.resetAuthorizationStatus(for: .microphone)
    try endProcess(currentProcess())  // it would write the next report
    try? FileManager.default.removeItem(at: folder("settings").appending(path: "keyboard.json"))
    try takeTheModelAway()  // our app is not running, so nothing of it sees only a half

    app.launchArguments = fresh + isOff
    app.launch()
    allowMicrophone()

    XCTAssertTrue(app.buttons["Download model"].appears(within: 5), "the button does not go on")
    try bringTheModelBack()
    XCTAssertTrue(row("Speech model, Ready").appears(within: 5), "the app does not see it")

    XCTAssertTrue(app.buttons["Open Settings"].appears(within: 5), "the button does not go on")
    XCTAssertFalse(row("Keyboard, Ready").exists)
    app.launchArguments = fresh
    app.launch()  // iOS may end the app while somebody switches the keyboard on
    XCTAssertTrue(row("Keyboard, Ready").appears(within: 20), "our keyboard does not come by itself, or says nothing")
    // Where the model is ready at once, "Getting ready" is gone before XCTest can see it.
    XCTAssertTrue(app.staticTexts["Try it"].appears(within: 60), "the setup does not go on, or does not see that the model is ready")

    waitForKey("Dictate", in: app, timeout: 5)
    app.buttons["dictate"].tap()
    Thread.sleep(forTimeInterval: 6)
    app.buttons["stop"].tap()
    let first = ProcessInfo.processInfo.environment["SPEECH"]?.split(separator: " ").first.map(String.init) ?? "nothing"
    let isWritten = wait(upTo: 30) { (tryField.value as? String ?? "").uppercased().hasPrefix(first) }
    XCTAssertTrue(isWritten, "the field says: \(tryField.value ?? "nothing")")
    app.scrollViews.buttons["Done"].tap()  // the check mark above has the same name
    XCTAssertTrue(arePagesOpen(within: 5), "the setup does not go away")

    app.launchArguments = []
    app.launch()
    XCTAssertTrue(arePagesOpen(within: 10), "the setup is there again")
  }

  /// Nobody can use a keyboard before the model is there, so it stays away, although it is on. The same if a later iOS no
  /// longer shows which keyboards are on.
  func testNoKeyboardComesDuringTheDownload() throws {
    try endProcess(currentProcess())  // it would write the next report
    try? FileManager.default.removeItem(at: folder("settings").appending(path: "keyboard.json"))
    try takeTheModelAway()
    let begun = try folder("models/v3.download"), server = try SilentServer()
    addTeardownBlock { @MainActor in
      self.app.terminate()  // it would go on
      try? FileManager.default.removeItem(at: begun)
    }
    let before = try events().count
    for isKnown in [true, false] {
      app.terminate()
      try? FileManager.default.removeItem(at: begun)
      app.launchArguments = fresh + ["-mirror", "http://127.0.0.1:\(server.port)"] + (isKnown ? [] : ["-AppleKeyboards", "unknown"])
      app.launch()
      XCTAssertTrue(row(isKnown ? "Keyboard, On" : "Keyboard").appears(within: 10), "the app says something else about it")
      app.buttons["Download model"].tap()
      let hint = app.staticTexts["Stay here until the download is done."]
      if isKnown { XCTAssertTrue(hint.appears(within: 5), "nothing says what there is to do") }
      Thread.sleep(forTimeInterval: 4)
      XCTAssertEqual(hint.exists, isKnown)
      XCTAssertFalse(app.buttons["Download model"].exists, "it does not load")
      XCTAssertFalse(app.keyboards.firstMatch.exists || setupLine(in: app).exists)
      XCTAssertFalse(try events().dropFirst(before).contains { $0.event == "keyboard.shown" }, "our keyboard has come")
    }
  }

  /// iOS gets the model ready again for each new version, and only for a keyboard that is open. All that somebody has to do
  /// is to open the app.
  func testAfterAnUpdateTheAppGetsTheModelReadyByItself() throws {
    useApplesKeyboard()
    try endProcess(currentProcess())  // it has the model already
    let report = #"{"at": \#(Date.now.timeIntervalSinceReferenceDate), "readyModel": "v3, an older version"}"#
    try Data(report.utf8).write(to: folder("settings").appending(path: "keyboard.json"))
    let before = try events().count
    app.launchArguments = ["-setupComplete", "YES"]
    app.launch()
    // Where the model is ready at once, the screen that says so is gone before XCTest can see it.
    let new = try waitForEvent("model.loaded", after: before, timeout: 60)
    XCTAssertTrue(new.contains { $0.event == "keyboard.shown" }, "our keyboard has not come by itself")
    XCTAssertTrue(arePagesOpen(within: 10), "the pages do not come back")
    XCTAssertFalse(banner.exists)
    XCTAssertTrue(app.buttons["dictate"].waitForNonExistence(timeout: 3), "the keyboard stays open without a field")
  }

  /// Only the app can ask for the microphone. Without it, the keyboard has no keys and sends people to the app, which leads
  /// them to the question.
  func testThereAreNoKeysWithoutTheMicrophone() throws {
    app.terminate()
    app.resetAuthorizationStatus(for: .microphone)
    try endProcess(currentProcess())
    app.launchArguments = ["-setupComplete", "YES"]
    app.launch()  // it writes down what iOS allows
    XCTAssertTrue(banner.appears(within: 10), "nothing says that the microphone is off")
    showKeyboard(in: messages, field: openMessageField(), isReady: false)
    XCTAssertEqual(setupLine(in: messages).label, "One-time setup, open Yat Yat to finish it")
    try checkThereAreNoKeys(in: messages)

    app.activate()
    let allow = app.buttons["Allow microphone"]
    for _ in 0..<3 where !allow.exists {  // while iOS brings the app back from Messages, a tap can get lost
      banner.tap()
      _ = allow.waitForExistence(timeout: 2)
    }
    allowMicrophone()
    showKeyboard(in: messages, field: openMessageField())
  }

  /// When somebody takes the microphone away in the Settings app, iOS ends the keyboard, and the app may not run again
  /// for days. What it wrote down before is old then.
  func testThereAreNoKeysWhenTheMicrophoneIsTakenAwayLater() throws {
    app.launchArguments = ["-setupComplete", "YES"]
    app.launch()  // it writes down what iOS allows
    let isAllowed = wait(upTo: 5) { (try? self.settings()["mayUseMicrophone"] as? Bool) == true }
    XCTAssertTrue(isAllowed, "the app may not use the microphone before the test")
    app.terminate()
    app.resetAuthorizationStatus(for: .microphone)
    try endProcess(currentProcess())
    showKeyboard(in: messages, field: openMessageField(), isReady: false)
    XCTAssertEqual(setupLine(in: messages).label, "One-time setup, open Yat Yat to finish it")
    try checkThereAreNoKeys(in: messages)

    app.launch()
    XCTAssertTrue(banner.appears(within: 10), "nothing says that the microphone is off")
    let offAt = try XCTUnwrap(settings()["microphoneAnsweredAt"] as? Double, "the app has not dated its answer")
    banner.tap()
    allowMicrophone()
    let isDated = wait(upTo: 5) {
      let values = try? self.settings()
      return values?["mayUseMicrophone"] as? Bool == true && (values?["microphoneAnsweredAt"] as? Double ?? 0) > offAt
    }
    XCTAssertTrue(isDated, "the app has not dated the \"Allow\"")
    // A keyboard from before the "Allow" may still run, and believes the app.
    showKeyboard(in: messages, field: openMessageField())
  }

  /// Nobody has to finish the setup, and nobody forgets that something is missing.
  func testTheBannerLeadsBackToTheSetup() throws {
    app.launchArguments = ["-setupComplete", "YES"] + isOff
    app.launch()
    for _ in 0..<2 {
      XCTAssertTrue(banner.appears(within: 5), "nothing says that the keyboard is off")
      banner.tap()
      XCTAssertTrue(app.buttons["Open Settings"].appears(within: 5))
      XCTAssertFalse(row("Keyboard, Ready").exists)
      app.navigationBars.buttons.firstMatch.tap()
    }
    XCTAssertTrue(arePagesOpen(within: 5), "the setup locks people in")
  }

  // MARK: Helpers

  private func allowMicrophone() {
    app.buttons["Allow microphone"].tap()
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch  // iOS lists it twice
    XCTAssertTrue(allow.appears(within: 10), "iOS does not ask for the microphone")
    allow.tap()
    XCTAssertTrue(row("Microphone, Ready").appears(within: 5), "the app does not see it")
  }

  /// The setup lies on the pages. They exist below it, but no finger reaches them.
  private func arePagesOpen(within seconds: TimeInterval) -> Bool {
    let icon = app.buttons["Preferences"].firstMatch
    return wait(upTo: seconds) { icon.exists && icon.isHittable }
  }

  private var banner: XCUIElement { app.buttons.matching(NSPredicate(format: "label ENDSWITH ', Fix'")).firstMatch }

  private func row(_ label: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
  }

  /// iOS begins with the keyboard that was used last.
  private func useApplesKeyboard() {
    openMessageField().tap()
    for _ in 0..<5 where !messages.keys["space"].waitForExistence(timeout: 2) { messages.buttons["Next keyboard"].tap() }
  }
}

/// Takes every connection and never says anything, like a download that stands still.
private final class SilentServer {
  let port: UInt16
  private let descriptor: Int32

  init() throws {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let isOpen = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(descriptor, $0, size) == 0 && listen(descriptor, 8) == 0 && getsockname(descriptor, $0, &size) == 0
      }
    }
    (self.descriptor, port) = (descriptor, UInt16(bigEndian: address.sin_port))
    if !isOpen { throw POSIXError(.EADDRNOTAVAIL) }
  }

  deinit { close(descriptor) }
}
