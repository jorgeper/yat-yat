import Foundation
import Testing
@testable import YatCore

@MainActor
struct DictationCenterTests {
  private final class FakeMicrophone: Microphone {
    var onEvent: ((Int, MicrophoneEvent) -> Void)?
    var started: [Int] = []
    var stopped: [Int] = []
    func start(_ recording: Int) { started.append(recording) }
    func stop(_ recording: Int) { stopped.append(recording) }
    func send(_ event: MicrophoneEvent, of recording: Int? = nil) { onEvent?(recording ?? started.last!, event) }
  }

  private let microphone = FakeMicrophone()
  private let folder: SharedFolder
  private let events: Events
  private let writer: Writer
  private let sound = MicrophoneEvent.sound([Float](repeating: 0.1, count: 480), rate: 48_000)

  init() {
    folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
    events = Events(process: "test", in: folder)
    writer = Writer(
      events: events, journal: Journal(folder), history: History(folder), modelGuard: ModelGuard(folder, system: ""))
  }

  private func makeCenter(
    quiet: Duration = .seconds(60), lost: Duration = .seconds(60), silent: Duration = .seconds(60), longest: Duration = .seconds(60)
  ) -> DictationCenter {
    var limits = DictationCenter.Limits()
    (limits.quiet, limits.lost, limits.silent, limits.longest) = (quiet, lost, silent, longest)
    return DictationCenter(microphone: microphone, writer: writer, events: events, limits: limits)
  }

  @Test func aDictationFromTapToTap() throws {
    let center = makeCenter()
    var heard = 0
    center.onSound = { heard += Int(Double($0.count) / $1 * 1_000) }
    center.tap()
    #expect(center.phase == .starting)
    microphone.send(.opened(isWireless: false))
    #expect(center.phase == .starting, "an open microphone can still be deaf")
    microphone.send(sound)
    microphone.send(sound)
    #expect(center.phase == .listening)
    #expect(heard == 20)
    #expect(center.listeningSince != nil)

    center.tap()
    #expect(center.phase == .stopping)
    #expect(microphone.stopped == [1])
    microphone.send(sound)
    microphone.send(.closed(reason: "stopped"))
    #expect(center.phase == .ready)
    #expect(center.listeningSince == nil)
    let events = try logged()
    #expect(events.map(\.event) == ["mic.start", "mic.opened", "mic.first_sound", "mic.stop", "mic.closed"])
    #expect(abs((events.last?.seconds ?? 0) - 0.03) < 0.0001)
    #expect(events.last?.loudest.map(Float.init) == 0.1)
  }

  /// Also the silence between two words, which can be exact zeros.
  @Test func allSoundOfADictationBecomesText() async throws {
    let center = makeCenter()
    var text: String?
    writer.onEnd = { if case .text(_, let words) = $1 { text = words } }
    writer.load("ultra") { FakeReader() }
    let sound = FakeReader.sound(words: 5).map { $0 < 0.01 ? 0 : $0 }
    center.tap()
    for start in stride(from: 0, to: sound.count, by: 1_600) {
      microphone.send(.sound(Array(sound[start..<start + 1_600]), rate: 16_000))
    }
    center.tap()
    microphone.send(.closed(reason: "stopped"))
    for _ in 0..<300 where text == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(text == FakeReader.text(words: 5))
  }

  @Test func stopDisablesGuessesWhileTheMicrophoneDeliversTheFinalSyllable() async throws {
    let center = makeCenter()
    var guesses = 0, text: String?
    writer.onGuess = { _, _, _ in guesses += 1 }
    writer.onEnd = { if case .text(_, let words) = $1 { text = words } }
    writer.load("v3") { FakeReader() }
    try await until { writer.model == .ready }
    center.tap()
    microphone.send(.sound(FakeReader.sound(words: 2), rate: 16_000))
    center.tap()
    microphone.send(.sound(FakeReader.sound(words: 3...3), rate: 16_000))
    try await Task.sleep(for: .milliseconds(150))
    microphone.send(.closed(reason: "stopped"))
    try await until { text != nil }
    #expect(guesses == 0)
    #expect(text == FakeReader.text(words: 3))
  }

  @Test func fullStorageStopsTheMicrophoneInsteadOfDroppingTheRest() throws {
    let center = makeCenter()
    var stopped = [Int]()
    center.onStop = { stopped.append($0) }
    let directory = try folder.folder("journal")
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
    center.tap()
    let block = MicrophoneEvent.sound(Array(repeating: 0.1, count: Sound.samples(10)), rate: 16_000)
    for _ in 0..<6 { microphone.send(block) }
    #expect(microphone.stopped == [1])
    #expect(center.phase == .stopping)
    #expect(stopped == [1])
    center.cancel()
    microphone.send(.closed(reason: "cancelled"))
    #expect(stopped == [1])
  }

  @Test func anUnexpectedClosureFreezesTheDestinationOnce() {
    let center = makeCenter()
    var stopped = [Int]()
    center.onStop = { stopped.append($0) }
    center.tap()
    microphone.send(sound)
    microphone.send(.closed(reason: "lost microphone"))
    #expect(stopped == [1])
    center.tap()
    microphone.send(sound)
    center.tap()
    #expect(stopped == [1, 2])
    microphone.send(.closed(reason: "stopped"))
    #expect(stopped == [1, 2])
  }

  @Test func silenceFromAnUnreadyMicrophoneIsNotListening() {
    let center = makeCenter()
    center.tap()
    microphone.send(.sound([Float](repeating: 0, count: 480), rate: 48_000))
    microphone.send(.sound([], rate: 48_000))
    #expect(center.phase == .starting)
  }

  @Test func eventsOfAnEarlierRecordingAreIgnored() {
    let center = makeCenter()
    center.tap()
    microphone.send(.failed(.other("test")))
    center.tap()
    #expect(microphone.started == [1, 2])
    microphone.send(sound, of: 1)
    microphone.send(.closed(reason: "late"), of: 1)
    #expect(center.phase == .starting)
  }

  @Test func nothingRevivesARecordingThatHasEnded() throws {
    let center = makeCenter()
    center.tap()
    microphone.send(.failed(.notAllowed))
    microphone.send(sound)
    microphone.send(.closed(reason: "late"))
    #expect(center.phase == .refused(.notAllowed))
    #expect(center.listeningSince == nil)
    #expect(try logged().map(\.event) == ["mic.start", "mic.failed"])
  }

  @Test func aRefusalIsShownAndTheNextTapTriesAgain() {
    let center = makeCenter()
    center.tap()
    microphone.send(.failed(.notAllowed))
    #expect(center.phase == .refused(.notAllowed))
    center.tap()
    #expect(center.phase == .starting)
  }

  @Test func impatientTapsChangeNothing() throws {
    let center = makeCenter()
    for _ in 0..<3 { center.tap() }
    #expect(center.phase == .starting)
    #expect(center.recording == 1)
    #expect(microphone.stopped.isEmpty)
    microphone.send(sound)
    for _ in 0..<3 { center.tap() }
    #expect(center.phase == .stopping)
    #expect(try stopReasons() == ["tap"])
  }

  @Test func aRefusalAfterACancelIsNotShown() {
    let center = makeCenter()
    center.tap()
    center.cancel()
    microphone.send(.failed(.other("test")))
    #expect(center.phase == .ready)
  }

  @Test func aRecordingWithoutSoundDoesNotReportTheNumbersOfTheLastOne() throws {
    let center = makeCenter()
    center.tap()
    microphone.send(sound)
    center.tap()
    microphone.send(.closed(reason: "stopped"))
    center.tap()
    center.cancel()
    #expect(center.phase == .stopping)
    microphone.send(.closed(reason: "stopped while opening"))
    #expect(center.phase == .ready)
    #expect(try logged().filter { $0.event == "mic.closed" }.map { $0.seconds == 0 && $0.loudest == 0 } == [false, true])
    #expect(try stopReasons() == ["tap", "cancelled"])
  }

  @Test func aCancelledDictationHasNoText() throws {
    let center = makeCenter()
    center.cancel()
    #expect(microphone.stopped.isEmpty)
    for (end, hasText) in [([center.cancel], false), ([center.tap, center.cancel], false), ([center.tap], true)] {
      center.tap()
      microphone.send(sound)
      for tap in end { tap() }  // ✕ counts as long as it is there
      microphone.send(.closed(reason: "stopped"))
      center.cancel()  // too late to change anything
      #expect(center.phase == .ready)
      #expect(writer.isFinishing == hasText)
    }
    #expect(microphone.stopped == [1, 2, 3])
    #expect(try stopReasons() == ["cancelled", "tap", "tap"])
  }

  /// Closing the microphone takes a moment, and iOS can end the keyboard in it. The next one would read what is there.
  @Test func aCancelDeletesTheSoundAtOnce() throws {
    let center = makeCenter(), second = MicrophoneEvent.sound([Float](repeating: 0.1, count: 16_000), rate: 16_000)
    var outcomes = 0
    writer.onEnd = { _, _ in outcomes += 1 }
    func sounds() throws -> Int {
      try FileManager.default.contentsOfDirectory(atPath: folder.folder("journal").path).count { $0.hasSuffix(".pcm") }
    }
    for isOver in [false, true] {
      center.tap()
      microphone.send(second)
      if isOver { center.tap() }
      #expect(try sounds() == 1)
      center.cancel()
      #expect(center.phase == .stopping)
      #expect(try sounds() == 0)
      microphone.send(second)
      microphone.send(.closed(reason: "stopped"))
      #expect(try sounds() == 0, "the last sound comes after the cancel")
    }
    #expect(outcomes == 2)
  }

  @Test func hidingTheKeyboardStopsTheRecording() throws {
    let center = makeCenter()
    center.hidden()
    #expect(microphone.stopped.isEmpty)
    center.tap()
    microphone.send(sound)
    center.hidden()
    #expect(microphone.stopped == [1])
    center.hidden()
    #expect(microphone.stopped == [1])
    microphone.send(.closed(reason: "stopped"))
    #expect(try stopReasons() == ["hidden"])
  }

  @Test func missingSoundIsShownUntilItComesBack() async throws {
    let center = makeCenter(quiet: .milliseconds(200))
    center.tap()
    microphone.send(sound)
    try await until { center.phase == .interrupted }
    microphone.send(sound)
    #expect(center.phase == .listening)
  }

  @Test func missingSoundEndsTheRecording() async throws {
    let center = makeCenter(quiet: .milliseconds(100), lost: .milliseconds(300))
    center.tap()
    microphone.send(sound)
    try await until { center.phase == .stopping }
    #expect(microphone.stopped == [1])
    #expect(try stopReasons() == ["no sound arrives"])
  }

  /// A room is never quite silent.
  @Test func onlyAVoiceKeepsTheMicrophoneOpen() async throws {
    let center = makeCenter(silent: .milliseconds(200))
    center.tap()
    microphone.send(sound)
    for level in [0.1, 0.001] as [Float] {
      try await Task.sleep(for: .milliseconds(300))
      microphone.send(.sound([Float](repeating: level, count: 480), rate: 48_000))
      center.checkForSound()
      #expect(center.phase == (level == 0.1 ? .listening : .stopping))
    }
    #expect(try stopReasons() == ["nobody speaks"])
  }

  /// Who comes back may have allowed it meanwhile.
  @Test func leavingEndsARefusal() {
    let center = makeCenter()
    center.tap()
    microphone.send(.failed(.notAllowed))
    #expect(center.phase == .refused(.notAllowed))
    center.hidden()
    #expect(center.phase == .ready)
  }

  @Test func theLongestDictationEnds() async throws {
    let center = makeCenter(quiet: .seconds(1), longest: .milliseconds(300))
    center.tap()
    microphone.send(sound)
    try await until { center.phase == .stopping }
    #expect(try stopReasons() == ["longest dictation"])
  }

  // MARK: Helpers

  private struct Line: Decodable {
    var event: String
    var reason: String?
    var seconds: Double?
    var loudest: Double?
  }

  private func logged() throws -> [Line] {
    let text = try Data(contentsOf: folder.folder("events").appending(path: "test.jsonl"))
    return try text.split(separator: 10).map { try JSONDecoder().decode(Line.self, from: $0) }
  }

  private func stopReasons() throws -> [String?] { try logged().filter { $0.event == "mic.stop" }.map(\.reason) }

  private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition())
  }
}
