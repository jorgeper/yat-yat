import Foundation
import Testing

@testable import YatCore

struct SetupFactsTests {
  private let fresh = SetupFacts()
  private let loaded = SetupFacts(microphone: true, model: true, keyboardOn: true, fullAccess: true)
  private let all = SetupFacts(microphone: true, model: true, keyboardOn: true, fullAccess: true, modelWorks: true)

  @Test func theKeyboardNeedsFullAccess() {
    #expect(!SetupFacts(keyboardOn: true).has(.keyboard))
    #expect(SetupFacts(keyboardOn: true, fullAccess: true).has(.keyboard))
    #expect(!SetupFacts(keyboardOn: false, fullAccess: true).has(.keyboard), "an old report counts although it is off")
    #expect(SetupFacts(keyboardOn: nil, fullAccess: true).has(.keyboard), "iOS hides the list, but the keyboard has reported")
  }

  @Test func isCompleteOnlyWithEverything() {
    #expect(all.isComplete && loaded.isComplete, "iOS prepares the model on the last screen")
    for step in SetupStep.allCases {
      var facts = all
      switch step {
      case .microphone: facts.microphone = false
      case .model: facts.model = false
      case .keyboard: facts.fullAccess = false
      }
      #expect(!facts.isComplete && !facts.has(step), "\(step)")
    }
  }

  /// iOS prepares it only for a keyboard that is switched on and has Full Access.
  @Test func onlyAKeyboardThatCanBeUsedLetsTheModelWait() {
    #expect(loaded.isModelWaiting && !all.isModelWaiting)
    #expect(!SetupFacts(microphone: true, keyboardOn: true, fullAccess: true).isModelWaiting, "there is none")
    for keyboard in [(true, false), (false, true), (nil, false)] as [(Bool?, Bool)] {
      #expect(!SetupFacts(model: true, keyboardOn: keyboard.0, fullAccess: keyboard.1).isModelWaiting, "\(keyboard)")
    }
  }

  @Test func opensUntilItIsFinished() {
    #expect(SetupScreen(isFinished: false, fresh) == .list)
    #expect(SetupScreen(isFinished: false, all) == .tryIt, "left on the last screen")
    #expect(SetupScreen(isFinished: true, all) == nil)
    #expect(SetupScreen(isFinished: true, fresh) == nil, "the banner leads back, not the start")
    #expect(SetupScreen(isFinished: true, loaded) == .update, "after an update, nobody should have to look for it")
  }

  @Test func goesAwayAfterAnUpdateAndBackWhenSomethingIsMissing() {
    #expect(SetupScreen.update.after(loaded) == .update)
    #expect(SetupScreen.update.after(all) == nil)
    #expect(SetupScreen.tryIt.after(all) == .tryIt && SetupScreen.tryIt.after(loaded) == .tryIt)
    #expect(SetupScreen.tryIt.after(fresh) == .list)
    #expect(SetupScreen.list.after(all) == .list, "nobody sees the last check mark")
  }

  @Test func theBannerNamesTheFirstThingThatIsLost() {
    #expect(all.lost == nil)
    #expect(fresh.lost == .microphone)
    #expect(SetupFacts(microphone: true, model: true).lost == .keyboard)
    #expect(SetupFacts(microphone: true, keyboardOn: true, fullAccess: true).lost == .model)
    #expect(loaded.lost == .model, "after an update, iOS prepares the model again")
    #expect(SetupFacts(microphone: true, model: true, keyboardOn: nil).lost == nil, "unknown is not lost")
    #expect(SetupFacts(microphone: true, model: true, keyboardOn: true).lost == nil, "never confirmed")
  }

  @Test func onlyAFreshReportCounts() {
    let now = Date(timeIntervalSince1970: 1000)
    let report = KeyboardReport(at: now)
    #expect(report.confirmsFullAccess(since: now) && !report.confirmsFullAccess(since: now + 1))
  }

  @Test func theAppReadsTheReportOfTheKeyboard() throws {
    let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
    #expect(KeyboardReport.read(from: folder) == nil)
    let report = KeyboardReport(
      at: Date(timeIntervalSince1970: 1000), modelProblem: "it is missing", loadingSince: Date(timeIntervalSince1970: 990),
      readyModel: KeyboardReport.ready("v3"))
    try report.write(to: folder)
    #expect(KeyboardReport.read(from: folder) == report)
  }
}
