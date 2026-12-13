/// Turns sound that is still growing into text.
///
/// The open window is read again and again for the preview. When it holds more than one read can take, it is
/// closed in a pause, read a last time, and its text stays.
public struct Transcript: Sendable {
  public struct Preview: Equatable, Sendable {
    public var settled = ""
    /// The last words. The next read may still change them.
    public var tentative = ""

    public init(settled: String = "", tentative: String = "") {
      self.settled = settled
      self.tentative = tentative
    }
    public var text: String { [settled, tentative].filter { !$0.isEmpty }.joined(separator: " ") }
  }

  private static let tentativeWords = 2

  private var closed: [Word] = []
  private var open: [Float] = []
  /// What the last read heard in the open window.
  private var heard: [Word] = []

  public init() {}

  public mutating func append(_ sound: [Float]) { open += sound }

  public mutating func preview(with reader: any SpeechReader) throws -> Preview {
    let words = try readAll(with: reader)
    return Preview(settled: text(words.dropLast(Self.tentativeWords)), tentative: text(words.suffix(Self.tentativeWords)))
  }

  public mutating func finish(with reader: any SpeechReader) throws -> String {
    text(try readAll(with: reader))
  }

  /// After a read that throws, all sound that has no words yet is still there, and the next call reads it.
  private mutating func readAll(with reader: any SpeechReader) throws -> [Word] {
    while let end = Window.end(in: open[...]) {
      closed += try read(open[..<end], expecting: heard.filter { $0.start < end }, with: reader)
      open.removeFirst(end)
      heard = heard.filter { $0.start >= end }.map { Word(text: $0.text, start: $0.start - end, end: $0.end - end) }
    }
    heard = try read(open[...], expecting: heard, with: reader)
    return closed + heard
  }

  /// Parakeet's usual failure is not an error but an empty or far too short text. The same sound with a little
  /// silence in front, or without its very end, is then mostly read well. Shown words are never lost to such a read.
  private func read(_ sound: ArraySlice<Float>, expecting earlier: [Word], with reader: any SpeechReader) throws -> [Word] {
    guard !Sound.isSilent(sound) else { return [] }
    func isTooShort(_ words: [Word]) -> Bool { words.isEmpty || words.count * 10 < earlier.count * 6 }

    let words = try reader.read(sound)
    guard isTooShort(words) else { return words }
    let silence = [Float](repeating: 0, count: Sound.samples(0.5))
    if silence.count + sound.count <= Parakeet.maxSamples {
      let again = try reader.read((silence + sound)[...])
      if !isTooShort(again) {
        return again.map { Word(text: $0.text, start: max(0, $0.start - silence.count), end: max(0, $0.end - silence.count)) }
      }
    }
    let again = try reader.read(sound.dropLast(Sound.samples(0.2)))
    return isTooShort(again) ? [words, again, earlier].max { $0.count < $1.count }! : again
  }

  private func text(_ words: some Sequence<Word>) -> String { words.map(\.text).joined(separator: " ") }
}
