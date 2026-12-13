import Testing
import YatCore

struct InsertionTests {
  struct Case: Sendable {
    let field: String, dictated: String, result: String
    let isSearchOrAddress: Bool

    /// "|" in `field` is the cursor, and `result` is what the operator sees afterwards.
    init(_ field: String, _ dictated: String, _ result: String, isSearchOrAddress: Bool = false) {
      (self.field, self.dictated, self.result, self.isSearchOrAddress) = (field, dictated, result, isSearchOrAddress)
    }
  }

  @Test(arguments: cases + signs)
  func dictatedTextFitsIntoTheField(example: Case) {
    let parts = example.field.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    // Where the field has nothing, iOS says nil or gives an empty text.
    for nothing in [nil, ""] {
      let field = Insertion.Field(
        before: parts[0].isEmpty ? nothing : parts[0], after: parts[1].isEmpty ? nothing : parts[1],
        isSearchOrAddress: example.isSearchOrAddress)
      #expect(parts[0] + Insertion.text(example.dictated, into: field) + parts[1] == example.result)
    }
  }

  private static let cases = [
    Case("|", " Hello \r\n\n there.\n", "Hello there."),
    Case("Hello|world", " \n ", "Helloworld"),
    Case("\u{200B}|\u{FEFF}", "Hello.", "\u{200B}Hello.\u{FEFF}"),

    // A space in front
    Case("Hello|", "Max.", "Hello Max."),
    Case("-|", "Milch", "- Milch"),
    Case("built-|", "In storage.", "built-in storage."),
    Case("Yes|", ", please.", "Yes, please."),
    Case("Es sind|", "-5 Grad.", "Es sind -5 Grad."),

    // What follows
    Case("|world", "Now", "Now world"),
    Case("Hello| world", "Big.", "Hello Big world"),
    Case("Hel|lo", "Max.", "Hel Max lo"),
    Case("Das Haus (|) ist alt.", "Siehe Bild.", "Das Haus (Siehe Bild) ist alt."),
    Case("Er rief „|“.", "Halt.", "Er rief „Halt“."),
    Case("He said “‘|’ to me.”", "Stop.", "He said “‘Stop’ to me.”"),
    Case("|\"Stop\" she said.", "Then.", "Then \"Stop\" she said."),

    // A full stop at the end
    Case("| ", "Hello.", "Hello. "),
    Case("|\nworld", "Hello.", "Hello.\nworld"),
    Case("| world", "Hello...", "Hello... world"),
    Case("| world", "Hello?", "Hello? world"),
    Case("| tomorrow", "We meet at 5 p.m.", "We meet at 5 p.m. tomorrow"),
    Case("We meet|.", "At 5 p.m.", "We meet at 5 p.m."),
    Case("| Äpfel", "Obst, v. a.", "Obst, v. a. Äpfel"),
    Case("| 50 Euro", "Das kostet ca.", "Das kostet ca. 50 Euro"),
    Case("| and more", "Apples etc.", "Apples etc. and more"),
    Case("| und mehr", "Äpfel usw.", "Äpfel usw. und mehr"),
    Case("| are good", "Apples etc. and pears.", "Apples etc. and pears are good"),
    Case("| is new", "Version 3.5.", "Version 3.5 is new"),
    Case("|", "Weather in Berlin.", "Weather in Berlin", isSearchOrAddress: true),
    Case("|", "How old is Berlin?", "How old is Berlin?", isSearchOrAddress: true),
    Case("I came home. | It was late.", "I was tired.", "I came home. I was tired. It was late."),
    Case("| Äpfel sind gut.", "Rote.", "Rote Äpfel sind gut."),
    Case("| IT is slow.", "Our.", "Our IT is slow."),

    // A small letter inside a sentence
    Case("I|", "Was late.", "I was late."),
    Case("I came\u{A0}|", "And went.", "I came\u{A0}and went."),
    Case("I saw |", "A dog.", "I saw a dog."),
    Case("Ich weiß es |", "Nicht.", "Ich weiß es nicht."),
    Case("Um 5 |", "Über Berlin.", "Um 5 über Berlin."),
    Case("1) Milch |", "Und Brot", "1) Milch und Brot"),
    Case("Well, |", "It's late.", "Well, it's late."),
    Case("At 5 p.m., |", "The food was good.", "At 5 p.m., the food was good."),
    Case("\"Stop,\" |", "She said.", "\"Stop,\" she said."),
    Case("Das Haus („alt“) |", "Und der Garten.", "Das Haus („alt“) und der Garten."),

    // No small letter for names, nouns, "I", acronyms, compounds, labels and the polite "Sie"
    Case("Das ist |", "Andreas.", "Das ist Andreas."),
    Case("Ich habe eine |", "These dazu.", "Ich habe eine These dazu."),
    Case("Well, |", "I'm late.", "Well, I'm late."),
    Case("Ask |", "IT about it.", "Ask IT about it."),
    Case("Meine |", "To-do-Liste.", "Meine To-do-Liste."),
    Case("Option | ist gut", "A.", "Option A ist gut"),
    Case("Können |", "Sie mir helfen?", "Können Sie mir helfen?"),

    // No small letter at the start of a sentence
    Case("Hi Max,\n|", "The food is good.", "Hi Max,\nThe food is good."),
    Case("I like America. |", "The food is good.", "I like America. The food is good."),
    Case("Nimm z. B. Äpfel. |", "Die Birne ist faul.", "Nimm z. B. Äpfel. Die Birne ist faul."),
    Case("- |", "The milk", "- The milk"),
    Case("10) |", "The milk", "10) The milk"),
    Case(" (a) |", "The milk", " (a) The milk"),
  ]

  /// What each sign and each abbreviation does to the next word.
  private static let signs = [
    "([{„‚/@".map { Case("Das:\($0)|", "Haus", "Das:\($0)Haus") },
    "\"'“‘«»‹›#".map { Case("Das \($0)|", "Haus", "Das \($0)Haus") },
    ".,;:!?…)]}\"'“”‘’«»‹›#%€😀".map { Case("Haus\($0)|", "Garten", "Haus\($0) Garten") },
    ".,;:!?…)]}\"'“”‘’«»‹›/".map { Case("Das |\($0)", "Haus", "Das Haus\($0)") },
    "([{„‚@#€😀".map { Case("|\($0)Garten", "Haus", "Haus \($0)Garten") },
    ".!?".map { Case("Komm|\($0)", "Nach Hause\($0)", "Komm nach Hause\($0)") },
    "-–—".flatMap {
      [
        Case("Haus\($0)|", "Garten", "Haus\($0)Garten"), Case("Haus \($0)|", "Garten", "Haus \($0) Garten"),
        Case("|\($0)Garten", "Haus", "Haus\($0)Garten"), Case("|\($0) Garten", "Haus", "Haus \($0) Garten"),
      ]
    },
    ["und", "oder", "bis", "and", "or"].map { Case("Hin-|", "\($0.capitalized) Rückweg", "Hin- \($0) Rückweg") },

    // The sentence goes on
    "([{/-–—".map { Case("Haus \($0) |", "Und Garten", "Haus \($0) und Garten") },
    ",;)]}\"'“”‘’«»‹›#%€$£°&".map { Case("Haus\($0) |", "Und Garten", "Haus\($0) und Garten") },
    [
      "e.g.", "e. g.", "i.e.", "i. e.", "vs.", "z.B.", "z. B.", "Z. B.", "d.h.", "d. h.", "u.a.", "u. a.", "bzw.",
      "ca.", "Ca.", "evtl.", "ggf.", "inkl.",
    ].map { Case("\($0) |", "Ein Garten", "\($0) ein Garten") },

    // A new one starts, or nobody knows
    "„‚\"'“‘«»‹›".map { Case("Haus \($0)|", "Und Garten", "Haus \($0)Und Garten") },
    [".", ":", "!", "?", "…", ".“", "😀", ";)", " ;)", " :-(", " ;-(", " etc.", " usw.", " p.m.", ", CA."].map {
      Case("Haus\($0) |", "Und Garten", "Haus\($0) Und Garten")
    },
  ].flatMap { $0 }
}
