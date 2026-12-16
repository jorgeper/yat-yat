import Foundation
import Testing

@testable import YatCore

struct DictionaryTests {
  /// Every entry is short and valid. Together they would double the word count at each step.
  @Test func runawayReplacementsLeaveTheDictatedWordsIntact() {
    let rules = (1...14).map { Cleanup.Entry(heard: "w\($0)", written: "w\($0 + 1) w\($0 + 1)") }
    let text = "Keep w1 and everything after it."
    let unchanged = Cleanup(dictionary: rules).clean(text) == text
    #expect(unchanged)
  }

  @Test func aLongDictationCanStillUseTheDictionary() {
    let cleanup = Cleanup(dictionary: [.init(heard: "yatyat", written: "Yat Yat")])
    let start = String(repeating: "A sentence. ", count: 2_000)
    #expect(cleanup.clean(start + "Try yatyat.") == start + "Try Yat Yat.")
  }

  /// The dictionary builds a pattern from what the operator types. Compare it with a plain search, letter by letter,
  /// for 4,000 entries that are full of signs.
  @Test func noSignHasASpecialMeaning() {
    var random = SystemRandomNumberGenerator()
    let signs = Array("ab ÄäßöÉé1.$\\()[]{}*+?^|-/_&'\"\\E\\Q\n#€").map(String.init)
    func text(_ most: Int) -> String { (0..<Int.random(in: 1...most, using: &random)).map { _ in signs.randomElement(using: &random)! }.joined() }
    var found = 0
    for _ in 0..<4_000 {
      // The text has no double spaces or line breaks, because the clean-up has joined its words.
      let heard = text(3), written = text(6)
      let words = (text(12) + heard + text(6)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
      let cleanup = Cleanup(fillers: [], stutters: [], dictionary: [Cleanup.Entry(heard: heard, written: written)])
      let before = Cleanup(fillers: [], stutters: []).clean(words)
      let expected = plain(before, heard.trimmingCharacters(in: .whitespaces), written)
      if expected != before { found += 1 }
      if cleanup.clean(words) != expected {
        Issue.record("\(heard.debugDescription) -> \(written.debugDescription) in \(words.debugDescription)")
      }
    }
    #expect(found > 700)
  }

  private func plain(_ text: String, _ heard: String, _ written: String) -> String {
    func isWord(_ sign: Unicode.Scalar?) -> Bool {
      guard let sign else { return false }
      return sign.properties.isAlphabetic || CharacterSet.decimalDigits.contains(sign) || sign == "_"
    }
    let all = Array(text.unicodeScalars), part = Array(heard.unicodeScalars)
    guard let first = part.first, let last = part.last else { return text }
    func small(_ sign: Unicode.Scalar) -> String { sign.properties.lowercaseMapping }
    func isLetterOrNumber(_ sign: Unicode.Scalar) -> Bool { isWord(sign) && sign != "_" }
    var result = String.UnicodeScalarView(), place = 0
    while place < all.count {
      let end = place + part.count
      let fits = end <= all.count && zip(all[place...], part).allSatisfy { small($0) == small($1) }
        && !(isLetterOrNumber(first) && isWord(place > 0 ? all[place - 1] : nil))
        && !(isLetterOrNumber(last) && isWord(end < all.count ? all[end] : nil))
      if fits { result += written.unicodeScalars; place = end } else { result.append(all[place]); place += 1 }
    }
    return String(result)
  }
}
