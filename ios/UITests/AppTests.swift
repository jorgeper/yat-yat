import XCTest

/// What somebody does in the app arrives in the keyboard.
///
/// `MIRROR` is the address of a web server for the folder Models on this Mac. script/test starts one.
final class AppTests: KeyboardTestCase {
  /// Deletes the model and gets it again. All tests that follow use the new one.
  func testTheKeyboardWorksOnceTheModelIsThere() throws {
    let mirror = try XCTUnwrap(ProcessInfo.processInfo.environment["MIRROR"], "run the tests with script/test")
    try? FileManager.default.removeItem(at: folder("models"))
    try endProcess(currentProcess())  // it can still have the model

    showKeyboard(in: messages, field: openMessageField(), isReady: false)
    XCTAssertEqual(setupLine(in: messages).label, "One-time setup, open Yat Yat to finish it")

    download(from: "http://127.0.0.1:1")
    let problem = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'connect'")).firstMatch
    XCTAssertTrue(problem.appears(within: 20), "nobody answers at that address, and the app does not say so")
    XCTAssertTrue(app.buttons["Resume"].isEnabled)

    download(from: mirror)
    let isInUse = wait(upTo: 120) { app.switches["v3"].exists && app.switches["v3"].value as? String == "1" }
    XCTAssertTrue(isInUse, "the model does not arrive, or the keyboard does not use it")

    let before = try events().count
    showKeyboard(in: app, field: openTryField())
    _ = try waitForEvent("model.loaded", after: before, timeout: 60)
    waitForKey("Dictate", in: app)
  }

  /// All of them can be reached with a finger, on the iPhones with one icon above the page and on the Duo with two beside it.
  func testEveryPageOpens() {
    app.launchArguments = ["-setupComplete", "YES"]
    app.launch()
    app.buttons["Preferences"].firstMatch.tap()
    let rows = [("General", "Live preview"), ("Appearance", "Animation"), ("Models", "Parakeet V3"), ("Cleanup", "Filler words")]
    for (page, first) in rows {
      item(page).tap()
      XCTAssertTrue(item(first).appears(within: 5), "\(page) does not show \(first)")
      app.buttons["BackButton"].firstMatch.tap()
    }
    XCTAssertTrue(item("General").appears(within: 5), "nothing leads back")
  }

  /// Apple's own check: a name for everything, large enough to tap, easy to read, nothing cut off. Where it is wrong, that
  /// part is left out: everywhere the one of the fonts, which takes a text for fixed as soon as larger letters above it push
  /// it off the screen. On the inner pages the one for cut texts, which finds "Add word", although nothing of it is missing.
  /// In the setup the one of the colors, which finds white letters on black glass.
  func testEveryPageIsAccessible() throws {
    try startWith(history: ["A text that was kept.", "Another one, which is so long that it needs a second line on every iPhone."])
    let inside = ["general": ["Licenses"], "cleanup": ["Filler words", "Dictionary"]]
    for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityXXXL"] {
      func open(_ arguments: [String]) {
        app.launchArguments = arguments + ["-UIPreferredContentSizeCategoryName", size]
        app.launch()
      }
      for page in ["history", "preferences", "general", "appearance", "models", "cleanup"] {
        open(["-setupComplete", "YES", "-page", page])
        try checkAccess("\(page) with \(size)", without: .dynamicType)
        for name in inside[page] ?? [] {
          let row = item(name)
          for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
          row.tap()
          XCTAssertTrue(app.navigationBars[name].appears(within: 5), "\(name) does not open")
          try checkAccess("\(name) with \(size)", without: [.dynamicType, .textClipped])
          app.buttons["BackButton"].firstMatch.tap()
        }
      }
      for screen in [["list", "-AppleKeyboards", "(en_US)"], ["tryIt"]] {  // the first one waits for the keyboard
        open(["-setup"] + screen)
        if screen[0] == "tryIt" { waitForKey("Dictate", in: app, timeout: 60) }  // after an install, the keys come later
        try checkAccess("the setup's \(screen[0]) with \(size)", without: [.dynamicType, .contrast])
      }
    }
  }

  private func checkAccess(_ name: String, without left: XCUIAccessibilityAuditType) throws {
    var problems: [String] = [], last = Data()
    _ = wait(upTo: 10) {  // while something moves, nothing has its place and its colors
      Thread.sleep(forTimeInterval: 0.3)
      let now = app.screenshot().pngRepresentation
      defer { last = now }
      return now == last
    }
    let screen = app.frame
    try app.performAccessibilityAudit(for: .all.subtracting(left)) {
      // Of a word at the lower edge, it sees only the upper part, and measures the wrong colors.
      if $0.auditType == .contrast, let place = $0.element?.frame, !screen.contains(place) { return true }
      problems.append("\($0.compactDescription) \($0.element?.description ?? "")")
      return true
    }
    XCTAssertEqual(problems, [], name)
  }

  /// The keyboard reads this file before each dictation.
  func testWhatIsChosenIsInTheFile() throws {
    try startWith(history: ["A text that was kept."])
    open("appearance")
    item("Size").tap()
    app.buttons["Smaller"].tap()
    item("Layout").tap()
    app.buttons["No emoji"].tap()
    item("Animation").tap()
    app.buttons["Mesh"].tap()
    open("cleanup")
    item("Filler words").tap()
    app.buttons["Remove uh"].tap()
    fill(["basically"], thenTap: "Add")
    app.buttons["BackButton"].firstMatch.tap()
    item("Dictionary").tap()
    fill(["wisper", "Whisper"], thenTap: "Save")
    open("general")
    for name in ["Live preview", "Instant start", "Keep history"] { app.switches[name].switches.firstMatch.tap() }
    app.buttons["Delete and turn off"].tap()

    XCTAssertTrue(wait(upTo: 5) { (try? self.settings()["keep_history"] as? Bool) == false }, "history is still kept")
    let values = try settings(), fillers = try XCTUnwrap(values["filler_words"] as? [String])
    XCTAssertEqual(values["live_transcription"] as? Bool, true)
    XCTAssertEqual(values["keepsMicrophoneReady"] as? Bool, false)
    XCTAssertEqual(values["overlay_size"] as? String, "smaller")
    XCTAssertEqual(values["layout"] as? String, "noEmoji")
    XCTAssertEqual(values["overlay_effect"] as? String, "mesh")
    XCTAssertFalse(fillers.contains("uh"))
    XCTAssertEqual(fillers.last, "basically")
    XCTAssertEqual(values["dictionary"] as? [[String: String]], [["from": "wisper", "to": "Whisper"]])
    let texts = try? FileManager.default.contentsOfDirectory(atPath: folder("history").path)
    XCTAssertEqual(texts ?? [], [], "the texts are still there")
    open("history")
    XCTAssertTrue(item("History is off").appears(within: 5), "nothing says why the page is empty")
  }

  func testATapCopiesAnOldText() throws {
    let text = "An old text from \(Date.now.timeIntervalSince1970)."
    try startWith(history: [text])
    open("history")
    item(text).tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Copied'")).firstMatch.appears(within: 1), "nothing says so")
    let before = modelWorksInTheApp().count
    let field = openTryField()  // iOS does not let a test read what was copied, but our own field can take it
    let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Paste'")).firstMatch
    // Until our keyboard has said something, the setup shows its field. Then it hides it until the keyboard has loaded
    // the model, and our keyboard shows its keys meanwhile.
    showKeyboard(in: app)
    let works = wait(upTo: 120) { modelWorksInTheApp().dropFirst(before).compactMap { $0 }.last == true }
    XCTAssertTrue(works, "the keyboard does not get its model ready")
    XCTAssertTrue(wait(upTo: 5) { isStill(field, in: app) }, "the field does not come to rest")  // it grows into place
    for _ in 0..<2 {  // a busy Mac can swallow the first press
      field.press(forDuration: 1.2)
      if paste.appears(within: 5) { break }
    }
    XCTAssertTrue(paste.exists, "there is nothing to paste")
    paste.tap()
    XCTAssertEqual(field.value as? String, text)
  }

  func testTheKeyboardLooksAsChosen() throws {
    open("appearance")
    let preview = app.otherElements["Preview of the keyboard"], height = preview.frame.height
    if !isDuo {  // XCTest cannot turn a simulated one
      addTeardownBlock { await MainActor.run { XCUIDevice.shared.orientation = .portrait } }
      XCUIDevice.shared.orientation = .landscapeLeft
      XCTAssertTrue(wait(upTo: 5) { preview.exists && preview.frame.height < height - 10 }, "the preview keeps its high keys on the side")
      XCUIDevice.shared.orientation = .portrait
      XCTAssertTrue(wait(upTo: 5) { preview.frame.height == height }, "the preview does not come back")
    }

    item("Size").tap()
    app.buttons["Larger"].tap()
    item("Layout").tap()
    app.buttons["Two pages"].tap()
    showKeyboard(in: app, field: openTryField())
    XCTAssertEqual(app.buttons["dictate"].frame.height, (app.frame.width < 410 ? 43 : 45) * 1.2, accuracy: 0.5)
    XCTAssertTrue(app.buttons["more keys"].exists)
  }

  // MARK: Pages and files

  private func open(_ page: String) {
    app.launchArguments = ["-setupComplete", "YES", "-page", page]
    app.launch()
    // After an install, the app gets the model ready first, on a screen above its pages. XCTest would tap there, too.
    XCTAssertTrue(app.staticTexts["Getting ready"].waitForNonExistence(timeout: 60), "the app does not get the model ready")
  }

  /// A row or a text that begins like this.
  private func item(_ start: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND elementType != %d", start, XCUIElement.ElementType.navigationBar.rawValue))
      .firstMatch
  }

  private func download(from mirror: String) {
    app.launchArguments = ["-setupComplete", "YES", "-page", "models", "-mirror", mirror]
    app.launch()
    app.buttons["Download model"].tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Parakeet V3'")).firstMatch.tap()
  }

  /// Opens the question behind "Add word", and answers it.
  private func fill(_ texts: [String], thenTap button: String) {
    app.buttons["Add word"].tap()
    let fields = app.alerts.textFields
    XCTAssertTrue(fields.firstMatch.appears(within: 5), "no text field")
    for (place, text) in texts.enumerated() {
      fields.element(boundBy: place).tap()
      fields.element(boundBy: place).typeText(text)
    }
    app.alerts.buttons[button].tap()
  }

  /// Only these texts are in the history.
  private func startWith(history texts: [String]) throws {
    app.terminate()
    let files = FileManager.default, history = try folder("history")
    try? files.removeItem(at: history)
    try files.createDirectory(at: history, withIntermediateDirectories: true)
    for text in texts {
      let id = UUID().uuidString, date = Date.now.timeIntervalSinceReferenceDate
      let entry: [String: Any] = ["id": id, "text": text, "date": date, "model": "v3"]
      try JSONSerialization.data(withJSONObject: entry).write(to: history.appending(path: "\(id).json"))
    }
  }

  private func settings() throws -> [String: Any] {
    let data = try Data(contentsOf: folder("settings").appending(path: "settings.json"))
    return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
  }
}
