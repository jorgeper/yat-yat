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
    writer = Writer(events: events, journal: Journal(folder), modelGuard: ModelGuard(folder, system: ""))
  }

  private func makeCenter(quiet: Duration = .seconds(60), lost: Duration = .seconds(60), longest: Duration = .seconds(60)) -> DictationCenter {
    var limits = DictationCenter.Limits()
    (limits.quiet, limits.lost, limits.longest) = (quiet, lost, longest)
    return DictationCenter(microphone: microphone, writer: writer, events: events, limits: limits)
  }

  @Test func aDictationFromTapToTap() throws {
    let center = makeCenter()
    center.tap()
    #expect(center.phase == .starting)
    microphone.send(.opened(device: "iPhone Microphone"))
    #expect(center.phase == .starting, "an open microphone can still be deaf")
    microphone.send(sound)
    microphone.send(sound)
    #expect(center.phase == .listening)
    #expect(center.level > 0)
    #expect(center.listeningSince != nil)

    center.tap()
    #expect(center.phase == .stopping)
    #expect(microphone.stopped == [1])
    microphone.send(sound)
    microphone.send(.closed(reason: "stopped"))
    #expect(center.phase == .ready)
    #expect(center.level == 0)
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
    writer.load { FakeReader() }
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
    microphone.send(.failed(.noFullAccess))
    microphone.send(sound)
    microphone.send(.closed(reason: "late"))
    #expect(center.phase == .refused(.noFullAccess))
    #expect(center.level == 0)
    #expect(center.listeningSince == nil)
    #expect(try logged().map(\.event) == ["mic.start", "mic.failed"])
  }

  @Test func aRefusalIsShownAndTheNextTapTriesAgain() {
    let center = makeCenter()
    center.tap()
    microphone.send(.failed(.noFullAccess))
    #expect(center.phase == .refused(.noFullAccess))
    center.tap()
    #expect(center.phase == .starting)
  }

  @Test func aRefusalAfterACancelIsNotShown() {
    let center = makeCenter()
    center.tap()
    center.tap()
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
    center.tap()
    #expect(center.phase == .stopping)
    microphone.send(.closed(reason: "stopped while opening"))
    #expect(center.phase == .ready)
    #expect(try logged().filter { $0.event == "mic.closed" }.map { $0.seconds == 0 && $0.loudest == 0 } == [false, true])
    #expect(try stopReasons() == ["tap", "cancelled"])
  }

  @Test func aCancelledDictationHasNoTextButCanComeBack() throws {
    let center = makeCenter()
    center.cancel()
    #expect(microphone.stopped.isEmpty)
    for isCancelled in [true, false] {
      center.tap()
      #expect(!writer.canUndo, "the next dictation has begun")
      microphone.send(sound)
      if isCancelled { center.cancel() } else { center.tap() }
      center.cancel()  // too late to change anything
      microphone.send(.closed(reason: "stopped"))
      #expect(center.phase == .ready)
      #expect(writer.canUndo == isCancelled)
      #expect(writer.isFinishing != isCancelled)
    }
    #expect(microphone.stopped == [1, 2])
    #expect(try stopReasons() == ["cancelled", "tap"])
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
    #expect(center.level == 0)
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

  @Test func theLongestDictationEnds() async throws {
    let center = makeCenter(quiet: .seconds(1), longest: .milliseconds(300))
    center.tap()
    microphone.send(sound)
    try await until { center.phase == .stopping }
    #expect(try stopReasons() == ["longest dictation"])
  }

  @Test(arguments: [(0, 0), (0.001, 0), (0.01, 0.4), (0.3162, 1), (1, 1)] as [(Float, Double)])
  func loudnessFollowsTheEar(amplitude: Float, expected: Double) {
    #expect(abs(DictationCenter.loudness([amplitude, -amplitude]) - expected) < 0.01)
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
