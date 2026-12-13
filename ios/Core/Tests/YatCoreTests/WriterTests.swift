import Foundation
import Testing

@testable import YatCore

@MainActor
final class WriterTests {
  private let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))
  private let writer: Writer
  private var texts: [Int: String] = [:]
  private var order: [Int] = []

  init() {
    writer = Writer(events: Events(process: "test", in: folder))
    writer.onText = { [unowned self] number, text in
      order.append(number)
      texts[number] = (try? text.get()) ?? "error"
    }
  }

  @Test func showsWordsWhileTheySpeakAndThenTheWholeText() async throws {
    writer.load { FakeReader() }
    let sound = FakeReader.sound(words: 20)
    var shown = [""]
    for second in 0..<sound.count / 16_000 {
      for tenth in 0..<10 {
        writer.add(Array(sound[(second * 16_000 + tenth * 1_600)...].prefix(1_600)), rate: 16_000, to: 1)
      }
      try await until { writer.preview.text != shown.last }
      shown.append(writer.preview.text)
    }
    #expect(zip(shown, shown.dropFirst()).allSatisfy { $1.hasPrefix($0) })
    #expect(texts.isEmpty)

    writer.end(1)
    #expect(writer.isFinishing)
    try await until { !texts.isEmpty }
    #expect(texts == [1: FakeReader.text(words: 20)])
    #expect(!writer.isFinishing)
  }

  @Test func losesNothingWhileThereIsNoModel() async throws {
    say(words: 3, as: 1)
    writer.load { throw ParakeetError.missingOutput("encoder") }
    try await until { writer.model == .failed("missingOutput(\"encoder\")") }
    say(words: 5, as: 2)
    writer.load {
      Thread.sleep(forTimeInterval: 0.2)
      return FakeReader()
    }
    say(words: 30, as: 3)
    #expect(writer.isFinishing)
    try await until { texts.count == 3 }
    #expect(order == [1, 2, 3])
    #expect(texts == [1: FakeReader.text(words: 3), 2: FakeReader.text(words: 5), 3: FakeReader.text(words: 30)])
  }

  @Test func aNewDictationCanBeginBeforeTheLastTextIsThere() async throws {
    writer.load { SlowReader() }
    let sound = FakeReader.sound(words: 20)
    writer.add(Array(sound[..<(sound.count / 2)]), rate: 16_000, to: 1)
    try await until { writer.preview.text != "" }
    writer.add(Array(sound[(sound.count / 2)...]), rate: 16_000, to: 1)  // still being read when the next one begins
    writer.end(1)
    writer.add(FakeReader.sound(words: 4), rate: 16_000, to: 2)
    #expect(writer.preview.text == "", "words of the last dictation are still there")
    try await until { writer.preview.text != "" }
    #expect(writer.preview.text == FakeReader.text(words: 4))
    #expect(texts == [1: FakeReader.text(words: 20)])
    writer.end(2)
    try await until { texts.count == 2 }
    #expect(texts[2] == FakeReader.text(words: 4))
  }

  @Test(arguments: [(1, "w1 w2 w3"), (2, "error")])
  func readsAgainAfterAnError(errors: Int, expected: String) async throws {
    writer.load {
      let reader = FakeReader()
      reader.failures = Array(repeating: .error, count: errors)
      return reader
    }
    say(words: 3, as: 1)
    say(words: 2, as: 2)
    try await until { texts.count == 2 }
    #expect(texts == [1: expected, 2: "w1 w2"])
  }

  @Test func aDictationWithoutSoundHasAnEmptyText() async throws {
    writer.end(1)
    #expect(texts == [1: ""])
    #expect(!writer.isFinishing)
    writer.load { FakeReader() }
    say(words: 1, as: 2)
    writer.end(3)
    #expect(writer.isFinishing)
    try await until { texts == [1: "", 2: "w1", 3: ""] }
  }

  @Test func eventsHoldNumbersAndNoWords() async throws {
    writer.load { FakeReader() }
    say(words: 8, as: 1)
    try await until { texts.count == 1 }
    let events = try String(contentsOf: folder.folder("events").appending(path: "test.jsonl"), encoding: .utf8)
    #expect(events.contains(#""event":"text.ready""#))
    #expect(events.contains(#""words":8"#))
    #expect(events.contains(#""loudest_level":0.10"#), "the silence level can not be checked, see Q9 in the design")
    #expect(!events.contains("w1"))
  }

  private func say(words: Int, as number: Int) {
    writer.add(FakeReader.sound(words: words), rate: 16_000, to: number)
    writer.end(number)
  }

  private func until(_ condition: () -> Bool, _ location: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "does not happen", sourceLocation: location)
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
  @Test(arguments: [48_000.0, 44_100, 24_000, 16_000, 8_000])
  func keepsTheSound(rate: Double) {
    func tone(_ rate: Double) -> [Float] { (0..<Int(rate)).map { sin(2 * .pi * 440 * Float($0) / Float(rate)) / 2 } }
    let recorded = tone(rate), expected = tone(16_000)
    let resampler = Resampler(from: rate)
    var converted: [Float] = []
    for start in stride(from: 0, to: recorded.count, by: 2_048) {
      converted += resampler.convert(Array(recorded[start..<min(start + 2_048, recorded.count)]))
    }
    #expect((0...32).contains(expected.count - converted.count))
    let differences = zip(converted, expected).dropFirst(200).dropLast(200).map { abs($0 - $1) }
    #expect(differences.max()! < 0.01, "pieces do not fit together")
  }
}
