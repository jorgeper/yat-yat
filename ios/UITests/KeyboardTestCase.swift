import XCTest

/// What the tests of the keyboard have in common.
///
/// `SHARED` is the folder that app and keyboard share. script/test passes it.
@MainActor
class KeyboardTestCase: XCTestCase {
  let app = XCUIApplication()
  let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")

  /// A dictation that another test has left behind would be offered in this one.
  override func setUp() async throws {
    continueAfterFailure = false
    for name in ["journal", "endings"] {
      let files = try? FileManager.default.contentsOfDirectory(at: folder(name), includingPropertiesForKeys: nil)
      for file in files ?? [] { try? FileManager.default.removeItem(at: file) }
    }
  }

  /// On the iPhone Duo, iOS draws no globe below the keyboard, so the keyboard has its own.
  var isDuo: Bool { ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4" }

  /// Opens the text field behind the gear of our app.
  func openTryField() -> XCUIElement {
    app.launch()
    app.buttons["Setup"].firstMatch.tap()
    return app.descendants(matching: .any).matching(identifier: "try").firstMatch
  }

  /// Opens the first conversation in Apple's Messages. A new simulator comes with some, and perhaps with a greeting.
  func openMessageField() -> XCUIElement {
    messages.terminate()
    messages.launch()
    let field = messages.descendants(matching: .any).matching(identifier: "messageBodyField").firstMatch
    let greetings = ["Continue", "OK", "Not Now"].map { messages.buttons[$0] }, conversation = messages.cells.firstMatch
    for _ in 0..<20 where !field.isHittable {
      if let greeting = greetings.first(where: { $0.exists }) {
        greeting.tap()
      } else if conversation.appears(within: 2) {
        conversation.tap()
        _ = field.waitForExistence(timeout: 3)
      }
    }
    return field
  }

  func showKeyboard(in host: XCUIApplication, field: XCUIElement) {
    XCTAssertTrue(field.appears(within: 20), "no text field")
    field.tap()
    let key = host.buttons["dictate"], globe = host.buttons["Next keyboard"]
    // iOS shows the keyboard that was used last, so an earlier test can have left Apple's, which has a space bar. When
    // ours has been ended, iOS sometimes drops the new one at the first try.
    for _ in 0..<5 where !key.exists {
      if !host.keys["space"].exists, key.waitForExistence(timeout: 5) { break }
      if globe.exists { globe.tap() }
      _ = key.waitForExistence(timeout: 3)
    }
    XCTAssertTrue(key.appears(within: 15), "our keyboard does not appear")
  }

  /// Waits until the wide key says this, perhaps with a second line.
  func waitForKey(_ start: String, in host: XCUIApplication, timeout: TimeInterval = 8) {
    let key = host.buttons["dictate"]
    let reached = wait(upTo: timeout) { key.exists && (key.value as? String ?? "").hasPrefix(start) }
    XCTAssertTrue(reached, "the key says \(key.value ?? "nothing") instead of \(start)")
  }

  /// Looks all the time. XCTest's own expectations look once a second, and not at all during the first.
  func wait(upTo seconds: TimeInterval, until isTrue: () -> Bool) -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while !isTrue() {
      if Date.now > end { return false }
      Thread.sleep(forTimeInterval: 0.05)
    }
    return true
  }

  // MARK: Events

  struct Event: Decodable {
    var event: String
    var reason: String?
    var loudest: Double?
    var words: Int?
    var field_known: Bool?
    var process: Int32?
    var endings: Int?
    var views: Int?
  }

  nonisolated func events() throws -> [Event] {
    try eventText().split(separator: "\n").map { try JSONDecoder().decode(Event.self, from: Data($0.utf8)) }
  }

  nonisolated func eventText() throws -> String {
    (try? String(contentsOf: folder("events").appending(path: "keyboard.jsonl"), encoding: .utf8)) ?? ""
  }

  /// The newest process of the keyboard.
  nonisolated func currentProcess() throws -> pid_t? { try events().last { $0.event == "process.start" }?.process }

  /// Ends a process of the keyboard, as iOS does when it needs memory. If it is gone, its number can belong to any
  /// other program of this Mac by now, so the name has to be right, too.
  nonisolated func endProcess(_ process: pid_t?) {
    guard let process else { return }
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, process]
    var found = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
    guard sysctl(&query, 4, &found, &size, nil, 0) == 0, size > 0 else { return }
    let name = withUnsafeBytes(of: found.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    if name == "Keyboard" { kill(process, SIGKILL) }
  }

  /// One of the folders that app and keyboard share. A test in the simulator can reach all files of this Mac.
  nonisolated func folder(_ name: String) throws -> URL {
    let shared = try XCTUnwrap(ProcessInfo.processInfo.environment["SHARED"], "run the tests with script/test")
    return URL(filePath: shared).appending(path: name)
  }

  /// The keyboard writes an event a moment after the screen has changed. Returns all events after the first `count`.
  func waitForEvent(_ name: String, after count: Int, timeout: TimeInterval = 8) throws -> [Event] {
    let isWritten = wait(upTo: timeout) { (try? events().dropFirst(count).contains { $0.event == name }) ?? false }
    XCTAssertTrue(isWritten, "the keyboard has not written \(name)")
    return Array(try events().dropFirst(count))
  }
}

extension XCUIElement {
  /// `waitForExistence` takes a second even for what is there already.
  func appears(within seconds: TimeInterval) -> Bool { exists || waitForExistence(timeout: seconds) }
}
