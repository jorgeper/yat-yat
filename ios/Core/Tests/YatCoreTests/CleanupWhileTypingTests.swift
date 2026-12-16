import Testing

@testable import YatCore

/// The clean-up together with our `Typing`: every guess is cleaned, and the whole text at the end.
struct CleanupWhileTypingTests {
  private var typing = Typing()
  private var field = ""
  private var cleanup = Cleanup()

  /// Returns what stands in the field after each guess.
  private mutating func hear(_ guesses: [String], cleansGuesses: Bool = true) -> [String] {
    guesses.map { guess in
      let text = cleansGuesses ? cleanup.clean(guess) : guess
      if !text.isEmpty { apply(typing.guess(text, in: Insertion.Field(before: field, after: ""))) }
      _ = typing.wasSent(from: Insertion.Field(before: field, after: ""))  // KeyboardProcess looks again after each guess
      return field
    }
  }
  private mutating func finish(_ text: String) -> Typing.Edit {
    let edit = typing.finish(cleanup.clean(text), in: Insertion.Field(before: field, after: ""))
    apply(edit)
    return edit
  }
  private mutating func apply(_ edit: Typing.Edit) {
    field.removeLast(edit.deletions)
    field += edit.insertion
  }

  /// Parakeet makes these up while nobody speaks yet.
  @Test mutating func aMadeUpSoundAtTheStartIsNeverSeen() {
    #expect(hear(["Uh", "Uh", "Uh.", "Uhr", "Uhr ist", "Uhr ist es"]) == ["", "", "", "", "Uhr", "Uhr ist"])
  }

  @Test mutating func noWordDisappears() {
    let shown = hear([
      "weil", "weil", "weil weil", "weil weil", "weil weil äh", "weil weil äh ich", "weil weil äh ich glaube dass", "weil weil äh ich glaube dass dass",
      "weil weil äh ich glaube dass dass es", "weil weil äh ich glaube dass dass es geht",
    ])
    #expect(shown.last == "weil ich glaube dass es")
    for (before, after) in zip(shown, shown.dropFirst()) { #expect(after.hasPrefix(before)) }
  }

  /// If only the whole text were cleaned, the sound would stand in the field, and everything behind it be typed twice.
  @Test mutating func cleaningOnlyAtTheEndTypesTheRestAgain() {
    let guesses = ["Wir äh treffen uns um", "Wir äh treffen uns um halb acht"].flatMap { [$0, $0] }
    #expect(hear(guesses, cleansGuesses: false).last == "Wir äh treffen uns um halb acht")
    #expect(finish("Wir äh treffen uns um halb acht.") == Typing.Edit(deletions: 27, insertion: "treffen uns um halb acht."))
    (typing, field) = (Typing(), "")
    #expect(hear(guesses).last == "Wir treffen uns um halb acht")
    #expect(finish("Wir äh treffen uns um halb acht.") == Typing.Edit(insertion: "."))
  }

  /// A phrase is known only with its last word. Then the first words change in the field, once.
  @Test mutating func thePhraseReplacesItsFirstWords() {
    cleanup.dictionary = [Cleanup.Entry(heard: "jorge pereira", written: "Jorge Pereira"), Cleanup.Entry(heard: "acme corp", written: "AcmeCorp")]
    let guesses = ["mail to jorge", "mail to jorge pereira", "mail to jorge pereira at acme", "mail to jorge pereira at acme corp"]
    #expect(hear(guesses.flatMap { [$0, $0] }).enumerated().filter { $0.offset % 2 == 1 }.map(\.element) == [
      "mail to jorge", "mail to Jorge Pereira", "mail to Jorge Pereira at acme", "mail to Jorge Pereira at AcmeCorp",
    ])
    #expect(finish("Mail to Jorge Pereira at ACME Corp.").insertion == "Mail to Jorge Pereira at AcmeCorp.")
  }

  /// "acme" is sent already, so "AcmeCorp" comes too late. Nothing comes twice, and no other word is lost.
  @Test mutating func aMessageThatIsSentInTheMiddleOfAPhrase() {
    cleanup.dictionary = [Cleanup.Entry(heard: "acme corp", written: "AcmeCorp")]
    _ = hear(["call acme", "call acme"])
    let sent = field
    field = ""
    _ = hear(["call acme corp now please", "call acme corp now please"])
    #expect(sent == "call acme")
    #expect(field == "now please")
  }

  /// After the line break, the words in front of it are only counted. Both sides have to count the cleaned ones.
  @Test mutating func aLineBreakBetweenFillers() {
    _ = hear(["Hi äh Ann", "Hi äh Ann", "Hi äh Ann ähm how", "Hi äh Ann ähm how"])
    field += "\n"
    _ = hear(["Hi äh Ann ähm how äh are", "Hi äh Ann ähm how äh are", "Hi äh Ann ähm how äh are you", "Hi äh Ann ähm how äh are you"])
    _ = finish("Hi, äh, Ann, ähm, how, äh, are you today?")
    #expect(field == "Hi Ann how\nare you today?")
  }

  /// "Und" gets its small letter only when the sound in front of it is gone.
  @Test mutating func fitsIntoTheSentence() {
    field = "Ich komme"
    #expect(hear(["Äh, und bringe Kuchen", "Äh, und bringe Kuchen"]).last == "Ich komme und bringe Kuchen")
  }
}
