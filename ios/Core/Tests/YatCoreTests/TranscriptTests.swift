import Foundation
import Testing

@testable import YatCore

/// Uses a reader that needs no model: it finds made-up words in made-up sound, and fails when a test wants it to.
struct TranscriptTests {
  private let reader = FakeReader()

  @Test func writesEveryWordOnce() throws {
    var transcript = Transcript()
    var shown = Transcript.Preview()
    let sound = FakeReader.sound(words: 100)
    for second in 0..<61 {
      transcript.append(Array(sound[(second * Sound.rate)..<((second + 1) * Sound.rate)]))
      let preview = try transcript.preview(with: reader)
      #expect(preview.text.hasPrefix(shown.settled), "a word that was settled has changed")
      #expect(preview.words.count >= shown.words.count, "a word that was shown is gone")
      shown = preview
    }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 100))
    #expect(reader.lengths.max()! <= Parakeet.maxSamples)
    #expect(reader.lengths.count < 75, "sound that was read for good is read again")
  }

  @Test func readsNoSoundTwice() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 100))
    _ = try transcript.finish(with: reader)
    #expect(reader.lengths.reduce(0, +) == FakeReader.sound(words: 100).count)
  }

  @Test func theLastTwoWordsCanStillChange() throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 5))
    let preview = try transcript.preview(with: reader)
    #expect(preview == Transcript.Preview(settled: "w1 w2 w3", tentative: "w4 w5"))
  }

  /// Parakeet's usual failure. Each time, another way to read the same sound helps.
  @Test(arguments: [[.nothing], [.nothing, .nothing], [.oneWord], [.oneWord, .nothing]] as [[FakeReader.Failure]])
  func repeatsAReadThatHearsTooLittle(failures: [FakeReader.Failure]) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 10))
    _ = try transcript.preview(with: reader)
    reader.failures = failures
    #expect(try transcript.preview(with: reader).text == FakeReader.text(words: 10))
  }

  /// The words that were shown end up in two windows: up to w18, and from w19. One window is never heard again, and
  /// nothing doubles or moves.
  @Test(arguments: [[], [.nothing]] as [[FakeReader.Failure]], 0..<2)
  func keepsShownWordsThatNoReadHears(inPreview: [FakeReader.Failure], goodWindows: Int) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 22))
    reader.failures = inPreview
    #expect(try transcript.preview(with: reader).text == FakeReader.text(words: 22))

    transcript.append(Array(FakeReader.sound(words: 60)[FakeReader.sound(words: 22).count...]))
    reader.failures = Array(repeating: .none, count: goodWindows) + [.nothing, .nothing, .nothing]
    let text = try transcript.finish(with: reader)
    #expect(text.hasPrefix(FakeReader.text(words: 22)))
    #expect(text.hasSuffix("w59 w60"))
    #expect(Set(text.split(separator: " ")).count == text.split(separator: " ").count, "a word is there twice")
  }

  @Test(arguments: 0..<4) func canBeReadAgainAfterAnError(good: Int) throws {
    var transcript = Transcript()
    transcript.append(FakeReader.sound(words: 70))
    reader.failures = Array(repeating: .none, count: good) + [.error]
    #expect(throws: FakeReader.Broken.self) { try transcript.finish(with: reader) }
    #expect(try transcript.finish(with: reader) == FakeReader.text(words: 70))
  }

  /// Parakeet writes "Okay." for silence.
  @Test func doesNotReadSilence() throws {
    var transcript = Transcript()
    transcript.append((0..<40 * Sound.rate).map { _ in Float.random(in: -0.0005...0.0005) })
    #expect(try transcript.finish(with: reader) == "")
    #expect(reader.lengths.isEmpty)
  }

  @Test func keepsTwoDictationsApart() async throws {
    let recognizer = Recognizer()
    await #expect(throws: RecognizerError.notLoaded) { try await recognizer.preview(UUID(), adding: []) }
    try await recognizer.load { FakeReader() }
    let first = UUID(), second = UUID()
    let sound = FakeReader.sound(words: 10)
    _ = try await recognizer.preview(first, adding: Array(sound[..<(3 * Sound.rate)]))
    _ = try await recognizer.preview(second, adding: FakeReader.sound(words: 2))
    #expect(try await recognizer.finish(first, adding: Array(sound[(3 * Sound.rate)...])) == FakeReader.text(words: 10))
    #expect(try await recognizer.finish(second, adding: []) == "w1 w2")

    _ = try await recognizer.preview(second, adding: sound)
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

extension Transcript.Preview {
  fileprivate var words: [Substring] { text.split(separator: " ") }
}

/// A word is 0.2 s long and 0.4 s of near silence follow, or 0.5 s after the words 8, 18, 28 and so on. Windows end in
/// these longer pauses. The loudness of a word says which one it is.
final class FakeReader: SpeechReader {
  enum Failure { case none, nothing, oneWord, error }
  struct Broken: Error {}

  private static let word = Sound.samples(0.2), gap = Sound.samples(0.4), longGap = Sound.samples(0.5)

  /// What goes wrong in the next reads, one after the other.
  var failures: [Failure]
  private(set) var lengths: [Int] = []

  init(failures: [Failure] = []) { self.failures = failures }

  static func text(words: Int) -> String { (1...words).map { "w\($0)" }.joined(separator: " ") }

  static func sound(words: Int) -> [Float] {
    (1...words).flatMap {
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
      if sample > 0.05 {
        start = start ?? i
      } else if let begin = start {
        // Half a word is enough to hear it, as with a real model.
        if i - begin > Self.word / 2 {
          let number = Int(((sound[sound.startIndex + begin] - 0.1) * 1_000).rounded())
          words.append(Word(text: "w\(number)", start: begin, end: i))
        }
        start = nil
      }
    }
    return switch failure {
    case .nothing: []
    case .oneWord: Array(words.prefix(1))
    case .none, .error: words
    }
  }
}
