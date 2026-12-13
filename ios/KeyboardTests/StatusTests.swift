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
    writer.onEnd = { [delivery] in delivery.ended($0, $1) }
  }

  @Test func fromTheFirstTapToTheText() async throws {
    expect("Tap and speak.")
    writer.load { Reader() }
    try await until { writer.model == .ready }
    expect("Tap and speak.")
    tap()
    expect("")
    speak()
    try await until { writer.preview.text != "" }
    #expect(status == Status(text: writer.preview))
    center.tap()
    microphone.send(.closed(reason: "stopped"))
    #expect(status == Status(text: .init(tentative: writer.preview.text)), "firm words would look like the result")
    try await until { !writer.isFinishing }
    expect("Good morning.", .insertAgain)
    tap()
    expect("")
  }

  @Test func withoutAModel() async throws {
    writer.load {
      Thread.sleep(forTimeInterval: 0.3)
      throw CancellationError()
    }
    #expect(status.text.settled.hasPrefix("Preparing the speech model, 0 s."))
    tap()
    speak()
    #expect(status.text.settled.hasPrefix("Preparing the speech model"), "nobody says why no words appear")
    stop()
    #expect(status.text.settled.hasPrefix("Preparing the speech model"), "pale words that never come")
    try await until { writer.model != .unknown && !isLoading }
    expect("The speech model does not work: CancellationError()", .tryAgain)
    writer.load { Reader() }
    try await until { !writer.isFinishing }
    expect("Good morning.", .insertAgain)
  }

  @Test func aCancelCanBeTakenBack() async throws {
    writer.load { Reader() }
    tap()
    speak()
    center.cancel()
    microphone.send(.closed(reason: "stopped"))
    expect("Cancelled.", .undo)
    writer.undo()
    try await until { !writer.isFinishing }
    expect("Good morning.", .insertAgain)
  }

  @Test func aWaitingTextComesBeforeEverythingElse() async throws {
    for number in 1...2 {
      let id = UUID()
      try journal.append([0], to: id)
      try journal.store("Text \(number).", for: id)
      if number == 2 { #expect(journal.claim(id)) }
    }
    delivery.refresh()
    expect("Text 1.", .insert, .discard)
    delivery.discard()
    expect("Text 2.", .insertAgain, .discard)  // it may have arrived already
    writer.load { throw CancellationError() }
    try await until { writer.model != .unknown && !isLoading }
    expect("Text 2.", .insertAgain, .discard)
    delivery.discard()
    expect("The speech model does not work: CancellationError()", .tryAgain)
  }

  @Test func withoutWords() async throws {
    writer.load { Reader(words: []) }
    dictate()
    try await until { !writer.isFinishing }
    expect("Nothing heard.")
    delivery.ended(0, .failed(CancellationError()))
    expect("No text yet. The keyboard tries again by itself, with the sound that it could keep: CancellationError()")
  }

  @Test(arguments: [
    (.noFullAccess, "Full Access"), (.notAllowed, "allow the microphone"), (.unavailable, "Lockdown Mode"), (.other("busy"), "busy"),
  ] as [(MicrophoneFailure, String)])
  func saysWhyItCannotRecord(failure: MicrophoneFailure, words: String) {
    tap()
    microphone.send(.failed(failure))
    #expect(status.text.settled.contains(words))
    #expect(status.offers.isEmpty)
  }

  // MARK: Helpers

  private var status: Status { .now(center, writer, delivery) }

  private func expect(_ text: String, _ offers: Status.Offer..., at location: SourceLocation = #_sourceLocation) {
    #expect(status == Status(text: .init(settled: text), offers: offers), sourceLocation: location)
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
