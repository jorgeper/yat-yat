/// Turns sound that is still growing into text.
///
/// The open window is read again and again while the operator speaks. When it holds more than one read can take, it is
/// closed in a pause, read a last time, and its text stays.
public struct Transcript: Sendable {
  private var closed: [Word] = []
  /// The last closed word, written as in a read that has also heard what is behind it.
  private var last: Word?
  private var open: [Float] = []
  /// What the last guess heard in the open window.
  private var heard: [Word] = []
  /// The first word of the open window, written as in a read that has also heard what is before it.
  private var first: Word?
  /// Whether the read that goes on behind the last cut has heard a word there.
  private var goesOn = false
  /// Sound that is softer than this is the room and not the voice.
  private var room: Float = 0

  public init() {}

  public mutating func append(_ sound: [Float]) { open += sound }

  /// What the sound says so far. One bad guess does no harm, because only words that two guesses agree on are typed.
  public mutating func guess(with reader: any SpeechReader) throws -> String {
    try closeFullWindows(with: reader)
    let words = try read(open[...], with: reader)
    // An empty read takes away no words that were surely said. But a silent window adds none to the whole text, either.
    if !words.isEmpty || !hasVoice || isSilent(open[...]) { heard = words }
    return Self.text(joined(with: heard))
  }

  /// The whole text, when no more sound comes.
  public mutating func finish(with reader: any SpeechReader) throws -> String {
    try closeFullWindows(with: reader)
    return Self.text(joined(with: try readForGood(open[...], with: reader)))
  }

  /// After a read that throws, all sound that has no words yet is still there, and the next call reads it.
  private mutating func closeFullWindows(with reader: any SpeechReader) throws {
    while let cut = Window.cut(in: open[...]) {
      // For the model, every sound is a text of its own, with a capital letter at its start and a full stop at its end.
      // Only a read that goes on behind the cut knows how the two words there are written.
      let whole = try read(open.prefix(Parakeet.maxSamples), with: reader)
      var before = self  // so that a read that throws changes nothing
      if !isTooShort(whole) { before.heard = whole }
      let behind = before.heard.drop { $0.start < cut.end }
      before.heard.removeLast(behind.count)
      let words = try before.readForGood(open[..<cut.end], with: reader)

      closed = joined(with: words)
      last = behind.isEmpty ? nil : before.heard.last
      // Whoever was heard behind the cut may go on more softly than the room was before it.
      if !behind.isEmpty { room = 0 } else if !words.isEmpty { room = cut.room }
      heard = behind.map { Word(text: $0.text, start: $0.start - cut.end, end: $0.end - cut.end) }
      first = heard.count > 1 ? heard[0] : nil  // a single word also has the full stop of that read
      goesOn = !heard.isEmpty
      open.removeFirst(cut.end)
    }
  }

  /// Parakeet's usual failure is not an error but an empty or far too short text. The same sound with a little
  /// silence in front, or without its very end, is then mostly read well.
  private func readForGood(_ sound: ArraySlice<Float>, with reader: any SpeechReader) throws -> [Word] {
    guard !isSilent(sound) else { return [] }
    var reads = [try read(sound, with: reader)]
    let silence = [Float](repeating: 0, count: Sound.samples(0.5))
    if isTooShort(reads[0]), silence.count + sound.count <= Parakeet.maxSamples {
      reads += [
        try read((silence + sound)[...], with: reader).map {
          Word(text: $0.text, start: max(0, $0.start - silence.count), end: max(0, $0.end - silence.count))
        }
      ]
    }
    if reads.allSatisfy(isTooShort) { reads += [try read(sound.dropLast(Sound.samples(0.2)), with: reader)] }
    // Not the guess, although it has more words: in 16,924 reads of Ultra, such a guess was never right.
    let words = reads.first { !isTooShort($0) } ?? reads.max { $0.count < $1.count }!
    // But if no read hears anything, the words would be lost.
    return words.isEmpty && hasVoice ? heard : words
  }

  /// Somebody has surely spoken in the open window, so a read that hears nothing there is wrong. Made-up words were never
  /// more than three, and a read that goes on behind a cut has made up none in 377 pauses.
  private var hasVoice: Bool { heard.count > 3 || goesOn }

  private func isTooShort(_ words: [Word]) -> Bool { words.isEmpty || words.count * 10 < heard.count * 6 }

  private func isSilent(_ sound: ArraySlice<Float>) -> Bool { Sound.isSilent(sound, room: room) }

  private func read(_ sound: ArraySlice<Float>, with reader: any SpeechReader) throws -> [Word] {
    guard !isSilent(sound) else { return [] }
    var words = try reader.read(sound)
    if let first, words.first?.plain == first.plain { words[0].text = first.text }
    return words
  }

  /// Nobody may have heard what is behind a cut. A small letter there still shows that the sentence goes on.
  private func joined(with next: [Word]) -> [Word] {
    var words = closed
    if let last, last.plain == words.last?.plain {
      words[words.count - 1].text = last.text
    } else if words.last?.text.last == ".", next.first?.text.first?.isLowercase == true {
      words[words.count - 1].text.removeLast()
    }
    return words + next
  }

  private static func text(_ words: [Word]) -> String { words.map(\.text).joined(separator: " ") }
}
