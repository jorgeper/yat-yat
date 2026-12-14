import XCTest

/// What somebody does in the app arrives in the keyboard.
///
/// `MIRROR` is the address of a web server for the folder Models on this Mac. script/test starts one.
final class AppTests: KeyboardTestCase {
  /// Deletes the model and gets it again. All tests that follow use the new one.
  func testTheKeyboardWorksOnceTheModelIsThere() throws {
    let mirror = try XCTUnwrap(ProcessInfo.processInfo.environment["MIRROR"], "run the tests with script/test")
    let model = app.descendants(matching: .any).matching(identifier: "ultra").firstMatch
    try? FileManager.default.removeItem(at: folder("models"))
    try endProcess(currentProcess())  // it can still have the model, or be loading it at this moment

    showKeyboard(in: app, field: openTryField())
    waitForKey("No speech model. Get it in the YatYat app", in: app)
    var before = try events().count
    app.buttons["dictate"].tap()
    let new = try waitForEvent("model.failed", after: before)
    XCTAssertFalse(new.contains { $0.event == "mic.start" }, "it records what nothing can turn into text")

    app.launchArguments = ["-mirror", "http://127.0.0.1:1"]
    app.launch()
    model.buttons["Get"].tap()
    let problem = model.staticTexts.containing(NSPredicate(format: "label CONTAINS 'connect'")).firstMatch
    XCTAssertTrue(problem.appears(within: 20), "nobody answers at that address, and the app does not say so")
    XCTAssertTrue(model.buttons["Get"].isEnabled)

    app.launchArguments = ["-mirror", mirror]
    app.launch()
    model.buttons["Get"].tap()
    XCTAssertTrue(wait(upTo: 120) { model.isSelected }, "the model does not arrive, or the keyboard does not use it")

    before = try events().count
    showKeyboard(in: app, field: openTryField())
    _ = try waitForEvent("model.loaded", after: before, timeout: 60)
    waitForKey("Dictate", in: app)
  }

  func testTheKeyboardWearsTheChosenTheme() throws {
    let settings = try folder("settings").appending(path: "settings.json"), old = try? Data(contentsOf: settings)
    addTeardownBlock { try old?.write(to: settings) }
    app.launch()
    app.buttons["Themes"].firstMatch.tap()
    app.buttons["Matrix"].tap()
    showKeyboard(in: app, field: openTryField())
    XCTAssertEqual(try color(of: app.buttons["dictate"]), 0x04190A, "see Theme.matrix")
  }

  /// Red, green and blue as on the web, between the left edge of a key and what is written on it.
  private func color(of key: XCUIElement) throws -> Int {
    let image = try XCTUnwrap(key.screenshot().image.cgImage)
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = CGContext(
      data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: -image.width / 10, y: -image.height / 2, width: image.width, height: image.height))
    return pixel.prefix(3).reduce(0) { $0 << 8 | Int($1) }
  }
}
