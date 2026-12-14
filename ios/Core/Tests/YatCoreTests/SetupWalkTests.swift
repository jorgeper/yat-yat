import Foundation
import Testing

@testable import YatCore

struct SetupWalkTests {
  private let fresh = SetupFacts()
  private let mic = SetupFacts(microphone: true)
  private let keys = SetupFacts(microphone: true, keyboardOn: true, fullAccess: true)
  private let loaded = SetupFacts(microphone: true, keyboardOn: true, fullAccess: true, model: true)
  private let all = SetupFacts(microphone: true, keyboardOn: true, fullAccess: true, model: true, modelWorks: true)

  @Test func aNewPersonStartsAtTheWelcome() { #expect(SetupWalk(fresh).step == .welcome) }

  @Test func theButtonOfTheWelcomeNeedsNoFact() {
    var walk = SetupWalk(fresh)
    walk.goOn()
    #expect(walk.step == .microphone)
    walk.goOn()
    #expect(walk.step == .microphone, "here it does")
    walk.update(mic)
    #expect(walk.step == .keyboard)
  }

  @Test func whoHasBeenHereStartsAtTheFirstGateThatIsNotMet() {
    #expect(SetupWalk(mic).step == .keyboard)
    #expect(SetupWalk(keys).step == .model)
    #expect(SetupWalk(all).step == .tryIt)
    #expect(SetupWalk(SetupFacts(model: true)).step == .microphone)
  }

  @Test func theKeyboardNeedsBothFacts() {
    #expect(!SetupFacts(keyboardOn: true).isMet(.keyboard, []))
    #expect(SetupFacts(keyboardOn: true, fullAccess: true).isMet(.keyboard, []))
    #expect(!SetupFacts(keyboardOn: false, fullAccess: true).isMet(.keyboard, []), "an old report counts although it is off")
    #expect(SetupFacts(keyboardOn: nil, fullAccess: true).isMet(.keyboard, []), "iOS hides the list, but the keyboard has reported")
  }

  @Test func everyGateHasAWayOnWithoutItsFact() {
    var walk = SetupWalk(fresh)
    walk.goOn()
    for next in [SetupStep.keyboard, .model, .tryIt] {
      walk.skip()
      #expect(walk.step == next)
    }
    #expect(SetupWalk(fresh, skips: walk.skips).step == .tryIt, "asked again after a new start")
    #expect(walk.facts.lost == .microphone, "the banner does not let it be forgotten")
  }

  @Test func whatWasPutOffCanBeDoneFromTheLastScreen() {
    var walk = SetupWalk(mic, skips: [.keyboard, .model])
    walk.fix(.keyboard)
    #expect(walk.step == .keyboard && !walk.isMet)
    walk.update(keys)
    #expect(walk.step == .tryIt)
  }

  @Test func movesOnByItselfWhenTheGateOpens() {
    var walk = SetupWalk(mic)
    walk.update(keys)
    #expect(walk.step == .model)
    walk.update(loaded)
    #expect(walk.step == .model, "iOS still prepares the model, and the keyboard would keep people waiting")
    walk.update(all)
    #expect(walk.step == .tryIt)
  }

  /// iOS prepares it only for a keyboard that is switched on and has Full Access.
  @Test func onlyAKeyboardThatCanBeUsedLetsTheModelWait() {
    #expect(loaded.isModelWaiting && !all.isModelWaiting)
    #expect(!SetupFacts(microphone: true, keyboardOn: true, fullAccess: true).isModelWaiting, "there is none")
    for keyboard in [(true, false), (false, true), (nil, false)] as [(Bool?, Bool)] {
      let facts = SetupFacts(microphone: true, keyboardOn: keyboard.0, fullAccess: keyboard.1, model: true)
      #expect(!facts.isModelWaiting && facts.isMet(.model, []), "\(keyboard) would never open this gate")
    }
  }

  /// As for somebody who has used the app before it had this setup: only the report of the keyboard is missing.
  @Test func passesOverWhatIsMetAlready() {
    let start = SetupWalk(SetupFacts(microphone: true, keyboardOn: true, model: true, modelWorks: true))
    #expect(start.step == .keyboard)
    var (seen, skipped) = (start, start)
    seen.update(all)
    skipped.skip()
    #expect(seen.step == .tryIt && skipped.step == .tryIt)
  }

  @Test func neverTakesAwayAPageThatSomebodyReads() {
    var walk = SetupWalk(mic)
    walk.go(to: .microphone)
    walk.update(keys)
    #expect(walk.step == .microphone && walk.isReview)
    #expect(walk.jump == .model)
    walk.go(to: .model)
    #expect(walk.step == .model)
  }

  @Test func nothingLeadsPastTheFrontier() {
    var walk = SetupWalk(mic)
    walk.go(to: .model)
    #expect(walk.step == .keyboard)
    walk.goOn()
    #expect(walk.step == .keyboard)
    #expect(SetupStep.allCases.filter(walk.canGo) == [.welcome, .microphone, .keyboard])
  }

  @Test func backAndNextFollowTheOrder() {
    var walk = SetupWalk(all, fromTheTop: true)
    #expect(walk.back == nil && walk.next == .microphone && walk.jump == .tryIt)
    for step in SetupStep.allCases.dropFirst() {
      let last = walk.step
      walk.goOn()
      #expect(walk.step == step && walk.back == last)
    }
    #expect(walk.next == nil && walk.jump == nil)
  }

  @Test func noJumpWhenContinueLeadsThere() {
    var walk = SetupWalk(mic)
    walk.go(to: .microphone)
    #expect(walk.isReview && walk.jump == nil)
  }

  @Test func againFromTheTopWhateverIsMet() { #expect(SetupWalk(all, fromTheTop: true).step == .welcome) }

  @Test func fixLeadsToTheBrokenStepAndBackToTheEnd() {
    var walk = SetupWalk(all)
    walk.update(keys)  // the model is gone
    #expect(walk.step == .tryIt, "the last page must not jump away")
    walk.fix(.model)
    #expect(walk.step == .model && !walk.isMet)
    walk.update(all)
    #expect(walk.step == .tryIt)
  }

  @Test func aFactThatGetsLostLocksTheWay() {
    var walk = SetupWalk(keys)
    walk.update(SetupFacts(microphone: false, keyboardOn: true, fullAccess: true))
    #expect(walk.step == .model && walk.frontier == .microphone)
    #expect(!walk.canGo(to: .model) && walk.canGo(to: .microphone))
  }

  @Test func theSetupOpensUntilItIsFinished() {
    #expect(SetupStart(isComplete: true, all) == .app)
    #expect(SetupStart(isComplete: false, all) == .setup, "left at the last page")
    #expect(SetupStart(isComplete: true, fresh) == .app, "the banner leads back, not the start")
    #expect(SetupStart(isComplete: true, loaded) == .gettingReady, "after an update, nobody should have to look for it")
  }

  @Test func theBannerNamesTheFirstThingThatIsLost() {
    #expect(all.lost == nil)
    #expect(SetupFacts().lost == .microphone)
    #expect(mic.lost == .keyboard)
    #expect(keys.lost == .model)
    #expect(loaded.lost == .model, "after an update, iOS prepares the model again")
    #expect(SetupFacts(microphone: true, keyboardOn: nil, model: true).lost == nil, "unknown is not lost")
    #expect(SetupFacts(microphone: true, keyboardOn: true, model: true).lost == nil, "vouched for, or never confirmed")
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
      readyModel: KeyboardReport.ready("ultra"))
    try report.write(to: folder)
    #expect(KeyboardReport.read(from: folder) == report)
  }
}
