import Testing
import UIKit
import YatCore

/// What the keyboard says and offers while somebody uses it.
@MainActor
final class StatusTests {
  private let microphone = FakeMicrophone()
  private let journal: Journal
  private let writer: Writer
  private let center: DictationCenter
  private let delivery: Delivery
  private let controller = UIInputViewController()

  init() {
    let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
    let events = Events(process: "test", in: folder)
    journal = Journal(folder)
    writer = Writer(events: events, journal: journal, modelGuard: ModelGuard(folder, system: ""))
    center = DictationCenter(microphone: microphone, writer: writer, events: events)
    delivery = Delivery(events: events, journal: journal) { [controller] in controller }
    writer.onGuess = { [delivery] in delivery.heard($0, $1, $2) }
    writer.onEnd = { [delivery] in delivery.ended($0, $1) }
  }

  @Test func fromTheFirstTapToTheText() async throws {
    expect("Dictate")
    writer.load("ultra") { Reader() }
    try await until { writer.model == .ready }
    expect("Dictate")
    tap()
    expect("Starting")  // words spoken now would be lost
    speak()
    #expect(status == Status(key: .sound(level: center.level)))
    #expect(center.level > 0)
    center.tap()
    guard case .sound = status.key else { return #expect(Bool(false), "the bars vanish before the microphone is closed") }
    microphone.send(.closed(reason: "stopped"))
    expect("Dictate")
    try await until { !writer.isFinishing }
    expect("Dictate")
  }

  @Test func withoutAModel() async throws {
    writer.load("ultra") {
      Thread.sleep(forTimeInterval: 2.5)
      throw CancellationError()
    }
    expect("Dictate")  // usually the model is there in a second, and nobody needs to know
    try await until { words.detail.hasPrefix("Getting ready, ") }
    dictate()
    #expect(words.detail.hasPrefix("Text follows, "))
    try await until { !isLoading }
    expect("Try again", "CancellationError()")
    writer.load("ultra") { throw NoModel() }
    try await until { words.title != "Try again" && !isLoading }
    expect("No speech model", "Get it in the YatYat app")
    writer.load("ultra") { Reader() }
    try await until { !writer.isFinishing }
    expect("Dictate")
  }

  @Test func aCancelCanBeTakenBack() async throws {
    writer.load("ultra") { Reader() }
    try await until { writer.model == .ready }  // on a busy Mac, the key would say that it is loading
    tap()
    speak()
    center.cancel()
    microphone.send(.closed(reason: "stopped"))
    expect("Dictate", offer: .undo)
    writer.undo()
    expect("Dictate")
  }

  /// Nobody wants to see the bars of a dictation that has not even begun.
  @Test func aCancelBeforeTheFirstSound() {
    tap()
    center.cancel()
    #expect(center.phase == .stopping)
    expect("Dictate")
  }

  @Test func offersATextThatStandsNowhere() throws {
    let id = UUID()
    try journal.append([0], to: id)
    try journal.store("Good morning.", for: id)
    delivery.refresh()
    expect("Dictate", offer: .insert("Good morning."))
    tap()
    #expect(status.offer == nil, "it stands in the way while somebody speaks")
    center.cancel()
    microphone.send(.closed(reason: "stopped"))
    delivery.discard()
    expect("Dictate")
  }

  @Test func withoutWords() async throws {
    writer.load("ultra") { Reader(words: []) }
    dictate()
    try await until { !writer.isFinishing }
    expect("Dictate", "Nothing heard")
    delivery.ended(0, .failed(CancellationError()))
    expect("Dictate", "No text yet, it tries again")
  }

  @Test(arguments: [
    (.noFullAccess, "Full Access off"), (.notAllowed, "Microphone off"), (.unavailable, "No microphone"), (.taken, "Microphone in use"),
    (.other("busy"), "Try again"),
  ] as [(MicrophoneFailure, String)])
  func saysWhyItCannotRecord(failure: MicrophoneFailure, title: String) {
    tap()
    microphone.send(.failed(failure))
    #expect(words.title == title)
    #expect(!words.detail.isEmpty)
  }

  // MARK: Helpers

  private var status: Status { .now(center, writer, delivery) }

  private var words: (title: String, detail: String) {
    if case .words(let title, let detail, _) = status.key { (title, detail) } else { ("", "") }
  }

  private func expect(_ title: String, _ detail: String = "", offer: KeyRow.Offer? = nil, at location: SourceLocation = #_sourceLocation) {
    #expect(words == (title, detail), sourceLocation: location)
    #expect(status.offer == offer, sourceLocation: location)
  }

  private var isLoading: Bool { if case .loading = writer.model { true } else { false } }

  private func tap() {
    center.tap()
    delivery.began(center.recording)
  }

  private func speak() { microphone.send(.sound([Float](repeating: 0.1, count: 32_000), rate: 16_000)) }

  private func dictate() {
    tap()
    speak()
    stop()
  }

  private func stop() {
    center.tap()
    microphone.send(.closed(reason: "stopped"))
  }

  private func until(_ condition: () -> Bool, _ location: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "does not happen", sourceLocation: location)
  }
}

private final class FakeMicrophone: Microphone {
  var onEvent: ((Int, MicrophoneEvent) -> Void)?
  private var recording = 0
  func start(_ recording: Int) { self.recording = recording }
  func stop(_ recording: Int) {}
  func send(_ event: MicrophoneEvent) { onEvent?(recording, event) }
}

private final class Reader: SpeechReader {
  private let words: [String]
  init(words: [String] = ["Good", "morning."]) { self.words = words }

  func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    Thread.sleep(forTimeInterval: 0.1)
    guard sound.contains(where: { $0 != 0 }) else { return [] }
    return words.enumerated().map { Word(text: $1, start: $0 * 4_000, end: ($0 + 1) * 4_000) }
  }
}
