import Foundation
import Synchronization
import Testing

@testable import YatCore

@MainActor
final class WriterTests {
  private let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let folder: SharedFolder
  private let journal: Journal
  private let writer: Writer
  private var outcomes: [Int: String] = [:]
  private var order: [Int] = []
  /// What a dictation says so far.
  private var guesses: [Int: String] = [:]

  init() {
    folder = SharedFolder(url: url)
    journal = Journal(folder)
    writer = Self.makeWriter(folder)
    writer.onGuess = { [unowned self] number, _, text in guesses[number] = text }
    writer.onEnd = { [unowned self] number, outcome in
      order.append(number)
      outcomes[number] = Self.words(outcome)
    }
  }

  // MARK: Dictating

  @Test func showsWordsWhileTheySpeakAndThenTheWholeText() async throws {
    writer.load("ultra") { FakeReader() }
    let sound = FakeReader.sound(words: 20)
    var shown = [""]
    writer.begin(1)
    for second in 0..<sound.count / 16_000 {
      for tenth in 0..<10 {
        writer.add(Array(sound[(second * 16_000 + tenth * 1_600)...].prefix(1_600)), rate: 16_000, to: 1)
      }
      try await until { guesses[1] != nil && guesses[1] != shown.last }
      shown.append(guesses[1]!)
    }
    #expect(zip(shown, shown.dropFirst()).allSatisfy { $1.hasPrefix($0) })
    #expect(outcomes.isEmpty)

    writer.end(1)
    #expect(writer.isFinishing)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: FakeReader.text(words: 20)])
    #expect(!writer.isFinishing)
    #expect(journal.waiting().map(\.text) == [FakeReader.text(words: 20)], "the text would be lost with this process")
  }

  @Test func losesNothingWhileThereIsNoModel() async throws {
    say(words: 3, as: 1)
    writer.load("ultra") { throw ParakeetError.missingOutput("encoder") }
    try await until { writer.model == .failed("missingOutput(\"encoder\")") }
    say(words: 5, as: 2)
    writer.load("ultra") {
      Thread.sleep(forTimeInterval: 0.2)
      return FakeReader()
    }
    say(words: 250, as: 3)  // two and a half minutes, more than one piece
    #expect(writer.isFinishing)
    try await until { outcomes.count == 3 }
    #expect(order == [1, 2, 3])
    #expect(outcomes == [1: FakeReader.text(words: 3), 2: FakeReader.text(words: 5), 3: FakeReader.text(words: 250)])
  }

  @Test func aNewDictationCanBeginBeforeTheLastTextIsThere() async throws {
    writer.load("ultra") { SlowReader() }
    let sound = FakeReader.sound(words: 20)
    writer.begin(1)
    writer.add(Array(sound[..<(sound.count / 2)]), rate: 16_000, to: 1)
    try await until { guesses[1] != nil }
    writer.add(Array(sound[(sound.count / 2)...]), rate: 16_000, to: 1)  // still being read when the next one begins
    writer.end(1)
    writer.begin(2)
    writer.add(FakeReader.sound(words: 4), rate: 16_000, to: 2)
    try await until { guesses[2] != nil }
    #expect(guesses[2] == FakeReader.text(words: 4))
    #expect(outcomes == [1: FakeReader.text(words: 20)])
    writer.end(2)
    try await until { outcomes.count == 2 }
    #expect(outcomes[2] == FakeReader.text(words: 4))
  }

  @Test func withoutSoundNothingIsHeard() async throws {
    writer.begin(1)
    writer.end(1)
    #expect(outcomes == [1: "nothing"])
    #expect(!writer.isFinishing)
    writer.load("ultra") { FakeReader() }
    writer.begin(2)
    writer.add([Float](repeating: 0.0001, count: 16_000), rate: 16_000, to: 2)
    writer.end(2)
    try await until { outcomes.count == 2 }
    #expect(outcomes[2] == "nothing")
    #expect(journal.waiting().isEmpty)
    #expect(journal.leftOver(now: .now + 60).isEmpty)
  }

  // MARK: Cancelling

  @Test func aCancelledDictationCanComeBack() async throws {
    writer.load("ultra") { SlowReader() }
    let sound = FakeReader.sound(words: 12)
    writer.begin(1)
    writer.add(Array(sound[..<(sound.count / 2)]), rate: 16_000, to: 1)  // is being read in this moment
    await Task.yield()
    writer.add(Array(sound[(sound.count / 2)...]), rate: 16_000, to: 1)
    writer.cancel(1)
    #expect(writer.canUndo)
    #expect(!writer.isFinishing)
    try await Task.sleep(for: .seconds(0.5))
    #expect(outcomes.isEmpty)
    #expect(journal.waiting().isEmpty)
    #expect(journal.leftOver(now: .now + 60).isEmpty, "the next keyboard would offer it")

    writer.undo()
    #expect(!writer.canUndo)
    #expect(writer.isFinishing)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: FakeReader.text(words: 12)])
  }

  enum Goodbye: CaseIterable { case nextDictation, leaving }

  @Test(arguments: Goodbye.allCases)
  func aCancelledDictationIsGoneForGood(after goodbye: Goodbye) async throws {
    writer.load("ultra") { FakeReader() }
    writer.begin(1)
    writer.add(FakeReader.sound(words: 5), rate: 16_000, to: 1)
    writer.cancel(1)
    switch goodbye {
    case .nextDictation: writer.begin(2)
    case .leaving: writer.forgetCancelled()
    }
    #expect(!writer.canUndo)
    #expect(outcomes == [1: "dropped"])
    #expect(try sounds().isEmpty)
    writer.undo()
    #expect(!writer.isFinishing)
  }

  @Test func aCancelWithoutSoundLeavesNothing() {
    writer.begin(1)
    writer.cancel(1)
    #expect(outcomes == [1: "dropped"])
    #expect(!writer.canUndo)
  }

  // MARK: When iOS ends or freezes the keyboard

  @Test func theNextProcessReadsWhatWasLeftBehind() async throws {
    let next = Self.makeWriter(folder)
    var found: [Int: String] = [:]
    next.onEnd = { found[$0] = Self.words($1) }
    next.load("ultra") { FakeReader() }
    try await until { next.model == .ready }
    writer.begin(1)
    writer.add(FakeReader.sound(words: 7), rate: 16_000, to: 1)
    next.readLeftOver()
    #expect(!next.isFinishing, "the other process can still go on")

    try leaveBehind()
    next.readLeftOver()
    #expect(next.isFinishing)
    try await until { !found.isEmpty }
    #expect(found == [0: FakeReader.text(words: 7)])
    #expect(journal.waiting().map(\.text) == [FakeReader.text(words: 7)])
    next.readLeftOver()
    #expect(!next.isFinishing)

    // The first process was only frozen, and goes on.
    writer.load("ultra") { FakeReader() }
    writer.add(FakeReader.sound(words: 2), rate: 16_000, to: 1)
    writer.end(1)
    try await until { !outcomes.isEmpty }
    #expect(journal.waiting().map(\.text) == [FakeReader.text(words: 7)])
  }

  /// It could not read it, and nobody else would: it looks as if somebody took care of it.
  @Test func withoutAModelItLeavesTheSoundToOthers() throws {
    say(words: 3, as: 1)
    try leaveBehind()
    let next = Self.makeWriter(folder)
    next.readLeftOver()
    #expect(!next.isFinishing)
  }

  @Test func anotherProcessWasQuicker() async throws {
    say(words: 3, as: 1)
    journal.finish(try #require(journal.leftOver(now: .now + 60).first))
    writer.load("ultra") { FakeReader() }
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: "dropped"])
  }

  @Test func soundThatWaitsForTheModelIsNotLeftBehind() async throws {
    say(words: 3, as: 1)
    try leaveBehind()
    try await until { journal.leftOver().isEmpty }
  }

  @Test func readsAgainAfterAnError() async throws {
    writer.load("ultra") { BrokenReader(readsThatFail: 1) }
    say(words: 3, as: 1)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: "w1 w2 w3"])
  }

  /// iOS can take the model away while the keyboard is not in use.
  @Test func aModelThatNoLongerReadsIsLoadedAgain() async throws {
    writer.load("ultra") { BrokenReader(readsThatFail: .max) }
    say(words: 3, as: 1)
    say(words: 2, as: 2)
    try await until { outcomes == [1: "failed"] && writer.model == .unknown }
    writer.load("ultra") { FakeReader() }
    try await until { outcomes.count == 2 }
    #expect(outcomes[2] == "w1 w2", "its sound was lost with the model")
    try leaveBehind()
    writer.readLeftOver()
    try await until { outcomes.count == 3 }
    #expect(outcomes[0] == "w1 w2 w3")
  }

  @Test func triesOnlyThreeTimesToReadWhatWasLeftBehind() async throws {
    say(words: 3, as: 1)
    for _ in 0..<6 {
      writer.load("ultra") { BrokenReader(readsThatFail: .max) }
      try await until { writer.model == .ready || writer.model == .unknown }
      writer.readLeftOver()
      try await until { !writer.isFinishing }
      try leaveBehind()
    }
    #expect(order == [1, 0, 0, 0])
    #expect(journal.leftOver().count == 1, "the sound has to stay until there is a text")
  }

  @Test func anotherModelTakesOverBetweenTwoDictations() async throws {
    let loaded = Mutex<[String]>([])
    func load(_ name: String) {
      writer.load(name) {
        loaded.withLock { $0.append(name) }
        return FakeReader()
      }
    }
    load("ultra")
    try await until { writer.model == .ready }
    load("ultra")
    #expect(writer.model == .ready)
    writer.begin(1)
    writer.add(FakeReader.sound(words: 3), rate: 16_000, to: 1)
    load("nano")
    #expect(writer.model == .ready, "the operator speaks")
    writer.end(1)
    try await until { !outcomes.isEmpty }
    load("nano")
    try await until { writer.model == .ready }
    say(words: 4, as: 2)
    try await until { outcomes.count == 2 }
    #expect(outcomes == [1: FakeReader.text(words: 3), 2: FakeReader.text(words: 4)])
    #expect(loaded.withLock { $0 } == ["ultra", "nano"])
  }

  /// The storage is full for a moment, or iOS grants access to the folder a little late.
  @Test(arguments: [true, false])
  func soundThatCannotBeKeptAtOnceIsNotLost(isOnlyTheEnd: Bool) async throws {
    writer.load("ultra") { FakeReader() }
    let sound = FakeReader.sound(words: 30), pieces = stride(from: 0, to: sound.count, by: 1_600).map { sound[$0...].prefix(1_600) }
    let folder = try folder.folder("journal")
    func allow(_ isAllowed: Bool) throws {
      for path in try [folder.path] + sounds().map(\.path) {
        try FileManager.default.setAttributes([.posixPermissions: isAllowed ? 0o700 : 0o500], ofItemAtPath: path)
      }
    }
    writer.begin(1)
    for (number, piece) in pieces.enumerated() {
      try allow(isOnlyTheEnd ? number < pieces.count - 5 : number / 20 % 2 == 1)
      writer.add(Array(piece), rate: 16_000, to: 1)
    }
    try allow(true)
    writer.end(1)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: FakeReader.text(words: 30)])
  }

  /// A hole in the middle would change what was said, and nobody would notice.
  @Test func whenNothingCanBeKeptForAMinuteTheSoundEndsThere() async throws {
    let sound = FakeReader.sound(words: 5)
    writer.begin(1)
    writer.add(sound, rate: 16_000, to: 1)
    let file = try #require(try sounds().first)
    try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
    for _ in 0..<130 { writer.add([Float](repeating: 0.1, count: 8_000), rate: 16_000, to: 1) }
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    writer.add([Float](repeating: 0.2, count: 8_000), rate: 16_000, to: 1)
    writer.end(1)
    let all = try journal.sound(of: #require(UUID(uuidString: file.deletingPathExtension().lastPathComponent)), count: .max / 4)
    #expect(all.count == sound.count + 60 * 16_000)
    #expect(!all.contains { $0 > 0.15 })
  }

  @Test func soundThatCannotBeKeptIsAProblemTheOperatorHearsOf() async throws {
    writer.load("ultra") { FakeReader() }
    let journal = try folder.folder("journal")
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: journal.path)
    say(words: 3, as: 1)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: "failed"])
    #expect(try events().contains("Permission denied"), "that its file is missing only follows from that")
  }

  @Test func anEndingIsNotedFromTheTapToTheText() async throws {
    func endings() -> Int { ModelGuard(folder, system: "").endings }
    writer.load("ultra") { FakeReader() }
    try await until { writer.model == .ready }
    for end in [writer.end, writer.cancel] {
      writer.begin(1)
      #expect(endings() == 1)
      writer.add(FakeReader.sound(words: 3), rate: 16_000, to: 1)
      end(1)
      try await until { endings() == 0 }
    }
    writer.undo()
    #expect(endings() == 1)
    try await until { endings() == 0 }
  }

  @Test func onlyATextForgivesEarlierEndings() async throws {
    func endings() -> Int { ModelGuard(folder, system: "").endings }
    ModelGuard(folder, system: "", process: 1_000_001).began(.dictating)
    writer.load("ultra") { FakeReader() }
    try await until { writer.model == .ready }
    writer.begin(1)
    writer.end(1)
    #expect(endings() == 1)
    say(words: 2, as: 2)
    try await until { outcomes.count == 2 }
    #expect(endings() == 0)
  }

  /// iOS ends a keyboard that takes too much memory. The text is worth that risk, a guess is not.
  @Test func withLittleMemoryThereIsATextButNoPreview() async throws {
    let memory = Mutex(Memory(used: 20, peak: 20, left: 157, neuralEngine: 600))
    let writer = Self.makeWriter(folder) { memory.withLock { $0 } }
    var text: String?
    writer.onEnd = { text = Self.words($1) }
    nonisolated(unsafe) let reader = FakeReader()
    writer.load("ultra") { reader }
    try await until { writer.model == .ready }

    memory.withLock { $0.left = 25 }
    writer.begin(1)
    writer.add(FakeReader.sound(words: 10), rate: 16_000, to: 1)
    writer.end(1)
    try await until { text != nil }
    #expect(text == FakeReader.text(words: 10))
    #expect(reader.lengths.count == 2, "one read belongs to loading, and one to the text")
  }

  // MARK: Events

  @Test func eventsHoldNumbersAndNoWords() async throws {
    writer.load("ultra") { FakeReader() }
    say(words: 8, as: 1)
    try await until { outcomes.count == 1 }
    let events = try events()
    #expect(events.contains(#""event":"text.ready""#))
    #expect(events.contains(#""words":8"#))
    #expect(events.contains(#""sound_s":4.9"#))
    #expect(events.contains(#""loudest_level":0.10"#), "the silence level can not be checked, see Q9 in the design")
    #expect(!events.contains("w1"))
  }

  // MARK: Helpers

  /// `process` is a number that no real process has, so it counts as ended as soon as somebody else asks.
  private static func makeWriter(_ folder: SharedFolder, memory: @escaping @Sendable () -> Memory = Memory.now) -> Writer {
    Writer(
      events: Events(process: "test", in: folder), journal: Journal(folder),
      modelGuard: ModelGuard(folder, system: "", process: 1_000_000, memory: memory))
  }

  private static func words(_ outcome: Writer.Outcome) -> String {
    switch outcome {
    case .text(_, let text): text
    case .nothingHeard: "nothing"
    case .dropped: "dropped"
    case .failed: "failed"
    }
  }

  private func events() throws -> String {
    try String(contentsOf: folder.folder("events").appending(path: "test.jsonl"), encoding: .utf8)
  }

  private func say(words: Int, as number: Int) {
    writer.begin(number)
    writer.add(FakeReader.sound(words: words), rate: 16_000, to: number)
    writer.end(number)
  }

  /// As if nobody had touched any sound for a while.
  private func leaveBehind() throws {
    for file in try sounds() { try FileManager.default.setAttributes([.modificationDate: Date.now - 11], ofItemAtPath: file.path) }
  }

  private func sounds() throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: url.appending(path: "journal"), includingPropertiesForKeys: nil)
      .filter { ["pcm", "cancelled"].contains($0.pathExtension) }
  }

  private func until(_ condition: () -> Bool, _ location: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "does not happen", sourceLocation: location)
  }
}

/// Hears nothing but silence at first, so it can be loaded.
private final class BrokenReader: SpeechReader {
  private let reader = FakeReader()
  private var readsThatFail: Int
  init(readsThatFail: Int) { self.readsThatFail = readsThatFail }

  func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    if readsThatFail > 0, sound.contains(where: { $0 != 0 }) {
      readsThatFail -= 1
      throw FakeReader.Broken()
    }
    return try reader.read(sound)
  }
}

private final class SlowReader: SpeechReader {
  private let reader = FakeReader()
  func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    Thread.sleep(forTimeInterval: 0.1)
    return try reader.read(sound)
  }
}

struct ResamplerTests {
  /// Web pages record 48,000 samples a second in pieces of 2,048, and headsets fewer.
  @Test(arguments: [48_000.0, 44_100, 24_000, 16_000, 8_000], [2_048, 30_000])
  func keepsTheSound(rate: Double, piece: Int) {
    func tone(_ rate: Double) -> [Float] { (0..<Int(rate)).map { sin(2 * .pi * 440 * Float($0) / Float(rate)) / 2 } }
    let recorded = tone(rate), expected = tone(16_000)
    let resampler = Resampler(from: rate)
    var converted: [Float] = []
    for start in stride(from: 0, to: recorded.count, by: piece) {
      converted += resampler.convert(Array(recorded[start..<min(start + piece, recorded.count)]))
    }
    #expect((0...32).contains(expected.count - converted.count))
    let differences = zip(converted, expected).dropFirst(200).dropLast(200).map { abs($0 - $1) }
    #expect(differences.max()! < 0.01, "pieces do not fit together")
  }
}
