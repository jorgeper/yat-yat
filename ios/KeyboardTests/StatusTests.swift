import Testing
import UIKit
import YatCore

/// What the keyboard says and offers while somebody uses it.
@MainActor
final class StatusTests {
  private let microphone = FakeMicrophone()
  private let events: Events
  private let journal: Journal
  private let writer: Writer
  private let center: DictationCenter
  private let delivery: Delivery
  private let controller = UIInputViewController()

  init() {
    let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
    events = Events(process: "test", in: folder)
    journal = Journal(folder)
    writer = Writer(events: events, journal: journal, history: History(folder), modelGuard: ModelGuard(folder, system: ""))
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
    #expect(status == Status(recording: .starting, isMoving: true), "a word that only flashes disturbs")
    speak()
    #expect(status == Status(recording: .listening(since: try #require(center.listeningSince))))
    center.tap()
    expect("Dictate")  // the text is there in a blink, and nobody waits for the keys
    microphone.send(.closed(reason: "stopped"))
    #expect(writer.isFinishing && status.recording == nil && status.key == .init())
    try await until { !writer.isFinishing }
    expect("Dictate")
  }

  /// A long dictation, or one before the model is ready. The next one can begin meanwhile.
  @Test func theKeysDoNotWaitForALateText() async throws {
    writer.load("ultra") {
      Thread.sleep(forTimeInterval: 3.5)
      return Reader()
    }
    dictate()
    expect("Dictate")
    #expect(status.isMoving)
    try await until { !status.key.detail.isEmpty }
    #expect(status.key.detail.hasPrefix("Text follows, "))
    #expect(status.isMoving)
    try await until { !writer.isFinishing }
    expect("Dictate")
  }

  @Test func aCallTakesTheMicrophone() async throws {
    var limits = DictationCenter.Limits()
    limits.quiet = .milliseconds(100)
    let center = DictationCenter(microphone: microphone, writer: writer, events: events, limits: limits)
    center.tap()
    speak()
    try await until { center.phase == .interrupted }
    let status = Status.now(center, writer, delivery, missing: nil)
    #expect((status.recording, status.notice) == (.paused, "Paused. Microphone in use"))
  }

  @Test func reportsAStorageFailureEvenWithoutAModel() {
    delivery.ended(1, .unsaved)
    expect("Couldn’t save audio", "Check available storage")
  }

  @Test func aModelThatDoesNotLoad() async throws {
    writer.load("ultra") {
      Thread.sleep(forTimeInterval: 4)
      throw CancellationError()
    }
    expect("Dictate")  // usually the model is there in a second, and nobody needs to know
    try await Task.sleep(for: .seconds(2.1))
    tap()
    speak()
    #expect(status.notice?.hasPrefix("Getting ready, ") == true, "it listens, and no words appear")
    stop()
    try await until { !isLoading }
    expect("The model did not load", "Tap to try again")
    writer.load("ultra") { Reader() }
    try await until { !writer.isFinishing }
    expect("Dictate")
  }

  /// After an install or an update, iOS takes a minute to get the model ready.
  @Test func duringTheOneTimeSetupThereIsNothingToTap() throws {
    let id = UUID()
    try journal.append([0], to: id)
    try journal.store("Good morning.", for: id)
    delivery.refresh()
    func now() -> Status { .now(center, writer, delivery, missing: .preparing(0.5)) }
    #expect(now() == Status(missing: .preparing(0.5), isMoving: true))
    tap()
    speak()
    #expect(now().recording == status.recording && now().missing == nil, "who speaks already goes on")
    stop()
    writer.load("ultra") {
      Thread.sleep(forTimeInterval: 1)
      return Reader()
    }
    #expect(now() == Status(missing: .preparing(0.5), isMoving: true), "the text follows, but the next dictation has to wait")
    tap()
    microphone.send(.failed(.notAllowed))
    #expect(now() == Status(missing: .preparing(0.5), isMoving: true), "a second line about the same")
  }

  /// Without this, a keyboard that could not see anything at first would keep its keys.
  @Test func looksAgainUntilTheModelIsThere() async throws {
    #expect(status == Status(isMoving: true))
    writer.load("ultra") { Reader() }
    #expect(status == Status(isMoving: true))
    try await until { writer.model == .ready }
    #expect(status == Status())
  }

  @Test func aCancelledDictationLeavesNothing() async throws {
    writer.load("ultra") { Reader() }
    try await until { writer.model == .ready }  // on a busy Mac, the key would say that it is loading
    tap()
    speak()
    center.cancel()
    expect("Dictate")
    microphone.send(.closed(reason: "stopped"))
    expect("Dictate")
    #expect(status == Status())
  }

  /// Words spoken now would be lost, and nobody expects that after such a time.
  @Test func aLongStartHasAName() async throws {
    tap()
    try await Task.sleep(for: .seconds(1.6))
    #expect(status == Status(recording: .starting, notice: "Starting…"))
  }

  /// Nothing was said, so nothing is written.
  @Test(arguments: [true, false])
  func anEndBeforeTheFirstSound(isCancelled: Bool) {
    tap()
    if isCancelled { center.cancel() } else { center.stop(because: "test") }
    #expect(center.phase == .stopping)
    expect("Dictate")
  }

  @Test func offersATextThatStandsNowhere() throws {
    let id = UUID()
    try journal.append([0], to: id)
    try journal.store("Good morning.", for: id)
    delivery.refresh()
    expect("Dictate", offer: "Good morning.")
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
    expect("Nothing heard")
    try await until { status.key == .init() }  // after a moment, as on the Mac
    delivery.ended(0, .failed(CancellationError()))
    expect("Dictate", "No text yet, trying again")
    delivery.ended(1, .unsaved)
    expect("Couldn’t save audio", "Check available storage")
    checkRoom(for: status.key)
  }

  @Test(arguments: [
    (.notAllowed, "Allow the microphone"), (.unavailable, "No microphone"), (.taken, "The microphone is taken"),
    (.other("busy"), "The microphone did not start"),
  ] as [(MicrophoneFailure, String)])
  func saysWhyItCannotRecord(failure: MicrophoneFailure, message: String) {
    tap()
    microphone.send(.failed(failure))
    expect(message, status.key.detail)
    #expect(!status.key.detail.isEmpty)
    checkRoom(for: status.key)
  }

  @Test func allWordsFit() {
    for (message, detail) in [
      (nil, "Text follows, 59 s"), (nil, "No text yet, trying again"), ("Nothing heard", ""),
      ("The model did not load", "Tap to try again"),
    ] as [(String?, String)] { checkRoom(for: .init(message: message, detail: detail)) }
  }

  /// On every iPhone and in every way to hold it, in all sizes and layouts.
  private func checkRoom(for content: DictateKey.Content, _ location: SourceLocation = #_sourceLocation) {
    let looks = Settings.Size.allCases.flatMap { size in Settings.Layout.allCases.map { (size, $0) } }
    for ((size, layout), screen) in looks.flatMap({ look in AppleKeys.Screen.allCases.map { (look, $0) } }) {
      let panel = KeyPanel(), key = panel.row.dictate
      panel.look = Look(.init(layout, size), on: screen)
      key.content = content
      panel.frame = CGRect(x: 0, y: 0, width: screen.room + 2 * panel.look.apple.margin, height: panel.height)
      panel.layoutIfNeeded()
      func labels(in view: UIView) -> [UILabel] { view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) } }
      for label in labels(in: key) where !label.isHidden && label.text?.isEmpty == false {
        let needed = label.intrinsicContentSize.width * DictateKey.smallest, frame = label.convert(label.bounds, to: key)
        #expect(needed <= frame.width + 0.5, "\(label.text!) in \(size), \(screen)", sourceLocation: location)
        #expect(key.bounds.insetBy(dx: 7, dy: 1).contains(frame), "\(label.text!) in \(size), \(screen): \(frame)", sourceLocation: location)
      }
    }
  }

  // MARK: Helpers

  private var status: Status { .now(center, writer, delivery, missing: nil) }

  /// Nobody records, and these words on the wide key.
  private func expect(_ title: String, _ detail: String = "", offer: String? = nil, at location: SourceLocation = #_sourceLocation) {
    #expect(status.recording == nil, sourceLocation: location)
    #expect((status.key.message ?? "Dictate", status.key.detail) == (title, detail), sourceLocation: location)
    #expect(status.offer == offer, sourceLocation: location)
  }

  private var isLoading: Bool { if case .loading = writer.model { true } else { false } }

  private func tap() {
    center.tap()
    delivery.began(center.recording, showsPreview: true)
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
