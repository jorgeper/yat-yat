import Foundation

/// Fits dictated text to the text around the cursor.
public enum Insertion {
  /// What iOS shows a keyboard of a text field.
  public struct Field: Equatable, Sendable {
    /// The text in front of the cursor. iOS can leave it out or cut it off.
    public var before: String?
    public var after: String?
    public var isOneLine: Bool
    /// False when the field has text and does not report it, or when some of it is selected and would be replaced.
    public var isReadable: Bool

    public init(before: String?, after: String?, isOneLine: Bool = false, isReadable: Bool = true) {
      self.before = before
      self.after = after
      self.isOneLine = isOneLine
      self.isReadable = isReadable
    }

    var isEmpty: Bool { isReadable && (before ?? "").isEmpty && (after ?? "").isEmpty }
  }

  /// The dictated text as it goes into the field.
  public static func text(_ dictated: String, into field: Field) -> String {
    // A line break needs no space and starts a new sentence, so only the line with the cursor matters.
    let before = plain(field.before).components(separatedBy: .newlines).last ?? ""
    let after = plain(field.after).components(separatedBy: .newlines).first ?? ""

    var text = dictated.split(whereSeparator: \.isWhitespace).joined(separator: " ")

    // "..." is no full stop, and "ca." or "p.m." keeps its own, unless the field has the same sign already.
    let isRepeated = [".", "?", "!"].contains { text.hasSuffix($0) && after.hasPrefix($0) }
    let endsInFullStop =
      text.hasSuffix(".") && !isInSentence(after: text) && !text.contains(/(\.|\.\s?\p{L}|etc|usw)\.$/)
    // "It" or "Der" starts a sentence, so what comes before it is whole. "Garten" does not say.
    let next = after.drop(while: \.isWhitespace)
    let isBeforeSentence = next.first?.isUppercase == true && smallWords.contains(firstWord(of: next))
    let goesOn = !next.isEmpty && !isBeforeSentence
    if isRepeated || endsInFullStop && (goesOn || field.isOneLine) { text.removeLast() }

    // Only the first letter gets small, because "IT" is not "it". "a" is not on the list, because it is an article only
    // before a space: "a dog", but "Option A."
    let word = firstWord(of: text)
    let small = text.prefix(1).lowercased() + text.dropFirst()
    if isInSentence(after: before), smallWords.contains(word) || small.hasPrefix("a ") { text = small }

    // "Hin- und Rückfahrt", but "E-Mail".
    let isHalfWord = before.hasSuffix("-") && ["und", "oder", "bis", "and", "or"].contains(word)
    if isHalfWord || needsSpace(between: before, and: text) { text = " " + text }
    if needsSpace(between: text, and: after) { text += " " }
    return text
  }

  /// Without the signs that web editors hide in empty places, such as U+200B, and with one kind of quote, because the
  /// same quote opens in one language and closes in another.
  private static func plain(_ text: String?) -> String {
    (text ?? "").replacing(/\p{Cf}/, with: "").replacing(/['“”‘’«»‹›]/, with: "\"")
  }

  /// With a small first letter. "To-do-Liste" counts as one word.
  private static func firstWord(of text: some StringProtocol) -> String {
    text.prefix(1).lowercased() + text.dropFirst().prefix { $0.isLetter || $0 == "-" }
  }

  private static func needsSpace(between left: String, and right: String) -> Bool {
    // A quote closes after a word and opens elsewhere. "#" does the same: "C#" and "#Urlaub". A dash has a space on
    // both sides or on none, but "-5" is a number.
    let opens = left.contains(/(^|[\s(\[{„‚\/@]|\S[-–—])["#]*$/)
    let closes = right.contains(/^"*($|[\s)\]}.,;:!?…\/]|[-–—]\p{L})/)
    return !opens && !closes
  }

  /// When in doubt it is not, and the next word stays as it was dictated.
  private static func isInSentence(after line: String) -> Bool {
    if line.contains(/^\s*\(?\w{1,2}\)\s*$/) { return false }  // a list: "1) " or "(a) "
    // Drop what closes the last word and what leads to the next one. An opening quote and ";)" do neither.
    let words = line.replacing(/[")\]}#]*;?[\s(\[{\/–—-]*$/, with: "")
    // After "etc." or "p.m." a sentence can be over, and after "San Diego, CA." too. After "ca." it goes on.
    return words.contains(/[\p{L}\p{N}%°€$£&,]$/)
      || words.contains(/\b([Cc]a|(?i)e\.\s?g|i\.\s?e|vs|z\.\s?B|d\.\s?h|u\.\s?a|bzw|evtl|ggf|inkl)\.$/)
  }

  /// Hardly ever a name or a German noun, as "these" would be ("die These"). "Sie" and "Ihr" are missing, because a
  /// capital letter makes them polite.
  private static let smallWords = Set(
    """
    an and are as at because before but by for from he her his how if in is it its my of on or our she so than that
    the their then there they this to until was we were what when where which while who with you your
    aber als also am an auch auf aus bei bis da damit dann das dass dem den denn der des die diese dieser dieses doch
    du durch ein eine einem einen einer er es für ich im in ist mit nach nicht noch nur ob oder ohne sind sondern über
    um und uns unter vom von vor was weil wenn wer wie wir wo zu zum zur
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
