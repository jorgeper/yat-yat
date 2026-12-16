/// The words that the keyboard shows while somebody speaks.
///
/// A guess ends wherever the speaker happens to be, and the model makes up an end for the sentence that the next guess
/// takes back. So a guess is shown only up to the last word that the guess before it also had. Words that two of these
/// agree on are settled and never change again.
///
/// Ported from `chunking.rs` and `liveText.ts` of Yat Yat (MIT License, Copyright (c) 2026 Jorge Pereira). There, words
/// settle only as long as a guess repeats all of the settled ones. Once it reads one of them differently, the rest of the
/// dictation stays pale. Here, only the words after the settled ones count.
public struct LiveWords: Equatable, Sendable {
  private var settledWords: [String] = []
  private var openWords: [String] = []
  /// The last guess, as `name` writes its words.
  private var last: [String] = []

  public init() {}

  public var isEmpty: Bool { settledWords.isEmpty && openWords.isEmpty }
  public var settled: String { settledWords.joined(separator: " ") }
  /// What may still change.
  public var open: String { openWords.joined(separator: " ") }

  /// The newest guess, from the first word on.
  public mutating func guess(_ text: String) {
    let words = text.split(whereSeparator: \.isWhitespace).map(String.init), names = words.map(Self.name)
    let count = Self.confirmed(names, by: last)
    last = names
    var shown = Array(words.prefix(count))
    // The sign at the very end belongs to what was made up. Signs before it were written in context.
    if count == words.count, let end = shown.popLast() {
      shown.append(String(end.reversed().drop { ".?!,".contains($0) }.reversed()))
    }
    show(shown)
  }

  /// What makes two words the same: neither capital letters nor signs count, except for an apostrophe.
  private static func name(_ word: String) -> String {
    word.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }
  }

  /// How many words of `new` can be trusted: all up to the last one that `old` has in the same order.
  private static func confirmed(_ new: [String], by old: [String]) -> Int {
    let same = zip(old, new).prefix { $0 == $1 }.count
    let old = Array(old.dropFirst(same)), new = Array(new.dropFirst(same))
    guard !old.isEmpty, !new.isEmpty, old.count * new.count <= 250_000 else { return same }
    // How many words in the same order `old` from here on and `new` from there on have in common.
    var common = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
    for here in old.indices.reversed() {
      for there in new.indices.reversed() {
        common[here][there] = isSame(old[here], new[there])
          ? common[here + 1][there + 1] + 1 : max(common[here + 1][there], common[here][there + 1])
      }
    }
    var here = 0, there = 0, end = 0
    while here < old.count, there < new.count {
      if isSame(old[here], new[there]) {
        (here, there) = (here + 1, there + 1)
        end = there
      } else if common[here + 1][there] >= common[here][there + 1] {
        here += 1
      } else {
        there += 1
      }
    }
    return same + end
  }

  private static func isSame(_ one: String, _ other: String) -> Bool { !one.isEmpty && one == other }

  mutating func show(_ words: [String]) {
    let names = words.map(Self.name)
    guard names.contains(where: { !$0.isEmpty }) else { return }  // nothing was understood, so nothing changes
    let start = settledWords.count + shift(names)
    let agreed = zip(openWords.map(Self.name), names.dropFirst(start)).prefix { Self.isSame($0, $1) }.count
    settledWords += openWords.prefix(agreed)
    openWords = Array(words.dropFirst(start + agreed))
  }

  /// A guess that writes settled words anew, "third-party" instead of "third party", has all later words in other
  /// places. This tells by how many, so that no word is repeated or left out. 0 when nothing fits.
  private func shift(_ names: [String]) -> Int {
    for length in [3, 2, 1] {  // the more words fit, the more certain is the place
      let end = settledWords.suffix(length).map(Self.name), start = settledWords.count - length
      guard end.count == length, !end.contains("") else { continue }
      let found = [0, -1, 1, -2, 2, -3, 3].first { shift in
        let from = start + shift
        return from >= 0 && from + length <= names.count && Array(names[from..<from + length]) == end
      }
      if let found { return found }
    }
    return 0
  }
}
