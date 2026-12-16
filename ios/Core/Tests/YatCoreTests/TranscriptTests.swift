import Foundation
import Testing

@testable import YatCore

/// Uses a reader that needs no model: it finds made-up words in made-up sound, and fails when a test wants it to.
struct TranscriptTests {
  private let reader = FakeReader()
  private func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Sound.samples(seconds)) }

  @Test func writesEveryWordOnce() throws {
    var transcript = Transcript()
    var shown: [Substring] = []
    let sound = FakeReader.sound(words: 100)
    for second in 0..<61 {
      transcript.append(Array(sound[(second * Sound.rate)..<((second + 1) * Sound.rate)]))
      let words = try transcript.guess(with: reader).split(separator: " ")
      #expect(words.starts(with: shown.dropLast(2)), "an old word has changed")
      #expect(words.count >= shown.count, "a word that was shown is gone")
      shown = words
    }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 100))
    #expect(reader.lengths.max()! <= Parakeet.maxSamples)
    #expect(reader.lengths.count < 80, "sound that was read for good is read again")
  }

  @Test func readsNoMoreThanItNeeds() throws {
    var transcript = Transcript()
    let sound = FakeReader.sound(words: 100)
    transcript.append(sound)
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 100))
    let cuts = reader.lengths.count / 2  // for each, all that fits into a read, and then what is before the cut
    #expect(cuts == 4)
    #expect(reader.lengths.reduce(0, +) == sound.count + cuts * Parakeet.maxSamples)
  }

  /// For the model, every sound is a text of its own, with a capital letter at its start and a full stop at its end.
  @Test func aSentenceGoesOnBehindACut() throws {
    reader.writesSentences = true
    var transcript = Transcript()
    let sound = FakeReader.sound(words: 60)
    for start in stride(from: 0, to: sound.count, by: Sound.rate) {
      transcript.append(Array(sound[start..<min(start + Sound.rate, sound.count)]))
      let guess = try transcript.guess(with: reader)
      #expect(!guess.dropLast().contains("."), "\(guess)")
    }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 60).capitalizedStart + ".")

    var other = Transcript()
    other.append(sound)
    #expect(try other.finish(with: reader) == FakeReader.text(words: 60).capitalizedStart + ".", "nobody made a guess")
  }

  /// The pause is so long that no read hears both sides of it. Only the small letter shows that the sentence goes on.
  @Test func aSmallLetterStartsNoSentence() throws {
    (reader.writesSentences, reader.writesCapitals) = (true, false)
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + silence(5) + FakeReader.sound(words: 19...30))
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 30) + ".")
  }

  @Test func aCapitalLetterStartsASentence() throws {
    reader.writesSentences = true
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + silence(5) + FakeReader.sound(words: 19...30))
    let text = FakeReader.text(words: 30).replacing("w18 w19", with: "w18. W19").capitalizedStart + "."
    #expect(try transcript.finish(with: reader) == text, "the full stop of a sentence that ends at a cut is gone")
  }

  /// Two windows end with the same word, and only the second one ends a sentence.
  @Test func everyCutHasItsOwnSign() throws {
    reader.writesSentences = true
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + FakeReader.sound(words: 9...18) + silence(9) + FakeReader.sound(words: 19...30))
    let text = try transcript.finish(with: reader)
    #expect(text.contains("w18 w9") && text.contains("w18. W19"), "\(text)")
  }

  /// As in "am 15. und 16. Dezember": the read that goes on behind the cut has written the full stop, too.
  @Test func aFullStopInsideASentenceStays() throws {
    reader.abbreviation = 18
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 30))
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 30).replacing("w18", with: "w18."))
  }

  /// The read that goes on behind the cut is only there for the signs and the capital letters.
  @Test func theReadAcrossACutChangesNoWord() throws {
    (reader.writesSentences, reader.writesCapitals) = (true, false)
    reader.failures = [.otherWords]
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 30))
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 30) + ".")
  }

  /// Parakeet's usual failure. Each time, another way to read the same sound helps.
  @Test(arguments: [[.nothing], [.nothing, .nothing], [.oneWord], [.oneWord, .nothing]] as [[FakeReader.Failure]])
  func repeatsAReadThatHearsTooLittle(failures: [FakeReader.Failure]) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 10))
    _ = try transcript.guess(with: reader)
    reader.failures = failures
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 10))
  }

  /// Ultra guessed "for at the end of the day" when "for at the peril" was all that somebody had said.
  @Test func aLongerGuessIsNotBetter() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 4))
    reader.failures = [.invention]
    #expect(try transcript.guess(with: reader).split(separator: " ").count == 7)
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 4))
    reader.failures = [.invention]
    _ = try transcript.guess(with: reader)
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 4))
  }

  /// The words that were shown end up in two windows: up to w18, and from w19. A window has one read that goes on
  /// behind the cut, and then up to three. In each of these places, no read hears anything, and nothing is lost or doubled.
  @Test(arguments: 0..<4) func keepsShownWordsThatNoReadHears(goodReads: Int) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 22))
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 22))

    transcript.append(FakeReader.sound(words: 23...60))
    reader.failures = Array(repeating: .none, count: goodReads) + [.nothing, .nothing, .nothing]
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 60))
  }

  @Test func emptyReadsTakeNoWordAway() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 20))
    _ = try transcript.guess(with: reader)
    reader.failures = [.nothing, .nothing, .nothing, .nothing]
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 20))
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 20))
  }

  /// After 2 s without a word, the read that goes on behind the cut hears only w19 to w21 there.
  @Test func anEmptyGuessTakesNoWordAwayBehindACut() throws {
    var transcript = Transcript()
    transcript.append(silence(2) + FakeReader.sound(words: 30))
    reader.failures = [.none, .none, .nothing]
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 21))
  }

  /// A short word at the end of a long dictation. Only the read that goes on behind the cut hears it.
  @Test func aSingleWordBehindACutStays() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + silence(2) + FakeReader.sound(words: 19...19) + silence(1.5))
    reader.failures = [.none, .none, .nothing, .nothing, .nothing, .nothing]
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 19))
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 19))
  }

  /// The read that goes on behind the cut has taken the word for the end of the sentence.
  @Test func aSingleWordBehindACutEndsNoSentence() throws {
    reader.writesSentences = true
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + silence(2) + FakeReader.sound(words: 19...19) + silence(1.5))
    _ = try transcript.guess(with: reader)
    transcript.append(FakeReader.sound(words: 20...22))
    for text in try [transcript.guess(with: reader), transcript.finish(with: reader)] {
      #expect(text.hasSuffix(" w22.") && !text.dropLast().contains("."), "\(text)")
    }
  }

  /// Somebody has coughed behind the last word, and one read writes "Yeah." for it. No other one hears anything.
  @Test func aMadeUpWordDoesNotStay() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 22) + silence(2) + (0..<Sound.rate).map { _ in Float.random(in: -0.04...0.04) })
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 22) + " Yeah.")
    reader.failures = [.nothing, .none, .nothing, .nothing, .nothing]
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 22))
    _ = try transcript.guess(with: reader)
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 22))
  }

  @Test(arguments: 0..<4) func canBeReadAgainAfterAnError(good: Int) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 70))
    reader.failures = Array(repeating: .none, count: good) + [.error]
    #expect(throws: FakeReader.Broken.self) { try transcript.finish(with: reader) }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 70))
  }

  /// The second try hears nothing behind the cut. The guess before the error still knows how the sentence goes on there.
  @Test func anErrorChangesNothing() throws {
    reader.writesSentences = true
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 22))
    _ = try transcript.guess(with: reader)
    transcript.append(FakeReader.sound(words: 23...30))
    reader.failures = [.none, .error, .nothing]
    #expect(throws: FakeReader.Broken.self) { try transcript.finish(with: reader) }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 30).capitalizedStart + ".")
  }

  /// Parakeet writes "Okay." for silence.
  @Test func doesNotReadSilence() throws {
    var transcript = Transcript()
    transcript.append((0..<40 * Sound.rate).map { _ in Float.random(in: -0.0005...0.0005) })
    #expect(try transcript.finish(with: reader) == "")
    #expect(reader.lengths.isEmpty)
  }

  /// Parakeet wrote "en general los ciudadanos que tienen el servicio" for the noise of a room. Here, somebody says
  /// nothing more for longer than two windows.
  @Test func doesNotReadTheRoomBehindTheLastWord() throws {
    let noise = (0..<40 * Sound.rate).map { _ in Float.random(in: -0.015...0.015) }
    var transcript = Transcript()
    for sound in [FakeReader.sound(words: 22)] + stride(from: 0, to: noise.count, by: Sound.rate).map({ Array(noise[$0..<$0 + Sound.rate]) }) {
      transcript.append(sound)
      #expect(try transcript.guess(with: reader) == FakeReader.text(words: 22))
    }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 22))

    var other = Transcript()
    other.append(noise)
    #expect(try other.finish(with: reader).hasPrefix("Yeah."), "this reader writes nothing for noise, so the test shows nothing")
  }

  /// After a longer pause, the read across the cut hasn't heard any of the softer speech yet.
  @Test(arguments: [0.0, 4, 20], [true, false]) func softWordsBehindACutAreRead(pause: Double, preview: Bool) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + silence(pause) + FakeReader.sound(words: 19...60).map { $0 / 10 })
    if preview { #expect(try transcript.guess(with: reader) == FakeReader.text(words: 60)) }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 60))
  }

  @Test func aSingleQuietNoiseAfterAPauseDoesNotStartSpeech() {
    let noise = [Float](repeating: 0.01, count: Sound.samples(0.5))
    #expect(Sound.isSilent((silence(1) + noise + silence(1))[...], room: 0.02))
  }

  /// The second window holds a pause and a cough, and no word until its cut.
  @Test func softWordsBehindACoughAreRead() throws {
    let cough = (0..<Sound.samples(0.3)).map { _ in Float.random(in: -0.1...0.1) }
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 22) + silence(7) + cough + silence(4) + FakeReader.sound(words: 23...60).map { $0 / 10 })
    reader.failures = [.none, .none, .none, .nothing, .nothing, .nothing]
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 60))
  }

  /// Softer than any voice, so the window behind the cut is never read. The read that goes on there has heard three words.
  @Test func noGuessShowsWhatTheWholeTextWillLack() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 18) + FakeReader.sound(words: 19...28).map { $0 / 100 })
    #expect(try transcript.guess(with: reader) == FakeReader.text(words: 21))
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 21))
  }

  /// `Parakeet.read` adds silence behind the sound, and the model can write something for it.
  @Test func dropsWordsThatStartBehindTheSound() {
    let words = [0, 16_000, 17_279, 17_280, 20_480].map { Word(text: "\($0)", start: $0, end: $0) }
    #expect(Parakeet.spoken(words, in: 16_000).map(\.text) == ["0", "16000", "17279"])
  }

  @Test func keepsTwoDictationsApart() async throws {
    let recognizer = Recognizer()
    await #expect(throws: RecognizerError.notLoaded) { try await recognizer.guess(UUID(), adding: []) }
    try await recognizer.load { FakeReader() }
    let first = UUID(), second = UUID()
    let sound = FakeReader.sound(words: 10)
    _ = try await recognizer.guess(first, adding: Array(sound[..<(3 * Sound.rate)]))
    _ = try await recognizer.guess(second, adding: FakeReader.sound(words: 2))
    #expect(try await recognizer.finish(first, adding: Array(sound[(3 * Sound.rate)...])) == FakeReader.text(words: 10))
    #expect(try await recognizer.finish(second, adding: []) == "w1 w2")

    _ = try await recognizer.guess(second, adding: sound)
    await recognizer.forget(second)
    for dictation in [first, second] {
      #expect(try await recognizer.finish(dictation, adding: []) == "", "the sound of a dictation that is over stays in memory")
    }
  }

  @Test func keepsTheSoundOfADictationWhenAReadFails() async throws {
    let recognizer = Recognizer(), dictation = UUID()
    try await recognizer.load {
      let reader = FakeReader()
      reader.failures = [.error]
      return reader
    }
    await #expect(throws: FakeReader.Broken.self) { try await recognizer.finish(dictation, adding: FakeReader.sound(words: 5)) }
    #expect(try await recognizer.finish(dictation, adding: []) == FakeReader.text(words: 5))
  }
}

/// A word is 0.2 s long and 0.4 s of near silence follow, or 0.5 s after the words 8, 18, 28 and so on. Windows end in
/// these longer pauses. The loudness of a word says which one it is, also when it is 10 or 100 times as soft.
final class FakeReader: SpeechReader {
  enum Failure { case none, nothing, oneWord, otherWords, invention, error }
  struct Broken: Error {}

  private static let word = Sound.samples(0.2), gap = Sound.samples(0.4), longGap = Sound.samples(0.5)

  /// What goes wrong in the next reads, one after the other.
  var failures: [Failure]
  /// The first word gets a capital letter, and a full stop follows the last one.
  var writesSentences = false
  var writesCapitals = true
  /// This word always has a full stop, wherever it stands.
  var abbreviation: Int?
  private(set) var lengths: [Int] = []

  init(failures: [Failure] = []) { self.failures = failures }

  static func text(words: Int) -> String { (1...words).map { "w\($0)" }.joined(separator: " ") }

  static func sound(words: Int) -> [Float] { sound(words: 1...words) }

  static func sound(words: ClosedRange<Int>) -> [Float] {
    words.flatMap {
      [Float](repeating: 0.1 + Float($0) / 1_000, count: word) + [Float](repeating: 0.0001, count: $0 % 10 == 8 ? longGap : gap)
    }
  }

  func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    lengths.append(sound.count)
    let failure = failures.isEmpty ? .none : failures.removeFirst()
    if failure == .error { throw Broken() }
    var words: [Word] = []
    var start: Int?
    for (i, sample) in zip(0..., sound + [0]) {
      if sample > 0.001 {
        start = start ?? i
      } else if let begin = start {
        // Half a word is enough to hear it, as with a real model.
        if i - begin > Self.word / 2 {
          var loudness = sound[sound.startIndex + begin]
          while loudness < 0.1 { loudness *= 10 }
          let number = Int((loudness * 1_000 - 100).rounded())
          words.append(Word(text: number == abbreviation ? "w\(number)." : "w\(number)", start: begin, end: i))
        }
        start = nil
      }
    }
    if words.isEmpty, sound.contains(where: { abs($0) > 0.005 }) { words = [Word(text: "Yeah.", start: 0, end: 0)] }
    if writesSentences, let last = words.indices.last {
      if writesCapitals { words[0].text = words[0].text.capitalizedStart }
      words[last].text += "."
    }
    return switch failure {
    case .nothing: []
    case .oneWord: Array(words.prefix(1))
    case .otherWords: words.map { Word(text: "x" + $0.text, start: $0.start, end: $0.end) }
    case .invention: (1...7).map { Word(text: "x\($0)", start: $0, end: $0) }
    case .none, .error: words
    }
  }
}

extension String {
  fileprivate var capitalizedStart: String { prefix(1).uppercased() + dropFirst() }
}
