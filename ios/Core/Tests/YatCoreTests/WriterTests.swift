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
    writer.onGuess = { [weak self] number, _, text in self?.guesses[number] = text }
    writer.onEnd = { [weak self] number, outcome in
      guard let self else { return }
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

  @Test func tenMinutesWaitingForTheModelProduceOneFinalText() async throws {
    let piece = FakeReader.sound(words: 10)
    writer.begin(1)
    let duration = Sound.samples(600)
    let repetitions = duration / piece.count
    for _ in 0..<repetitions {
      writer.add(piece, rate: 16_000, to: 1)
      await Task.yield()  // other tests also use the main actor
    }
    writer.add(Array(repeating: 0, count: duration % piece.count), rate: 16_000, to: 1)
    writer.end(1)
    writer.load("v3") { FakeReader() }
    try await until(attempts: 3_000) { !writer.isFinishing }
    #expect(order == [1])
    #expect(guesses.isEmpty, "a stopped recording must never type provisional text")
    let expected = Array(repeating: FakeReader.text(words: 10), count: repetitions).joined(separator: " ")
    #expect(outcomes[1] == expected)
  }

  @Test func aTransientErrorInTheMiddleOfFinalizationDoesNotDuplicateSound() async throws {
    writer.load("v3") { BrokenReader(readsThatFail: 1) }
    say(words: 110, as: 1)
    try await until { !writer.isFinishing }
    #expect(outcomes[1] == FakeReader.text(words: 110))
    #expect(guesses.isEmpty)
  }

  @Test func aBrokenModelStopsAtTheFailedWindowAndTheNextOneRecoversEverything() async throws {
    let attempts = Mutex(0)
    writer.load("v3") { BrokenReader(readsThatFail: .max) { attempts.withLock { $0 += 1 } } }
    try await until { writer.model == .ready }
    writer.begin(1)
    let piece = FakeReader.sound(words: 5)
    writer.add(piece, rate: 16_000, to: 1)
    try await until { attempts.withLock { $0 > 0 } }
    for _ in 0..<59 { writer.add(piece, rate: 16_000, to: 1) }
    writer.end(1)
    try await until { outcomes[1] == "failed" }
    #expect(attempts.withLock { $0 } == 3, "one preview and at most two attempts at the failed window")
    #expect(writer.model == .unknown)
    // The first full window needs a little more sound before the recognizer chooses a cut.
    struct Failure: Decodable { let sound_s: Double }
    let line = try #require(events().split(separator: "\n").first { $0.contains("text.failed") })
    let read = try JSONDecoder().decode(Failure.self, from: Data(line.utf8)).sound_s
    #expect(read <= Sound.seconds(2 * Parakeet.maxSamples))
    try leaveBehind()
    writer.load("v3") { FakeReader() }
    try await until { writer.model == .ready }
    writer.readLeftOver()
    try await until(attempts: 1_500) { !writer.isFinishing }
    #expect(guesses.isEmpty)
    #expect(outcomes[0] == Array(repeating: FakeReader.text(words: 5), count: 60).joined(separator: " "))
  }

  @Test func endingWhileAGuessIsInFlightSuppressesIt() async throws {
    let reader = PausedReader()
    writer.load("v3") { reader }
    try await until { writer.model == .ready }
    writer.begin(1)
    writer.add(FakeReader.sound(words: 4), rate: 16_000, to: 1)
    try await until { reader.started.withLock { $0 } }
    writer.end(1)
    reader.resume.signal()
    try await until { !outcomes.isEmpty }
    #expect(guesses.isEmpty)
    #expect(outcomes == [1: FakeReader.text(words: 4)])
  }

  @Test func renewalDoesNotKeepAnAbandonedWriterAlive() {
    weak var abandoned: Writer?
    do {
      let pending = Self.makeWriter(folder)
      abandoned = pending
      pending.begin(1)
    }
    #expect(abandoned == nil)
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

  /// Even in the middle of a guess, which comes back after the sound is gone.
  @Test func aCancelledDictationIsGoneAtOnce() async throws {
    writer.load("ultra") { SlowReader() }
    try await until { writer.model == .ready }
    writer.begin(1)
    writer.add(FakeReader.sound(words: 5), rate: 16_000, to: 1)  // is being read in this moment
    await Task.yield()
    writer.cancel(1)
    #expect(outcomes == [1: "dropped"])
    #expect(!writer.isFinishing)
    #expect(try sounds().isEmpty)
    writer.cancel(1)  // there is nothing left to cancel
    try await Task.sleep(for: .seconds(0.5))
    #expect(outcomes == [1: "dropped"])
    #expect(journal.waiting().isEmpty && journal.leftOver(now: .now + 60).isEmpty, "the next keyboard would offer it")
    say(words: 3, as: 2)
    try await until { outcomes.count == 2 }
    #expect(outcomes[2] == FakeReader.text(words: 3), "the next one has words of the cancelled one")
  }

  @Test func aCancelWithoutSoundLeavesNothing() throws {
    writer.begin(1)
    writer.cancel(1)
    #expect(outcomes == [1: "dropped"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.folder("journal").path).isEmpty)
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
    #expect(outcomes[1] == "dropped", "only the process that stored the text may deliver it")
  }

  /// It could not read it, and nobody else would: it looks as if somebody took care of it.
  @Test func withoutAModelItLeavesTheSoundToOthers() throws {
    say(words: 3, as: 1)
    try leaveBehind()
    let next = Self.makeWriter(folder)
    next.readLeftOver()
    #expect(!next.isFinishing)
  }

  @Test(arguments: [false, true])
  func aTruncatedJournalCannotDeliverAnIncompleteText(readOnly: Bool) async throws {
    say(words: 10, as: 1)
    let file = try #require(try sounds().first)
    let handle = try FileHandle(forWritingTo: file)
    try handle.truncate(atOffset: UInt64(2 * Sound.rate))
    try handle.close()
    let directory = try folder.folder("journal")
    if readOnly { try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path) }
    writer.load("v3") { FakeReader() }
    try await until { !writer.isFinishing }
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    #expect(outcomes[1] == "unsaved")
    #expect(journal.waiting().isEmpty)
    try leaveBehind()
    let next = Self.makeWriter(folder)
    next.load("v3") { FakeReader() }
    try await until { next.model == .ready }
    next.readLeftOver()
    try await until { !next.isFinishing }
    #expect(journal.waiting().isEmpty)
  }

  @Test(arguments: [true, false])
  func aCompetingResultWinsEvenIfOurReaderHasAlreadyStarted(hearsWords: Bool) async throws {
    let reader = PausedReader(hearsWords: hearsWords)
    say(words: 3, as: 1)
    writer.load("v3") { reader }
    try await until { reader.started.withLock { $0 } }
    let id = try #require(journal.leftOver(now: .now + 60).first)
    try journal.store("The other text.", for: id)
    reader.resume.signal()
    try await until { !writer.isFinishing }
    #expect(outcomes[1] == "dropped")
    #expect(journal.waiting().map(\.text) == ["The other text."])
  }

  @Test func silenceAlsoNeedsToWinTheJournalWrite() async throws {
    let reader = PausedReader(hearsWords: false)
    say(words: 3, as: 1)
    writer.load("v3") { reader }
    try await until { reader.started.withLock { $0 } }
    let directory = try folder.folder("journal")
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
    reader.resume.signal()
    try await until { !writer.isFinishing }
    #expect(outcomes[1] == "failed")
    #expect(journal.leftOver(now: .now + 60).count == 1)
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

  /// Without its last words, the text would look whole.
  @Test func aTextWaitsForItsLastWords() async throws {
    writer.load("ultra") { FakeReader() }
    let sound = FakeReader.sound(words: 6)
    writer.begin(1)
    writer.add(Array(sound.dropLast(16_000)), rate: 16_000, to: 1)
    let file = try #require(try sounds().first)
    try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
    writer.add(sound.suffix(16_000), rate: 16_000, to: 1)
    writer.end(1)
    try await Task.sleep(for: .seconds(1.5))
    #expect(outcomes.isEmpty)
    #expect(try Date.now.timeIntervalSince(#require(writer.waitsSince)) > 1.4)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: FakeReader.text(words: 6)])
    #expect(writer.waitsSince == nil)
  }

  /// With 23 pieces a second, an iPhone Duo wrote a gigabyte in 70 minutes.
  @Test func keepsTheSoundInPiecesThatAreWorthIt() {
    let sound = [Float](repeating: 0.1, count: 16_000)
    func kept() -> Int { (try? sounds())?.first.flatMap { try? Data(contentsOf: $0) }.map { $0.count / 2 } ?? 0 }
    writer.begin(1)
    var sizes: [Int] = []
    for piece in 0..<10 {
      writer.add(Array(sound[(piece * 1_600)...].prefix(1_600)), rate: 16_000, to: 1)
      sizes.append(kept())
    }
    #expect(sizes == [0, 0, 4_800, 4_800, 4_800, 9_600, 9_600, 9_600, 14_400, 14_400])
    writer.end(1)
    #expect(kept() == 16_000, "the last syllable is missing")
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

  @Test(arguments: [true, false])
  func soundThatCannotBeKeptIsAProblemTheOperatorHearsOf(hasModel: Bool) async throws {
    writer.patience = .milliseconds(100)
    if hasModel { writer.load("ultra") { FakeReader() } }
    let journal = try folder.folder("journal")
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: journal.path)
    say(words: 3, as: 1)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: "unsaved"])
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

  // MARK: What the operator has chosen

  /// If only the text were cleaned, the keyboard could not tell which words it has typed already.
  @Test func guessesAndTextAreCleanedAlike() async throws {
    writer.choices.fillers = ["w2"]
    writer.choices.dictionary = [Cleanup.Entry(heard: "w4", written: "four")]
    writer.load("ultra") { FakeReader() }
    writer.begin(1)
    writer.choices.fillers = []  // counts for the next dictation
    writer.add(FakeReader.sound(words: 5), rate: 16_000, to: 1)
    try await until { guesses[1] == "w1 w3 four w5" }
    writer.end(1)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: "w1 w3 four w5"])
    #expect(try events().contains("\"cleaned\":1,"))
    say(words: 3, as: 2)
    try await until { outcomes.count == 2 }
    #expect(outcomes[2] == "w1 w2 w3")
  }

  @Test func aDictationOfNothingButFillersIsNothing() async throws {
    writer.choices.fillers = ["w1", "w2"]
    writer.load("ultra") { FakeReader() }
    try await until { writer.model == .ready }  // so there is a guess before the text
    say(words: 2, as: 1)
    try await until { !outcomes.isEmpty }
    #expect(outcomes == [1: "nothing"])
    #expect(guesses.isEmpty)
    #expect(journal.waiting().isEmpty)
    #expect(History(folder).entries().isEmpty)
  }

  /// The app can switch it off while iOS has frozen the keyboard, with a text on its way. So only the file counts.
  @Test func keepsTextsOnlyWhenTheOperatorWantsThat() async throws {
    let app = Settings(folder)
    writer.load("ultra") { FakeReader() }
    for (words, keepsHistory) in [(1, false), (2, true), (3, false)] {
      writer.choices.keepsHistory = !keepsHistory  // an old copy
      app.keepsHistory = keepsHistory
      say(words: words, as: words)
      try await until { outcomes.count == words }
    }
    #expect(History(folder).entries().map(\.text) == ["w1 w2"])
    #expect(History(folder).entries().first?.model == "ultra")
  }

  // MARK: Helpers

  /// `process` is a number that no real process has, so it counts as ended as soon as somebody else asks.
  private static func makeWriter(_ folder: SharedFolder, memory: @escaping @Sendable () -> Memory = Memory.now) -> Writer {
    Writer(
      events: Events(process: "test", in: folder), journal: Journal(folder), history: History(folder),
      modelGuard: ModelGuard(folder, system: "", process: 1_000_000, memory: memory))
  }

  private static func words(_ outcome: Writer.Outcome) -> String {
    switch outcome {
    case .text(_, let text): text
    case .nothingHeard: "nothing"
    case .dropped: "dropped"
    case .unsaved: "unsaved"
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
      .filter { $0.pathExtension == "pcm" }
  }

  private func until(
    attempts: Int = 500, _ condition: () -> Bool, _ location: SourceLocation = #_sourceLocation
  ) async throws {
    for _ in 0..<attempts where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "does not happen", sourceLocation: location)
  }
}

/// Hears nothing but silence at first, so it can be loaded.
private final class BrokenReader: SpeechReader {
  private let reader = FakeReader()
  private var readsThatFail: Int
  private let onFailure: () -> Void
  init(readsThatFail: Int, onFailure: @escaping () -> Void = {}) {
    self.readsThatFail = readsThatFail
    self.onFailure = onFailure
  }

  func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    if readsThatFail > 0, sound.contains(where: { $0 != 0 }) {
      onFailure()
      readsThatFail -= 1
      throw FakeReader.Broken()
    }
    return try reader.read(sound)
  }
}

/// Hold the first non-silent read until the test has stopped recording or another writer has won.
private final class PausedReader: SpeechReader, Sendable {
  let started = Mutex(false)
  let resume = DispatchSemaphore(value: 0)
  let hearsWords: Bool

  init(hearsWords: Bool = true) { self.hearsWords = hearsWords }

  func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    guard sound.contains(where: { $0 != 0 }) else { return [] }
    let wasStarted = started.withLock { flag in
      defer { flag = true }
      return flag
    }
    if !wasStarted {
      guard resume.wait(timeout: .now() + 10) == .success else { throw FakeReader.Broken() }
    }
    return hearsWords ? try FakeReader().read(sound) : []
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
