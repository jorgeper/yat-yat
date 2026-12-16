import Foundation

/// Types a dictation into a text field while the operator speaks, and corrects words that the recognizer understands
/// better later on.
///
/// A keyboard sees little of a text field, and the app or the operator can change it at any time. So this remembers what
/// it has typed, and corrects that only while the cursor is still right behind it. Otherwise what is there stays as it
/// is, and the next words go to the cursor. That way nothing is ever deleted that was not typed here, and no word
/// appears twice.
public struct Typing: Codable, Equatable, Sendable {
  /// What to do with the field: delete so many characters in front of the cursor, then insert.
  public struct Edit: Equatable, Sendable {
    public var deletions = 0
    public var insertion = ""
  }

  /// What was typed and can still be corrected.
  private(set) var text = ""
  /// Two documents can show the same words. Some apps supply no identifier.
  private var document: UUID?
  /// Its words with the signs that the recognizer sees behind them, and all words of its last guess.
  private var words: [String] = []
  private var guessed: [String] = []
  /// How often the last guess came again without any change.
  private var repeats = 0
  /// The end of what was in front of it.
  private var before = ""
  /// How many words came earlier and stay as they are, for example because the message is sent, and the last of them.
  private var settled = 0
  private var lastSettled = ""
  /// What the field has shown of `text`. iOS drops what is typed while it takes the keyboard away, without an error.
  private var seen = ""
  /// The end of what the field went on showing after something was typed. Some are slow to show that, and others never do.
  private var stale: String?

  /// So much of the field is enough to recognize a place. iOS reports long texts only in part.
  private static let enough = 40

  public init() {}

  /// Types the newest guess, as far as it can be trusted. Seen with Parakeet, with a guess every 0.3 s: if all of it went
  /// into the field, something there would change 60 times a minute. With the words that two guesses agree on, it is 8
  /// times, and the words come 0.4 s later.
  public mutating func guess(_ dictated: String, in field: Insertion.Field, document: UUID? = nil) -> Edit {
    look(at: field, changedDocument: self.document != document)
    self.document = document
    let guess = Self.words(rest(of: dictated))
    let trusted = guess.prefix(Self.same(guess, guessed))
    repeats = guess == guessed ? min(repeats + 1, 3) : 0
    guessed = guess
    let known = Self.same(trusted, words)
    // For the recognizer, every sentence ends where the sound ends. Only in a pause, the sign there can be right, and the
    // operator may send the words without waiting for the whole text.
    let isPause = repeats == 2 && known == words.count
    // When two guesses agree only on the beginning of a correction, all words behind it would be gone for a moment.
    let hasNews = known < trusted.count && trusted.count + 1 >= words.count
    guard field.isReadable, stale == nil, hasNews || isPause else { return Edit() }
    // New signs behind old words can wait for the whole text, except behind the last one, which had none yet.
    let stays = min(known, max(0, words.count - 1))
    words = Array(words.prefix(stays) + trusted.dropFirst(stays))
    var text = words.joined(separator: " ")
    let signs = CharacterSet.punctuationCharacters.subtracting(["%", ")", "\""])
    while !isPause, let last = text.unicodeScalars.last, signs.contains(last) { text.unicodeScalars.removeLast() }
    return edit(to: text, in: field)
  }

  /// Types the whole text when the dictation is over.
  public mutating func finish(_ dictated: String, in field: Insertion.Field) -> Edit {
    look(at: field)
    return edit(to: rest(of: dictated), in: field)
  }

  /// The operator does not want the text.
  public mutating func takeBack(from field: Insertion.Field) -> Edit {
    look(at: field)
    return edit(to: "", in: field)
  }

  /// For `finish`, if the field still looks as it was left. The last words can be missing there, because iOS drops what is
  /// typed while it takes the keyboard away.
  public func reopened(in field: Insertion.Field, document: UUID? = nil) -> Typing? {
    guard self.document == document, let typed = [text, seen].first(where: { matches($0, in: field) }) else { return nil }
    var typing = self
    typing.text = typed
    return typing
  }

  /// True once, when the app has taken the typed words out of the field, as a messenger does when it sends them. Ask
  /// after every change, because a short message can be gone before the next guess.
  public mutating func wasSent(from field: Insertion.Field) -> Bool {
    if matches(text, in: field) { seen = text }
    guard !seen.isEmpty, field.isEmpty else { return false }
    look(at: field)  // from now on, only the words behind them can be missing
    return true
  }

  /// What has to be typed in another field, from the first word that could still be corrected. Nil when all words of the
  /// whole text stand in the field already.
  public func missing(of dictated: String, in field: Insertion.Field? = nil) -> String? {
    let rest = rest(of: dictated)
    var present = seen
    // Messages sometimes gives a draft a new document identifier after a trip to the Home Screen.
    // The words still at the cursor can shorten an offer, but never authorize an automatic edit.
    if let field, let typed = [text, seen].first(where: { matches($0, in: field) }) {
      present = typed
      let place = Insertion.Field(before: before, after: field.after, isOneLine: field.isOneLine)
      let formatted = Self.words(Self.straight(Insertion.text(rest, into: place)))
      let prefix = Self.words(Self.straight(typed))
      if formatted.starts(with: prefix) {
        return formatted.count == prefix.count ? nil : Self.words(rest).dropFirst(prefix.count).joined(separator: " ")
      }
    }
    // Only a change of sentence ending or capitalization can be ignored. Keep decimals and prices.
    func spoken(_ text: String) -> String {
      Self.straight(text).trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacing(/[.,?!…]+$/, with: "")
    }
    return spoken(rest) == spoken(present) ? nil : rest
  }

  // MARK: What has been typed

  /// Follows what the app or the operator did to the field since the last edit.
  private mutating func look(at field: Insertion.Field, changedDocument: Bool = false) {
    if !changedDocument, matches(text, in: field) {
      seen = text
      return
    }
    // This goes into the journal, so it holds no more of what else is written there than it needs.
    let shown = String((field.before ?? "").suffix(Self.enough))
    if !text.isEmpty {
      if !changedDocument, seen.isEmpty, shown == before { stale = shown }  // as if nothing had been typed
      seen = ""
      settled += Self.words(text).count
      lastSettled = Self.words(text).last ?? ""
      before = String((before + text).suffix(Self.enough))
      text = ""
      words = []
      guessed = []
    }
    guard changedDocument || shown != stale else { return }
    stale = nil
    before = shown
  }

  private mutating func edit(to words: String, in field: Insertion.Field) -> Edit {
    let place = Insertion.Field(before: before, after: field.after, isOneLine: field.isOneLine)
    let new = words.isEmpty ? "" : Insertion.text(words, into: place)
    let same = zip(text, new).prefix { $0 == $1 }.count
    defer { text = new }
    return Edit(deletions: text.count - same, insertion: String(new.dropFirst(same)))
  }

  /// What comes after the settled words. The recognizer may count those differently by now ("to day", "today"), so the
  /// last of them shows where they end.
  private func rest(of dictated: String) -> String {
    let words = Self.words(dictated)
    let ends = (settled - 2...settled + 2).filter {
      words.indices.contains($0 - 1) && Self.plain(words[$0 - 1]) == Self.plain(lastSettled)
    }
    let end = ends.min { abs($0 - settled) < abs($1 - settled) } ?? settled
    return words.dropFirst(end).joined(separator: " ")
  }

  /// Never replace a selection on recovery, or delete a matching word in a different context.
  private func matches(_ typed: String, in field: Insertion.Field) -> Bool {
    guard field.isReadable, !typed.isEmpty else { return false }
    let shown = Self.straight(field.before ?? ""), expected = Self.straight(before + typed)
    if shown.count >= Self.enough, expected.hasSuffix(shown) { return true }
    // When little was there before, it was all.
    return before.count >= Self.enough ? shown.hasSuffix(expected) : shown == expected
  }

  /// Many apps bend the quotes that a keyboard types.
  private static func straight(_ text: String) -> String {
    text.replacing(/[‘’‚]/, with: "'").replacing(/[“”„]/, with: "\"")
  }

  /// How many words both have in common at the start, whatever signs are around them.
  private static func same(_ some: some Sequence<String>, _ others: [String]) -> Int {
    zip(some, others).prefix { plain($0) == plain($1) }.count
  }
  private static func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
  static func plain(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
}
