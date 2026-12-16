import Foundation
import Testing

@testable import YatCore

/// Words that were typed while the operator speaks, in a text field that others change, too.
struct TypingTests {
  private var field = Field()
  private var typing = Typing()

  @Test mutating func anOfferDropsOnlyAnExactPrefixAtTheCursor() {
    _ = guess("Pay $120")
    #expect(typing.missing(of: "Pay $120 today.", in: field.shown) == "today.")
    #expect(typing.missing(of: "Pay $120", in: field.shown) == nil)
    #expect(typing.missing(of: "Pay $1.20 today.", in: field.shown) == "Pay $1.20 today.")
    _ = typing.wasSent(from: field.shown)  // the host has acknowledged the live words
    #expect(typing.missing(of: "Pay $1.20.", in: field.shown) == "Pay $1.20.")
    #expect(typing.missing(of: "Pay $120.", in: field.shown) == nil)
  }

  @Test mutating func anOfferAccountsForCapitalizationInTheOriginalField() {
    field.before = "Hello"
    _ = guess("And good")
    #expect(field.before == "Hello and good")
    let ending = typing.missing(of: "And good morning.", in: field.shown)
    #expect(ending == "morning.")
    #expect(field.before + Insertion.text(ending ?? "", into: field.shown) == "Hello and good morning.")
  }

  @Test mutating func correctsOnlyWhatHasChanged() {
    field.before = "Dear Ann. "
    #expect(guess("I'm") == Typing.Edit(insertion: "I'm"))
    #expect(guess("I'm on the.") == Typing.Edit(insertion: " on the"))
    #expect(guess("I'm on their way") == Typing.Edit(insertion: "ir way"))
    #expect(guess("I'm on my way to") == Typing.Edit(deletions: 9, insertion: "my way to"))
    #expect(finish("I'm on my way, too.") == Typing.Edit(deletions: 3, insertion: ", too."))
    #expect(field.before == "Dear Ann. I'm on my way, too.")
  }

  /// Most wrong guesses are gone at the next one.
  @Test mutating func typesOnlyWhatTwoGuessesAgreeOn() {
    for (heard, shown) in [
      ("I", ""), ("I scream", "I"), ("Ice cream is", "I"), ("Ice cream is the", "Ice cream is"), ("Ice cream", "Ice cream is"),
      ("Ice cream is the best.", "Ice cream is"), ("Ice cream is the best thing", "Ice cream is the best"),
    ] {
      apply(typing.guess(heard, in: field.shown))
      #expect(field.before == shown)
    }
  }

  /// Two guesses that agree only on the first new word would take all words behind it away for a moment.
  @Test mutating func halfACorrectionWaits() {
    _ = guess("Daniel Lanta is an expert for it")
    for (heard, shown) in [
      ("Danielle Lanton is an expert for it", "Daniel Lanta is an expert for it"),
      ("Danielle Lantagne is an expert for it and", "Daniel Lanta is an expert for it"),
      ("Danielle Lantagne is an expert for it and", "Danielle Lantagne is an expert for it and"),
    ] {
      apply(typing.guess(heard, in: field.shown))
      #expect(field.before == shown)
    }
  }

  /// For the recognizer, a sentence ends wherever the sound ends.
  @Test mutating func aGuessHasNoSignAtItsEnd() {
    for (guessed, typed) in [("Is it?", "Is it"), ("Is it…", "Is it"), ("At 5 p.m.", "At 5 p.m"), ("About 5%", "About 5%")] {
      _ = guess(guessed)
      #expect(field.before == typed)
    }
  }

  /// Without the first sign, all of the text would vanish and come back in every pause.
  @Test(arguments: ["„Ja“, sagt sie", "¿Qué tal", "(Not yet) there"])
  mutating func theSignAtTheStartComesAtOnce(text: String) {
    _ = guess(text)
    #expect(field.before == text)
    for _ in 0..<4 {
      let edit = typing.guess(text + "!", in: field.shown)
      #expect(edit.deletions == 0)
      apply(edit)
    }
    #expect(field.before == text + "!")
  }

  /// Who pauses may send the words now, and nobody can add the question mark after that.
  @Test mutating func aPauseBringsTheSignAtTheEnd() {
    for shown in ["", "Are you there", "Are you there?", "Are you there?"] {
      apply(typing.guess("Are you there?", in: field.shown))
      #expect(field.before == shown)
    }
    _ = guess("Are you there, Ann")
    #expect(field.before == "Are you there, Ann")
  }

  /// Parakeet often hears nothing for a moment, and then it can do so again and again.
  @Test mutating func aPauseTakesNoWordAway() {
    _ = guess("Are you there, Ann")
    for _ in 0..<5 { _ = guess("Are you.") }
    #expect(field.before == "Are you there, Ann")
  }

  /// A comma far back would not be worth it to type everything behind it again. The whole text brings it.
  @Test mutating func signsBehindOldWordsWait() {
    _ = guess("Well.")
    _ = guess("Well, I think")
    #expect(field.before == "Well, I think")
    _ = guess("Well I think. So")
    #expect(field.before == "Well, I think. So")
    _ = guess("Well I think so too")
    #expect(field.before == "Well, I think. so too")
    _ = finish("Well, I think so, too.")
    #expect(field.before == "Well, I think so, too.")
  }

  @Test mutating func fitsBetweenOtherWords() {
    (field.before, field.after) = ("We meet", "in Berlin.")
    _ = guess("The day after")
    #expect(field.text == "We meet the day after in Berlin.")
    _ = finish("The day after tomorrow.")
    #expect(field.text == "We meet the day after tomorrow in Berlin.")
  }

  enum Change: CaseIterable { case sent, newLine, cursorElsewhere, wordsChanged }

  /// Apple's dictation goes on at the cursor, too.
  @Test(arguments: Change.allCases)
  mutating func goesOnAtTheCursorAfterAChange(_ change: Change) {
    field.before = "Hi"
    _ = guess("we are")
    _ = guess("we are late,")
    var expected = "Hi we are late"
    switch change {
    case .sent: (field.before, expected) = ("", "")
    case .newLine: field.before += "\n"; expected += "\n"
    case .cursorElsewhere: (field.before, field.after, expected) = ("Hi ", "we are late", "Hi ")
    case .wordsChanged: field.before = "Hi, we are on time"; expected = "Hi, we are on time"
    }
    _ = guess("We are late, because")
    _ = guess("We are late, because of the")
    _ = finish("We are late, because of the train.")
    let space = change == .wordsChanged ? " " : "", next = change == .cursorElsewhere ? " " : ""
    #expect(field.before == expected + space + "because of the train" + (change == .cursorElsewhere ? "" : ".") + next)
  }

  /// Nobody waits for the next guess. This field is not blind, and the next words come while the operator speaks.
  @Test mutating func goesOnAfterAQuickLineBreak() {
    _ = guess("Milk")
    field.before += "\n"
    _ = guess("Milk, bread")
    #expect(field.before == "Milk\nbread")
    _ = finish("Milk, bread.")
    #expect(field.before == "Milk\nbread.")
  }

  /// "to day" is "today" by now, and the words that are gone must not take others with them.
  @Test(arguments: ["Today is a good day to walk.", "To day is a good day to walk."])
  mutating func findsTheEndOfTheSentWordsAgain(text: String) {
    _ = guess("To day is")
    _ = guess("To day is a good")
    field.before = ""
    _ = finish(text)
    #expect(field.before == "day to walk.")
  }

  /// The second message is gone before the next guess.
  @Test(arguments: [["On my", "On my way"], ["Yes"]])
  mutating func nothingIsLeftWhenAllWordsWereSent(guesses: [String]) {
    for words in guesses {
      _ = guess(words)
      let wasSent = typing.wasSent(from: field.shown)
      #expect(!wasSent)
    }
    field.before = ""
    let wasSent = typing.wasSent(from: field.shown)
    #expect(wasSent)
    #expect(typing.missing(of: "\(guesses.last!)!") == nil)
    #expect(typing.missing(of: "\(guesses.last!), Ann.") == "Ann.")
    #expect(finish("\(guesses.last!)!") == Typing.Edit())
  }

  @Test(arguments: ["", "Hello"])
  mutating func takesItsWordsBack(before: String) {
    field.before = before
    _ = guess("no, wait")
    #expect(field.before != before)
    apply(typing.takeBack(from: field.shown))
    #expect(field.before == before)
  }

  @Test mutating func takesNothingBackThatSomebodyHasChanged() {
    _ = guess("no, wait")
    field.before = "no, wait for me"
    apply(typing.takeBack(from: field.shown))
    #expect(field.before == "no, wait for me")
  }

  /// The first deletion would take the selected words.
  @Test mutating func takesNothingBackWhileSomethingIsSelected() {
    _ = guess("no, wait")
    field.isReadable = false
    #expect(typing.takeBack(from: field.shown) == Typing.Edit())
  }

  /// "I'm" and quotes look different after the app has made them pretty.
  @Test mutating func knowsItsWordsWithBentQuotes() {
    field.bendsQuotes = true
    _ = guess("I'm here and it's")
    _ = guess("I'm here and it isn't")
    _ = finish("I'm here and it's \"fine\".")
    #expect(field.before == "I’m here and it’s ”fine”.")
  }

  /// Some apps show a keyboard only the end of a long text.
  @Test mutating func correctsALongTextThatTheAppShowsInPart() {
    field.window = 60
    let words = (1...80).map { "word\($0)" }
    for count in 1...80 { _ = guess(words.prefix(count - 1).joined(separator: " ") + " wrong") }
    _ = finish(words.joined(separator: " "))
    #expect(field.before == words.joined(separator: " "))
  }

  /// Terminals take what is typed, but never show it. Nothing could be corrected there.
  @Test(arguments: [nil, ""] as [String?])
  mutating func waitsForTheWholeTextWhereItSeesNothing(report: String?) {
    field.report = .some(report)
    _ = guess("ls minus")
    _ = guess("ls minus lost")
    _ = guess("ls minus last")
    #expect(field.before == "ls minus")
    _ = finish("ls minus last.")
    #expect(field.before == "ls minus last.")
  }

  /// A field in a web page can be slow to show them.
  @Test mutating func goesOnOnceTheFieldShowsTheWords() {
    (field.before, field.report) = ("Dear John, ", "Dear John, ")
    _ = guess("I am")
    _ = guess("I am on my")
    #expect(field.before == "Dear John, I am")
    field.report = nil
    _ = guess("I am on my way")
    #expect(field.before == "Dear John, I am on my way")
  }

  /// What somebody else wrote there goes into the journal with it, and only its end is needed.
  @Test mutating func remembersLittleOfAFieldThatIsSlow() throws {
    (field.before, field.report) = (String(repeating: "A private letter. ", count: 100), String(repeating: "A private letter. ", count: 100))
    _ = guess("I am")
    _ = guess("I am on my")
    _ = guess("I am on my way")
    #expect(try JSONEncoder().encode(typing).count < 500)
    field.report = nil
    _ = finish("I am on my way.")
    #expect(field.before.hasSuffix("letter. I am on my way."))
  }

  @Test mutating func joinsNoWordsWhereTheFieldNeverShowsThem() {
    (field.before, field.report) = ("Dear John, ", "Dear John, ")
    _ = guess("Hello")
    _ = guess("Hello world")
    _ = finish("Hello world and so on.")
    #expect(field.before == "Dear John, Hello world and so on.")
  }

  @Test mutating func doesNotReplaceASelectionByAGuess() {
    field.isReadable = false
    #expect(guess("one two") == Typing.Edit())
    #expect(finish("One two.") == Typing.Edit(insertion: "One two."))
  }

  // MARK: After the operator was somewhere else, or iOS has ended the keyboard

  @Test mutating func anotherProcessCompletesTheText() throws {
    field.before = "Hello"
    _ = guess("how are")
    typing = try JSONDecoder().decode(Typing.self, from: JSONEncoder().encode(typing))
    for other in ["", "how are", "Bye how are", "Hello how are you"] {
      #expect(typing.reopened(in: Insertion.Field(before: other, after: "")) == nil, "\(other) is another text")
    }
    typing = try #require(typing.reopened(in: field.shown))
    _ = finish("How are you?")
    #expect(field.before == "Hello how are you?")
  }

  /// This dictation began in an empty field.
  @Test mutating func aTextWithTheSameEndIsAnotherOne() {
    _ = guess("yes")
    #expect(typing.reopened(in: field.shown) == typing)
    #expect(typing.reopened(in: Insertion.Field(before: "Oh yes", after: "")) == nil)
  }

  @Test mutating func aSelectionPreventsAutomaticRecovery() {
    _ = guess("yes")
    field.isReadable = false
    #expect(typing.reopened(in: field.shown) == nil)
    field.isReadable = true
    #expect(typing.reopened(in: field.shown) == typing)
  }

  @Test mutating func cancelLeavesTheSameWordInDifferentContextAlone() {
    _ = guess("yes")
    field.before = "Oh yes"
    #expect(typing.takeBack(from: field.shown) == Typing.Edit())
  }

  /// iOS has dropped them while it took the keyboard away.
  @Test mutating func completesATextWhoseLastWordsNeverArrived() throws {
    _ = guess("How are")
    let arrived = field.before
    _ = guess("How are you all")
    field.before = arrived
    typing = try #require(typing.reopened(in: field.shown))
    _ = finish("How are you all?")
    #expect(field.before == "How are you all?")
  }

  @Test mutating func knowsWhichWordsAreMissing() {
    #expect(typing.missing(of: "How are you?") == "How are you?")
    _ = guess("How are you")
    #expect(typing.missing(of: "How are you?") == "How are you?", "iOS may have dropped it")
    _ = guess("How are you")
    #expect(typing.missing(of: "How are you?") == nil)
    #expect(typing.missing(of: "How are you, Ann?") == "How are you, Ann?", "it has to be whole where nothing of it stands")
    _ = guess("How are you")
    field.before = ""
    _ = guess("How are you, Ann")
    #expect(typing.missing(of: "How are you, Ann? Fine?") == "Ann? Fine?")
  }

  // MARK: An operator who does anything at any time

  /// Whatever happens, text of others stays, and every word of the dictation is there once.
  @Test(arguments: 0..<300)
  mutating func neverTouchesOtherText(seed: UInt64) {
    var random = SeededRandom(state: seed)
    let words = (1...40).map { "w\($0)" }
    var others: [String] = []
    var sent = ""
    for count in stride(from: 2, through: 40, by: 2) {
      switch Int.random(in: 0..<12, using: &random) {
      case 0:  // the message is sent
        sent += field.text + " "
        (field.before, field.after) = ("", "")
      case 1:  // somebody else writes at the cursor
        others.append("<\(others.count)>")
        field.before += " " + others.last! + " "
      case 2:  // the cursor moves to another word
        let place = Int.random(in: 0...field.text.filter { $0 == " " }.count, using: &random)
        let parts = field.text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        (field.before, field.after) = (parts[..<place].map { $0 + " " }.joined(), parts[place...].joined(separator: " "))
      default: break
      }
      // The newest word is often a wrong guess. When it can no longer be corrected, it stays in place of the right one.
      let last = Bool.random(using: &random) ? "x\(count)" : "w\(count)"
      let pause = Int.random(in: 0...2, using: &random)
      for _ in 0...pause { _ = guess((words.prefix(count - 1) + [last]).joined(separator: " ") + ".") }
    }
    _ = finish(words.joined(separator: " ") + ".")
    let all = (sent + field.text).split(whereSeparator: { " .".contains($0) }).map { $0.replacing("x", with: "w") }
    for word in words + others { #expect(all.count { $0 == word } == 1, "\(word) in \(sent)|\(field.text)") }
  }

  // MARK: Helpers

  /// A guess that the recognizer makes twice. The second time, it counts.
  private mutating func guess(_ words: String) -> Typing.Edit {
    apply(typing.guess(words, in: field.shown))
    let edit = typing.guess(words, in: field.shown)
    apply(edit)
    return edit
  }

  private mutating func finish(_ text: String) -> Typing.Edit {
    let edit = typing.finish(text, in: field.shown)
    apply(edit)
    return edit
  }

  private mutating func apply(_ edit: Typing.Edit) {
    field.before.removeLast(edit.deletions)
    field.before += field.bendsQuotes ? edit.insertion.replacing("'", with: "’").replacing("\"", with: "”") : edit.insertion
  }
}

private struct Field {
  var before = "", after = ""
  /// What the app reports instead of the text in front of the cursor.
  var report: String??
  var window = Int.max
  var bendsQuotes = false
  var isReadable = true
  var text: String { before + after }

  var shown: Insertion.Field {
    Insertion.Field(before: report ?? String(before.suffix(window)), after: after, isReadable: isReadable)
  }
}

private struct SeededRandom: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
