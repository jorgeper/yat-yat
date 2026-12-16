import Foundation
import Testing
import YatCore
import YatDownload

@testable import YatYat

/// What the app knows about the keyboard, and when the setup opens.
@MainActor
struct SetupTests {
  private let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
  /// Its values hide those of the simulator, also the list of keyboards.
  private let defaults = UserDefaults(suiteName: UUID().uuidString)!

  @Test func anOldReportSaysNothingAboutAKeyboardThatWasSwitchedOff() throws {
    switchKeyboard(on: true)
    try reportFullAccess()
    let setup = start()
    #expect(setup.facts.keyboardOn == true && setup.facts.fullAccess)
    switchKeyboard(on: false)
    setup.refresh()
    #expect(setup.facts.keyboardOn == false && !setup.facts.fullAccess)
    switchKeyboard(on: true)
    #expect(start().facts.keyboardOn == true && !start().facts.fullAccess)
    try reportFullAccess()
    setup.refresh()
    #expect(setup.facts.fullAccess)
  }

  /// The list is not documented, so one day it may be late, wrong or gone.
  @Test(arguments: [[String](), nil]) func theKeyboardKnowsItBetterThanTheList(list: [String]?) throws {
    defaults.set(list ?? "not a list", forKey: "AppleKeyboards")
    let setup = start()
    #expect(setup.facts.keyboardOn == (list == nil ? nil : false) && !setup.facts.fullAccess)
    try reportFullAccess()
    for _ in 0..<2 {
      setup.refresh()
      #expect(setup.facts.keyboardOn == true && setup.facts.fullAccess)
    }
  }

  @Test func opensByItselfUntilItWasFinishedOnce() {
    switchKeyboard(on: true)
    #expect(start().screen == .list)
    let setup = start()
    #expect(setup.screen == .list, "the operator has left in the middle")
    setup.finish()
    #expect(setup.screen == nil)

    switchKeyboard(on: false)
    let later = start()
    #expect(later.screen == nil && later.missing != nil)
    later.open()
    #expect(later.screen == .list)
    #expect(start().screen == .list, "left in the middle again")
  }

  /// After an update, iOS gets the model ready again. Nobody can dictate before that, so nobody should have to look for it.
  @Test func anUpdateOpensOnlyTheScreenThatGetsTheModelReady() throws {
    let model = try SpeechModel.all(in: #require(Bundle.main.url(forResource: "models", withExtension: "json")))[0]
    try FileManager.default.createDirectory(at: folder.folder("models").appending(path: model.id), withIntermediateDirectories: true)
    switchKeyboard(on: true)
    start([model]).finish()
    try reportFullAccess()

    let first = start([model])
    #expect(first.screen == .update && first.facts.isModelWaiting)
    first.finish()
    #expect(first.screen == nil && first.missing != nil)

    let second = start([model])
    #expect(second.screen == .update)
    try KeyboardReport(readyModel: KeyboardReport.ready(model.id)).write(to: folder)
    second.refresh()
    #expect(second.screen == nil && !second.facts.isModelWaiting, "the pages do not come back by themselves")
    #expect(start([model]).screen == nil)
  }

  @Test func startingAgainChecksFullAccessAgain() throws {
    switchKeyboard(on: true)
    try reportFullAccess()
    let setup = start()
    setup.finish()
    setup.startAgain()
    #expect(setup.screen == .list && !setup.facts.fullAccess)
    try reportFullAccess()
    setup.refresh()
    #expect(setup.screen == .list && setup.facts.fullAccess)
  }

  @Test func theLastScreenGoesBackToTheListWhenSomethingIsGone() throws {
    switchKeyboard(on: true)
    try reportFullAccess()
    let setup = start()
    setup.tryIt()
    setup.refresh()
    #expect(setup.screen == .tryIt, "nothing has changed")
    switchKeyboard(on: false)
    setup.refresh()
    #expect(setup.screen == .list)
  }

  /// A keyboard believes the app's answer about the microphone only when the app wrote it after the keyboard started.
  /// So each start of the app dates the answer again, also when it is the same, and a look in between does not.
  @Test func eachStartDatesTheAnswerAboutTheMicrophone() throws {
    let settings = Settings(folder), setup = start()
    let first = try #require(settings.microphoneAnsweredAt, "the first start dates nothing")
    setup.refresh()
    #expect(settings.microphoneAnsweredAt == first, "a look that finds the same answer writes")
    _ = start()
    let second = try #require(settings.microphoneAnsweredAt)
    #expect(second > first, "the next start does not date the same answer again")
  }

  // MARK: Helpers

  /// As when iOS starts the app.
  private func start(_ models: [SpeechModel] = []) -> Setup {
    let events = Events(process: "test", in: folder), settings = Settings(folder)
    let models = ModelStore(models, folder: folder, settings: settings, events: events)
    return Setup(folder: folder, settings: settings, models: models, events: events, defaults: defaults)
  }

  private func switchKeyboard(on: Bool) {
    defaults.set(["en_US@sw=QWERTY"] + (on ? ["\(Bundle.main.bundleIdentifier!).keyboard"] : []), forKey: "AppleKeyboards")
  }

  private func reportFullAccess() throws { try KeyboardReport().write(to: folder) }
}
