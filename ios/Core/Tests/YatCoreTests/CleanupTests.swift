import Testing

@testable import YatCore

/// Our own lists: for somebody who dictates German, English and both in one sentence.
struct CleanupTests {
  /// The Mac may have written them into the file.
  @Test func fillersMayHaveCapitalLettersAndSpaces() {
    #expect(Cleanup(fillers: ["Also", " SOZUSAGEN "]).clean("Das ist also sozusagen gut.") == "Das ist gut.")
  }

  private let cleanup = Cleanup()

  @Test(arguments: [
    // Fillers in English, but not here.
    "Wir treffen uns um halb acht, und er bringt Kuchen mit.", "Um das zu testen, um Himmels willen!", "Die Zeit ist um.",
    "Das ist mir eh egal, wie eh und je.", "Ah, okay.", "Er kam, um, wie er sagte, zu helfen.",
    // Units and answers.
    "Die alte Kamera nimmt 35 mm Film.", "It rained 5 mm.", "Mhm.", "Mhm, aber erst morgen.", "Uh-huh, mm-hmm.",
    // Words that are right twice.
    "Die Gebäude, die die Skyline ausmachen", "Ich glaube, dass das das Problem ist.", "Formen Sie sie dann zu einem Ball.",
    "Der Prozess, der der Bevölkerung hilft", "Wenn er er selbst ist", "Baden Baden", "Nein nein, sehr sehr gut",
    "I know that that is true.", "She had had a bad night.", "It gave her her health.", "What it is is a problem.",
    "Very very good, no no never", "You can use a Boda Boda.", "Äpfel, Birnen und und und.", "Ruf mich an an Weihnachten.",
    "Nur wenn ich ich selbst sein kann", "In der zur zur Verfügung stehenden Zeit", "The one I was thinking of of course",
    // Names in capital letters.
    "Sie studiert an der UHH.", "He was born at UH Manoa.",
    // Numbers, spellings and addresses.
    "Call 0 1 7 1 1 2 2 3.", "three two three five five five zero one", "Rina Kell, R I N A K E L L.", "H A W A I I",
    "https colon slash slash example dot com",
    // Signs that stand alone.
    "Bis 1976 wurden 30 % restauriert.", "Berlin - Hamburg", "Das kostet 5 € mehr.",
    "", "Straße, Übung, Ärger und Öl", "Uhr, Uhu, Ähre, ähnlich, Öhr, umgehen, Erde, erst, summen, ahnen, ehe",
  ])
  func takesNoWordOut(text: String) { #expect(cleanup.clean(text) == text) }

  @Test(arguments: [
    ("Ich habe äh gestern ähm angerufen.", "Ich habe gestern angerufen."),
    ("Äh, das ist gut.", "Das ist gut."),
    ("Ähm, über uns.", "Über uns."),
    ("Öhm ja. Öh, nein.", "Ja. Nein."),
    ("Wir kommen äh um acht, ähm.", "Wir kommen um acht."),
    ("Ist das so, äh?", "Ist das so?"),
    ("Das Meeting uh ist um drei.", "Das Meeting ist um drei."),
    ("One of the biggest developments of that time. uh as a result", "One of the biggest developments of that time. As a result"),
    ("Uh, iPhone and iPad", "iPhone and iPad"),
    ("Wir nehmen z.B. äh ein Haus. Äh und e.g. uh the map", "Wir nehmen z.B. ein Haus. Und e.g. the map"),
    ("Ich glaube, dass dass es geht, weil weil the the store and and and we we know.", "Ich glaube, dass es geht, weil the store and we know."),
    ("Äh.", ""), ("Uh uh", ""), ("Hm.", ""), ("Hmm, mm, mh, ehh, mmm, uhhh", ""),
    // "um" in both languages.
    ("Um, I think we should go.", "I think we should go."), ("So um let's go", "So let's go"), ("Um um yes", "Yes"), ("Um.", ""),
    ("So um um let's go", "So let's go"), ("We um ähm um leave at ten.", "We leave at ten."),
    ("The meeting is um at ten. Wir treffen uns um zehn.", "The meeting is at ten. Wir treffen uns um zehn."),
  ])
  func takesOutWhatNobodyWantsToRead(dictated: String, text: String) { #expect(cleanup.clean(dictated) == text) }

  /// Only one of two commas goes, because "ja, äh, ich komme" needs the other one.
  @Test func aCommaCanRemain() {
    #expect(cleanup.clean("ja, äh, ich komme") == "ja, ich komme")
    #expect(cleanup.clean("Ich habe, ähm, gestern angerufen.") == "Ich habe, gestern angerufen.")
  }

  @Test func writesTheWordsOfTheOperator() {
    var cleanup = cleanup
    cleanup.dictionary = [
      Cleanup.Entry(heard: "yat yat", written: "YatYat"), Cleanup.Entry(heard: "müller lüdenscheidt", written: "Müller-Lüdenscheidt"),
      Cleanup.Entry(heard: "kubernetis", written: "Kubernetes"), Cleanup.Entry(heard: "c++", written: "C++"),
      Cleanup.Entry(heard: "strasse", written: "Straße"), Cleanup.Entry(heard: "sozusagen", written: ""),
    ]
    #expect(cleanup.clean("öffne yat yat, bitte") == "öffne YatYat, bitte")
    #expect(cleanup.clean("Herr MÜLLER LÜDENSCHEIDT.") == "Herr Müller-Lüdenscheidt.")
    #expect(cleanup.clean("der Kubernetis-Cluster, kein Kubernetisführer") == "der Kubernetes-Cluster, kein Kubernetisführer")
    #expect(cleanup.clean("in c++ und c++17") == "in C++ und C++17")
    #expect(cleanup.clean("die Strasse") == "die Straße")
    #expect(cleanup.clean("xyat yat yat") == "xyat YatYat", "a match can begin inside of one that does not count")
  }
}
