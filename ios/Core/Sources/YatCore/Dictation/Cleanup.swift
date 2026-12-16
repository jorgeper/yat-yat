import Foundation
import NaturalLanguage

/// Takes out of a dictation what nobody wants to read, and writes the operator's own words as they want them.
///
/// Ported from `cleanup.rs` of Yat Yat (MIT License, Copyright (c) 2026 Jorge Pereira), which is made for English, and
/// would take "um" out of every German text. This one takes no word out of either language. Its rule for noises like
/// "[music]" is missing, because Parakeet has no brackets in its vocabulary.
public struct Cleanup: Equatable, Sendable {
  /// What to write for a word or a phrase that the recognizer gets wrong, such as a name.
  public struct Entry: Codable, Equatable, Sendable {
    public var heard: String
    public var written: String

    public init(heard: String, written: String) {
      self.heard = heard
      self.written = written
    }

    private enum CodingKeys: String, CodingKey { case heard = "from", written = "to" }
  }

  /// Sounds of somebody who thinks, in English and in German.
  public static let fillers = [
    "uh", "um", "uhm", "umm", "uhh", "uhhh", "hmm", "hm", "mmm", "mm", "mh", "ehh", "erm", "äh", "ähh", "ähm", "öh", "öhm", "ehm",
  ]
  /// Fillers in English, words in German: "um zehn", "er kommt". They stay where the text is German.
  private static let germanWords: Set = ["um", "er", "ah", "eh"]
  /// Never right twice in a row. Most words can be: "die, die die Tür öffnen", "wenn ich ich selbst bin", "und und und",
  /// "ruf mich an an Weihnachten", "that that", "very very", "Baden Baden", and every digit and letter.
  public static let stutters: Set = [
    "the", "these", "and", "or", "but", "if", "then", "let's", "we", "your", "our", "their", "dass", "weil", "wenn",
  ]
  public static let mostEntries = 200
  public static let mostCharacters = 100

  /// In small letters.
  private let fillers: Set<String>
  /// Written once when they come twice in a row. Nil stands for every word, as in Yat Yat.
  public var stutters: Set<String>?
  /// Each entry goes over the whole text, in this order.
  public var dictionary: [Entry]

  public init(fillers: [String] = Self.fillers, stutters: Set<String>? = Self.stutters, dictionary: [Entry] = []) {
    self.fillers = Set(fillers.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
    self.stutters = stutters
    self.dictionary = dictionary
  }

  public func clean(_ text: String) -> String {
    var words: [Word] = []
    var isStart = true  // of a sentence
    var needsCapital = false
    let parts = text.split(whereSeparator: \.isWhitespace)
    for (place, part) in parts.enumerated() {
      var word = Word(part)
      let last = words.indices.last
      let small = word.core.lowercased()
      if small.isEmpty, part.allSatisfy(".,;:!?…".contains) {
        // "fine ..." belongs together, but "30 %" and "Berlin - Hamburg" have their spaces.
        if let last { words[last].end += part }
      } else if isFiller(word.core, at: place, in: parts) {
        // Its sign stays, and the next word begins the sentence in its place.
        needsCapital = needsCapital || isStart
        guard let last, let sign = word.end.first(where: ".!?".contains) else { continue }
        isStart = true
        let end = words[last].end
        if !words[last].endsSentence { words[last].end = end.hasPrefix(",") ? "\(sign)\(end.dropFirst())" : "\(end)\(sign)" }
      } else if let last, words[last].end.isEmpty, word.start.isEmpty, words[last].core.lowercased() == small,
        stutters?.contains(small) != false
      {
        words[last].end = word.end
        isStart = word.endsSentence
      } else {
        if needsCapital, word.core == small { word.core = small.prefix(1).uppercased() + small.dropFirst() }  // not "iPhone"
        needsCapital = false
        isStart = word.endsSentence && !word.core.contains(".")  // "z.B." does not end one
        words.append(word)
      }
    }
    return spelled(words.map { $0.start + $0.core + $0.end }.joined(separator: " "))
  }

  private func isFiller(_ word: String, at place: Int, in parts: [Substring]) -> Bool {
    let small = word.lowercased()
    guard fillers.contains(small), word != word.uppercased() else { return false }  // "the ER" and "UHH" are names
    if small == "mm", place > 0, parts[place - 1].last?.isNumber == true { return false }  // "35 mm"
    return !Self.germanWords.contains(small) || !isGerman(around: place, in: parts)
  }

  /// Four words on each side are enough: in FLEURS, they were right at all 79 places with "um" in German, and at 3,130
  /// places in English. Without any, as for a lonely "Um", the answer is no.
  private func isGerman(around place: Int, in parts: [Substring]) -> Bool {
    let near = parts[max(0, place - 4)..<place] + parts[(place + 1)..<min(parts.count, place + 5)]
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.english, .german]
    recognizer.processString(near.filter { !fillers.contains(Word($0).core.lowercased()) }.joined(separator: " "))
    return recognizer.dominantLanguage == .german
  }

  /// A word and the signs around it.
  private struct Word {
    var start = "", core = "", end = ""

    init(_ part: Substring) {
      let isPart: (Character) -> Bool = { $0.isLetter || $0.isNumber }
      guard let first = part.firstIndex(where: isPart), let last = part.lastIndex(where: isPart) else {
        start = String(part)
        return
      }
      (start, core, end) = (String(part[..<first]), String(part[first...last]), String(part[last...].dropFirst()))
    }

    var endsSentence: Bool { end.contains(where: ".!?".contains) }
  }

  /// Whole words only, in any capital letters. Both texts are escaped, so no sign in them has a special meaning.
  private func spelled(_ original: String) -> String {
    guard !dictionary.isEmpty else { return original }
    // Later entries can multiply every word an earlier one wrote. Allow 16K extra UTF-16 units for
    // the whole dictionary. Check before allocating each result, and keep the original on overflow.
    let limit = original.utf16.count + 16_384
    var text = original
    for entry in dictionary.prefix(Self.mostEntries) {
      let heard = entry.heard.trimmingCharacters(in: .whitespaces)
      guard let first = heard.first, let last = heard.last, max(heard.count, entry.written.count) <= Self.mostCharacters
      else { continue }
      // At a sign there is no border of a word: "c++" is also found in front of a space.
      let border: (Character) -> String = { $0.isLetter || $0.isNumber ? "\\b" : "" }
      let pattern = border(first) + NSRegularExpression.escapedPattern(for: heard) + border(last)
      guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
      let range = NSRange(location: 0, length: text.utf16.count)
      let written = entry.written.utf16.count
      var length = range.length, found = false
      regex.enumerateMatches(in: text, range: range) { match, _, stop in
        guard let match else { return }
        found = true
        length += written - match.range.length
        if length > limit { stop.pointee = true }
      }
      guard length <= limit else { return original }
      if found {
        text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: NSRegularExpression.escapedTemplate(for: entry.written))
      }
    }
    return text
  }
}

// MARK: Changing the lists in the app

extension [String] {
  /// For the fillers: one word, in small letters, and only once.
  public mutating func add(filler: String) {
    let word = filler.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if !word.isEmpty, !word.contains(where: \.isWhitespace), !contains(word) { append(word) }
  }
}

extension [Cleanup.Entry] {
  /// Changes the entry at `place`, or adds one. Without a word that was heard, nothing happens.
  public mutating func set(_ entry: Cleanup.Entry, at place: Int? = nil) {
    func short(_ text: String) -> String {
      String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Cleanup.mostCharacters))
    }
    let entry = Cleanup.Entry(heard: short(entry.heard), written: short(entry.written))
    guard !entry.heard.isEmpty else { return }
    if let place {
      if indices.contains(place) { self[place] = entry }
    } else if count < Cleanup.mostEntries {
      append(entry)
    }
  }
}
