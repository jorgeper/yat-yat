import XCTest

/// What the tests of the keyboard have in common.
///
/// `SHARED` is the folder that app and keyboard share. script/test passes it.
@MainActor
class KeyboardTestCase: XCTestCase {
  let app = XCUIApplication()
  let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")

  /// A dictation that another test has left behind would be offered in this one. Every test begins with the standard
  /// settings, and with what the app knows about the microphone.
  override func setUp() async throws {
    continueAfterFailure = false
    for name in ["journal", "endings"] {
      let files = try? FileManager.default.contentsOfDirectory(at: folder(name), includingPropertiesForKeys: nil)
      for file in files ?? [] { try? FileManager.default.removeItem(at: file) }
    }
    try choose { $0 = $0.filter { ["mayUseMicrophone", "microphoneAnsweredAt", "model"].contains($0.key) } }
  }

  /// Changes the settings as the app does. The keyboard reads them again before each dictation.
  func choose(_ change: (inout [String: Any]) -> Void) throws {
    let settings = try folder("settings"), file = settings.appending(path: "settings.json")
    var values = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:]
    change(&values)
    try FileManager.default.createDirectory(at: settings, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: values).write(to: file, options: .atomic)
  }

  func settings() throws -> [String: Any] {
    let data = try Data(contentsOf: folder("settings").appending(path: "settings.json"))
    return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  /// On the iPhone Duo, iOS draws no globe below the keyboard, so the keyboard has its own.
  var isDuo: Bool { ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4" }

  /// The home button does nothing on a simulated Duo. For the keyboard, another app is the same.
  func leaveApp() {
    if !isDuo { return XCUIDevice.shared.press(.home) }
    withoutWaiting(XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate)
  }

  /// Opens our app with the last screen of its setup, which has a text field.
  func openTryField() -> XCUIElement {
    let arguments = app.launchArguments
    app.launchArguments += ["-setup", "tryIt"]
    app.launch()
    app.launchArguments = arguments
    return tryField
  }

  var tryField: XCUIElement { app.descendants(matching: .any).matching(identifier: "try").firstMatch }

  /// Opens the first conversation in Apple's Messages. A new simulator comes with some, and perhaps with a greeting.
  func openMessageField() -> XCUIElement {
    messages.terminate()
    messages.launch()
    let field = messages.descendants(matching: .any).matching(identifier: "messageBodyField").firstMatch
    let greetings = ["Continue", "OK", "Not Now"].map { messages.buttons[$0] }, conversation = messages.cells.firstMatch
    for _ in 0..<20 {  // not "where", which only skips the body and asks all twenty times
      if isStill(field, in: messages) { break }
      if let greeting = greetings.first(where: { $0.exists }) {
        greeting.tap()
      } else if conversation.appears(within: 2) {
        conversation.tap()
        _ = field.waitForExistence(timeout: 3)
      }
    }
    return field
  }

  /// Our own app opens the keyboard itself. While that comes up, everything above it moves, and a tap that is meant for the
  /// field can hit "Done". `isReady`: whether it has its keys, or only the line that says what is missing.
  func showKeyboard(in host: XCUIApplication, field: XCUIElement? = nil, isReady: Bool = true) {
    if let field {
      XCTAssertTrue(field.appears(within: 20), "no text field")
      if host !== app { field.tap() }
    }
    let key = isReady ? host.buttons["dictate"] : setupLine(in: host), globe = host.buttons["Next keyboard"]
    // iOS shows the keyboard that was used last, so an earlier test can have left Apple's, which has a space bar. When
    // ours has been ended, iOS sometimes drops the new one at the first try.
    for _ in 0..<5 where !key.exists {
      if !host.keys["space"].exists, key.waitForExistence(timeout: 5) { break }
      if globe.exists { globe.tap() }
      _ = key.waitForExistence(timeout: 3)
    }
    XCTAssertTrue(key.appears(within: 15), "our keyboard does not appear")
  }

  /// What stands in the place of the keys until somebody can dictate.
  func setupLine(_ start: String = "", in host: XCUIApplication) -> XCUIElement {
    host.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'setup' AND label LIKE %@", start + "*")).firstMatch
  }

  /// Only the way to another keyboard, on the iPhone without a globe of its own. All in one moment, because the line may
  /// not stay for long.
  func checkThereAreNoKeys(in host: XCUIApplication) throws {
    func names(in element: any XCUIElementSnapshot) -> [String] { [element.identifier] + element.children.flatMap(names) }
    let shown = try names(in: host.snapshot())
    XCTAssertTrue(shown.contains("setup"))
    for key in ["emoji", "dictate", "delete", "return"] { XCTAssertFalse(shown.contains(key), key) }
    XCTAssertEqual(shown.contains("next keyboard"), isDuo, "there must be a way to another keyboard")
  }

  /// As if nobody had downloaded it yet.
  func takeTheModelAway() throws {
    try FileManager.default.moveItem(at: folder("models/v3"), to: folder("v3"))
    addTeardownBlock { try? self.bringTheModelBack() }
  }

  nonisolated func bringTheModelBack() throws {
    try FileManager.default.moveItem(at: folder("v3"), to: folder("models/v3"))
  }

  /// Waits until the wide key says this, perhaps with a second line.
  func waitForKey(_ start: String, in host: XCUIApplication, timeout: TimeInterval = 8) {
    let key = host.buttons["dictate"]
    let reached = wait(upTo: timeout) { key.exists && (key.value as? String ?? "").hasPrefix(start) }
    XCTAssertTrue(reached, "the key says \(key.value ?? "nothing") instead of \(start)")
  }

  /// Taps the wide key and waits for the first sound. The keys are gone before that.
  func startDictation(in host: XCUIApplication) throws {
    let before = try events().count
    host.buttons["dictate"].tap()
    _ = try waitForEvent("mic.first_sound", after: before)
    XCTAssertTrue(host.buttons["stop"].appears(within: 2), "nobody can stop it")
  }

  /// Taps ✕ and waits until the keyboard has ended the dictation for that tap. ✕ comes when the keys turn, which a
  /// busy Mac can delay. For 0.35 s after that, the keyboard takes no tap, so that the second tap of a quick finger
  /// does not end at once what the first has begun.
  func cancelDictation(in host: XCUIApplication) throws {
    let before = try events()
    let cancel = host.buttons["cancel"]
    XCTAssertTrue(cancel.appears(within: 5), "nobody can cancel the dictation")
    Thread.sleep(forTimeInterval: 0.4)
    cancel.tap()
    var stop: Event?
    let ended = wait(upTo: 5) {
      stop = try? events().dropFirst(before.count).first { $0.event == "mic.stop" }
      return stop != nil
    }
    XCTAssertTrue(ended, "the keyboard has not taken the tap on ✕")
    XCTAssertEqual(stop?.reason, "cancelled")
  }

  /// While a window or a view still moves, an element has no fixed place on the screen: a press can miss it, and XCTest
  /// fails when it is asked for a point on it.
  func isStill(_ element: XCUIElement, in host: XCUIApplication) -> Bool {
    func place() -> CGRect { element.exists ? element.frame : .zero }
    let first = place()
    guard !first.isEmpty, host.frame.contains(first) else { return false }
    Thread.sleep(forTimeInterval: 0.2)
    return place() == first && element.isHittable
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

  /// When two apps with open keyboards change places, XCTest waits a minute for the end of an animation, and never hears
  /// of it. Meanwhile neither the app nor the keyboard does anything.
  func withoutWaiting(_ action: () throws -> Void) rethrows {
    let name = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
    guard let method = class_getInstanceMethod(NSClassFromString("XCUIApplicationProcess"), name) else { return try action() }
    let nothing: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
    let original = method_setImplementation(method, imp_implementationWithBlock(nothing))
    defer { method_setImplementation(method, original) }
    try action()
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
    var used_mb: Double?
    var preview: Bool?
    var was_prepared: Bool?
    var trouble: String?
    var longest_gap_ms: Double?
    var time: String?

    var date: Date? { time.flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) } }
  }

  nonisolated func events() throws -> [Event] {
    try eventText().split(separator: "\n").map { try JSONDecoder().decode(Event.self, from: Data($0.utf8)) }
  }

  nonisolated func eventText() throws -> String {
    (try? String(contentsOf: folder("events").appending(path: "keyboard.jsonl"), encoding: .utf8)) ?? ""
  }

  /// Whether the model works, as the app knew it after each of its events, or nil for an event that does not say.
  nonisolated func modelWorksInTheApp() -> [Bool?] {
    struct Facts: Decodable { var model_works: Bool? }
    let text = (try? String(contentsOf: folder("events").appending(path: "app.jsonl"), encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map { (try? JSONDecoder().decode(Facts.self, from: Data($0.utf8)))?.model_works }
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
