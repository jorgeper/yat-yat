import Foundation
import Synchronization
import Testing
@testable import YatCore

struct ModelGuardTests {
  typealias Phase = ModelGuard.Phase
  typealias Refusal = ModelGuard.Refusal
  typealias Surroundings = ModelGuard.Surroundings

  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let file: URL
  private let simulator = Surroundings(limit: nil, left: nil, freeStorage: 0, isCacheWritable: false)
  /// As without Full Access: nothing can be written.
  private let noFolder = SharedFolder(url: URL(filePath: "/dev/null"))

  init() throws { file = try SharedFolder(url: folder).folder("endings").appending(path: "keyboard.json") }

  // MARK: Measurements

  @Test(arguments: [
    (131, 60, 3, true, nil),
    (130.9, 60, 3, true, .limitTooLow(130.9)),
    (131, 59.9, 3, true, .memoryFull(59.9)),
    (131, 60, 2.9, true, .storageFull(2.9)),
    (131, 60, 3, false, .cacheNotWritable),
    (77, 50, 3, true, .limitTooLow(77)),  // an iPhone 13 Pro: less use of memory would not help
    (131, 60, 0, false, .storageFull(0)),  // the test write fails only because the phone is full
  ] as [(Double, Double, Double, Bool, Refusal?)])
  func theModelIsLoadedOnlyWhereItFits(limit: Double, left: Double, storage: Double, cache: Bool, expected: Refusal?) {
    let phone = Surroundings(limit: limit, left: left, freeStorage: storage, isCacheWritable: cache)
    #expect(ModelGuard(noFolder, system: "").refusal(before: phone) == expected)
  }

  /// As on an iPhone that gives a keyboard 177 MB. The keyboard itself uses 20.
  @Test(arguments: [(100, 59, true), (99, 59, false), (100, 60, false)] as [(Double, Double, Bool)])
  func theModelIsKeptOnlyOutsideTheCount(neuralEngine: Double, grown: Double, fits: Bool) throws {
    let measured = Mutex(Memory(used: 20, peak: 20, left: 157, neuralEngine: 0)), loads = Mutex(0)
    let keyboard = ModelGuard(noFolder, system: "") { measured.withLock { $0 } }
    func load() throws {
      _ = try keyboard.load {
        loads.withLock { $0 += 1 }
        measured.withLock { $0 = Memory(used: 20 + grown, peak: 100, left: 157 - grown, neuralEngine: neuralEngine) }
        return FakeReader()
      }
    }
    if fits { return try load() }
    for _ in 1...2 {
      #expect(throws: Refusal.notOnNeuralEngine(grown: grown, neuralEngine: neuralEngine)) { try load() }
      measured.withLock { $0 = Memory(used: 20, peak: 100, left: 157, neuralEngine: 0) }  // the model is released
    }
    #expect(loads.withLock { $0 } == 1, "every tap would load it again, in vain")
    keyboard.forgive()
    #expect(throws: (any Error).self) { try load() }
    #expect(loads.withLock { $0 } == 2)
  }

  /// iOS may need none any more, and only the operator can decide to try.
  @Test(arguments: [{ $0.forgive() }, { $0.expectsPreparedModel() }] as [@Sendable (ModelGuard) -> Void])
  func storageIsNoReasonAfterASecondTapOrWithAPreparedModel(then: @Sendable (ModelGuard) -> Void) {
    let keyboard = ModelGuard(noFolder, system: "")
    let phone = Surroundings(limit: 177, left: 150, freeStorage: 2.9, isCacheWritable: true)
    #expect(keyboard.refusal(before: phone) == .storageFull(2.9))
    then(keyboard)
    #expect(keyboard.refusal(before: phone) == nil)
  }

  @Test func aModelThatDoesNotFitIsNotLoaded() {
    let keyboard = ModelGuard(noFolder, system: "") { Memory(used: 27, peak: 27, left: 50, neuralEngine: 0) }
    #expect(throws: Refusal.limitTooLow(77)) {
      try keyboard.load {
        Issue.record("it was loaded")
        return FakeReader()
      }
    }
  }

  @Test(arguments: [(26, true), (25.9, false), (nil, true)] as [(Double?, Bool)])
  func aReadNeedsRoom(left: Double?, hasRoom: Bool) {
    let keyboard = ModelGuard(noFolder, system: "") { Memory(used: 150, peak: 150, left: left, neuralEngine: 600) }
    #expect(keyboard.hasRoomForRead() == hasRoom)
  }

  @Test func withoutAKnownLimitEveryMeasurementIsGoodEnough() throws {
    #expect(ModelGuard(noFolder, system: "").refusal(before: simulator) == nil)
    let measured = Mutex(Memory(used: 20, peak: 20, left: nil, neuralEngine: 0))
    _ = try ModelGuard(noFolder, system: "") { measured.withLock { $0 } }.load {
      measured.withLock { $0.used = 720 }
      return FakeReader()
    }
  }

  @Test func aTestWriteShowsWhetherThePreparedModelCanBeKept() throws {
    let caches = folder.appending(path: "caches")
    try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
    #expect(Surroundings(.now(), caches: caches).isCacheWritable, "before the first load, its folder is missing")
    #expect(try FileManager.default.contentsOfDirectory(atPath: caches.path).isEmpty)

    let process = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
    let cache = caches.appending(path: "\(process)/com.apple.e5rt.e5bundlecache")
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    #expect(Surroundings(.now(), caches: caches).isCacheWritable)
    #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)

    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: cache.path)
    #expect(!Surroundings(.now(), caches: caches).isCacheWritable)
  }

  @Test func freeStorageIsCountedInGB() throws {
    let bytes = try FileManager.default.attributesOfFileSystem(forPath: folder.path)[.systemFreeSize] as? Int
    #expect(try abs(Surroundings(.now(), caches: folder).freeStorage - Double(#require(bytes)) / 1e9) < 1)
  }

  // MARK: Loading

  @Test func anEndingWhileLoadingIsNoted() throws {
    let keyboard = nextKeyboard()
    _ = try keyboard.load {
      #expect(nextKeyboard().endings == 1, "nobody would know that iOS ended the keyboard here")
      return FakeReader()
    }
    #expect(nextKeyboard().endings == 0)
  }

  @Test func theFirstReadIsPartOfLoading() throws {
    let reader = FakeReader()
    _ = try nextKeyboard().load { reader }
    #expect(reader.lengths == [16_000], "the model shows only while it reads where it lies")
    reader.failures = [.error]
    #expect(throws: FakeReader.Broken.self) { try nextKeyboard().load { reader } }
    #expect(nextKeyboard().endings == 0, "an error is no ending")
  }

  @Test func aModelThatIsNotAllowedIsNotLoaded() {
    nextKeyboard().began(.dictating)
    nextKeyboard().began(.dictating)
    #expect(throws: Refusal.endedTwice(.dictating)) {
      try nextKeyboard(expecting: .endedTwice(.dictating)).load {
        Issue.record("it was loaded")
        return FakeReader()
      }
    }
  }

  // MARK: Endings

  @Test(arguments: [Phase.loading, .dictating])
  func twoEndingsInARowPauseTheKeyboard(phase: Phase) {
    nextKeyboard().began(phase)
    nextKeyboard().began(phase)
    nextKeyboard(expecting: .endedTwice(phase))
  }

  @Test(arguments: [Phase.loading, .dictating])
  func leavingTheKeyboardNeverCounts(phase: Phase) {
    for _ in 1...2 {
      let keyboard = nextKeyboard()
      keyboard.began(phase)
      keyboard.left()
      keyboard.began(phase)  // the thread of the model can begin after the keyboard was hidden
    }
    nextKeyboard()
  }

  @Test func afterComingBackAnEndingCountsAgain() {
    for refusal in [nil, nil, Refusal.endedTwice(.loading)] {
      let keyboard = nextKeyboard(expecting: refusal)
      keyboard.began(.loading)
      keyboard.left()
      keyboard.returned()
    }
  }

  @Test(arguments: [Phase.loading, .dictating])
  func anEndingAfterTheWorkDoesNotCount(phase: Phase) {
    for finish in [ModelGuard.completed, ModelGuard.cancelled] {
      let keyboard = nextKeyboard()
      keyboard.began(phase)
      finish(keyboard)(phase)
    }
    nextKeyboard().began(phase)  // the only one that counts
    nextKeyboard()
  }

  @Test func aFinishedLoadClearsItsOwnEndings() {
    nextKeyboard().began(.loading)
    nextKeyboard().completed(.loading)
    nextKeyboard().began(.loading)
    nextKeyboard()
  }

  @Test func aFinishedLoadDoesNotClearEndingsWhileDictating() {
    for refusal in [nil, nil, Refusal.endedTwice(.dictating)] {
      let keyboard = nextKeyboard(expecting: refusal)
      keyboard.began(.loading)
      keyboard.began(.dictating)
      keyboard.completed(.loading)
    }
  }

  @Test func aFinishedDictationClearsAllEndings() {
    nextKeyboard().began(.loading)
    nextKeyboard().began(.dictating)
    nextKeyboard().completed(.dictating)
    nextKeyboard().began(.loading)
    nextKeyboard().began(.dictating)
    nextKeyboard()
  }

  @Test(arguments: [Phase.loading, .dictating])
  func aCancelledDictationClearsNothing(phase: Phase) {
    for refusal in [nil, nil, Refusal.endedTwice(phase)] {
      let keyboard = nextKeyboard(expecting: refusal)
      keyboard.began(phase)
      keyboard.began(.dictating)
      keyboard.cancelled(.dictating)
    }
  }

  @Test(arguments: [[Phase.loading, .dictating], [.dictating, .loading]])
  func aDictationThatWaitsForTheModelIsNotAtFault(order: [Phase]) {
    for refusal in [nil, nil, Refusal.endedTwice(.loading)] {
      let keyboard = nextKeyboard(expecting: refusal)
      order.forEach(keyboard.began)
    }
  }

  @Test func finishingADictationDoesNotEndTheNextOne() {
    let keyboard = nextKeyboard()
    keyboard.began(.dictating)
    keyboard.began(.dictating)
    keyboard.completed(.dictating)
    nextKeyboard().began(.dictating)
    nextKeyboard(expecting: .endedTwice(.dictating))
  }

  @Test func thePauseLastsADayFromTheLastEnding() {
    let day = 24.0 * 60 * 60
    nextKeyboard().began(.dictating)
    let first = Date.now
    nextKeyboard().began(.dictating)
    let second = Date.now
    nextKeyboard(at: first + day, expecting: .endedTwice(.dictating))
    nextKeyboard(at: second + day)
    nextKeyboard(at: first - 30 * day)  // the clock was a month ahead when iOS ended them, and is right again
  }

  @Test func anUpdateForgivesAllEndings() {
    nextKeyboard().began(.dictating)
    nextKeyboard().began(.dictating)
    nextKeyboard(of: "the next version").began(.dictating)
    nextKeyboard(of: "the next version")
  }

  @Test func tryAgainForgivesAllEndings() {
    nextKeyboard().began(.dictating)
    nextKeyboard().began(.dictating)
    nextKeyboard(expecting: .endedTwice(.dictating)).forgive()
    nextKeyboard().began(.dictating)
    nextKeyboard()
  }

  @Test func aKeyboardCountsAsEndedOnceItsProcessIsGone() throws {
    nextKeyboard().began(.loading)
    let other = nextKeyboard(1)  // always runs, and allows no signals, like the keyboard of another app on the iPhone
    other.began(.loading)
    let process = try startProcess()
    nextKeyboard(process).began(.loading)
    other.left()  // the operator switched apps before, but iOS told the old keyboard only now
    nextKeyboard()
    end(process)
    nextKeyboard(expecting: .endedTwice(.loading))
  }

  @Test func leavingDoesNotCountEvenIfIOSNeverToldTheKeyboard() throws {
    nextKeyboard().began(.loading)
    let process = try startProcess()
    nextKeyboard(process).began(.loading)  // the operator switches apps, and iOS freezes this one at once
    let next = nextKeyboard()
    next.began(.loading)
    next.cancelled(.loading)
    end(process)
    nextKeyboard()
  }

  @Test func twoKeyboardsAtOnceDoNotBreakTheFile() async throws {
    try await withThrowingTaskGroup { group in
      for keyboard in [nextKeyboard(), nextKeyboard()] {
        group.addTask {
          for _ in 1...100 {
            keyboard.began(.loading)
            _ = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
          }
        }
      }
      try await group.waitForAll()
    }
  }

  @Test func anUnreadableFileCountsAsEmpty() throws {
    try Data("{".utf8).write(to: file)
    nextKeyboard().began(.loading)
    nextKeyboard().began(.loading)
    nextKeyboard(expecting: .endedTwice(.loading))
  }

  @Test func withoutFullAccessNothingIsCounted() {
    for process in endedProcesses.prefix(3) {
      let keyboard = ModelGuard(noFolder, system: "", process: process)
      #expect(keyboard.refusal(before: simulator) == nil)
      keyboard.began(.loading)
    }
  }

  // MARK: Helpers

  /// A real process, for a keyboard that runs first and is gone later.
  private func startProcess() throws -> pid_t {
    var process: pid_t = 0
    var arguments = [strdup("sleep"), strdup("60"), nil]
    try #require(posix_spawn(&process, "/bin/sleep", nil, nil, &arguments, nil) == 0)
    return process
  }

  private func end(_ process: pid_t) {
    kill(process, SIGKILL)
    waitpid(process, nil, 0)
  }

  /// No real process has such a high number.
  private let endedProcesses: ClosedRange<pid_t> = 1_000_000 ... .max

  /// A new keyboard process that asks whether it may load the model. The one before it is gone, and nobody says why.
  @discardableResult
  private func nextKeyboard(
    _ process: pid_t? = nil, of system: String = "this version", at date: Date = .now,
    expecting refusal: Refusal? = nil, _ location: SourceLocation = #_sourceLocation
  ) -> ModelGuard {
    let keyboard = ModelGuard(SharedFolder(url: folder), system: system, process: process ?? endedProcesses.randomElement()!)
    #expect(keyboard.refusal(before: simulator, now: date) == refusal, sourceLocation: location)
    return keyboard
  }
}
