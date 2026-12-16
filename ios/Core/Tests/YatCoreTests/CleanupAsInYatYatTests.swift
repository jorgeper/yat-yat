import Testing

@testable import YatCore

/// Every test of Yat Yat, with its words and under its names: 24 from cleanup.rs, I2 from validate-stt.mjs, and what
/// fillers.test.ts and dictionary-ui.test.tsx say about the lists. They run with Yat Yat's own standard lists. Only
/// `r4_unicode_safe` has "uh" in the place of "um", because here, "um" stays between German words.
struct CleanupAsInYatYatTests {
  static let fillers = ["uh", "um", "uhm", "umm", "uhh", "hmm", "hm", "mm", "mmm", "mhm", "er", "erm", "ah", "eh"]
  static let standard = Cleanup(fillers: fillers, stutters: nil)

  private func c(_ text: String) -> String { Self.standard.clean(text) }
  private func dict(_ entries: [(String, String)]) -> Cleanup {
    Cleanup(fillers: Self.fillers, stutters: nil, dictionary: entries.map { Cleanup.Entry(heard: $0, written: $1) })
  }

  // R1: fillers

  @Test func r1_strips_default_fillers_whole_word() {
    #expect(c("I was um thinking") == "I was thinking")
    #expect(c("uh let's go") == "Let's go")
    #expect(c("so hmm what now") == "so what now")
  }

  @Test func r1_word_boundaries_protect_real_words() {
    for text in ["my umbrella is here", "summer is warm", "the era of ahoy"] { #expect(c(text) == text) }
  }

  @Test func r1_leading_filler_capitalization_repair() {
    #expect(c("um, hello there") == "Hello there")
    #expect(c("Great. um, next point") == "Great. Next point")
  }

  @Test func r1_filler_comma_repair() {
    #expect(c("I was, um, thinking") == "I was, thinking")
    #expect(c("yes, uh, I agree") == "yes, I agree")
    #expect(c("stop it, um.") == "stop it.")
  }

  @Test func r1_custom_filler_list() {
    let cleanup = Cleanup(fillers: ["like"], stutters: nil)
    #expect(cleanup.clean("it was like huge") == "it was huge")
    #expect(cleanup.clean("um hello") == "um hello")
  }

  // R2 strips noises like "[music]". Only what it keeps counts here, see Cleanup

  @Test func r2_keeps_real_parenthetical_content() {
    for text in ["the result (see appendix) is fine", "array[index] notation"] { #expect(c(text) == text) }
  }

  // R3: repeated words

  @Test func r3_collapses_immediate_repeats() {
    #expect(c("the the store") == "the store")
    #expect(c("The the store") == "The store")
    #expect(c("go go go") == "go")
  }

  @Test func r3_preserved_when_setting_off() {
    #expect(Cleanup(fillers: Self.fillers, stutters: []).clean("he had had enough") == "he had had enough")
  }

  @Test func r3_no_collapse_across_sentence_punctuation() {
    #expect(c("I know. Know what?") == "I know. Know what?")
  }

  // R4: edge cases

  @Test func r4_empty_and_all_filler() {
    for text in ["", "   ", "um uh umm hmm", "um, uh."] { #expect(c(text) == "") }
  }

  @Test func r4_whitespace_collapse() {
    #expect(c("hello    world\n\nagain") == "hello world again")
    #expect(c("  padded  ") == "padded")
  }

  @Test func r4_punctuation_stranding_repaired() {
    #expect(c("well um ... fine") == "well... fine")
  }

  @Test func r4_unicode_safe() {
    #expect(c("café uh münchen") == "café münchen")
    #expect(c("uh über alles") == "Über alles")
  }

  // R12: the personal dictionary

  @Test func r12_case_insensitive_whole_word_replacement() {
    let cleanup = dict([("acme corp", "AcmeCorp")])
    #expect(cleanup.clean("I emailed acme corp today") == "I emailed AcmeCorp today")
    #expect(cleanup.clean("ACME CORP rocks") == "AcmeCorp rocks")
  }

  @Test func r12_multi_word_phrase() {
    #expect(
      dict([("jorge pereira", "Jorge Pereira")]).clean("send it to jorge pereira please") == "send it to Jorge Pereira please")
  }

  @Test func r12_no_partial_word_match() {
    let cleanup = dict([("cat", "feline")])
    #expect(cleanup.clean("the catalog lists a cat") == "the catalog lists a feline")
    #expect(cleanup.clean("concatenate the strings") == "concatenate the strings")
  }

  @Test func r12_from_is_literal_not_regex() {
    let node = dict([("node.js", "Node.js")])
    #expect(node.clean("we use node.js here") == "we use Node.js here")
    #expect(node.clean("a nodeXjs impostor") == "a nodeXjs impostor")
    #expect(dict([("c(x)", "c of x")]).clean("compute c(x) now") == "compute c of x now")
  }

  @Test func r12_replacement_is_literal_no_expansion() {
    #expect(dict([("ten dollars", "$10")]).clean("that costs ten dollars now") == "that costs $10 now")
  }

  @Test func r12_entries_apply_in_list_order() {
    #expect(dict([("alpha", "beta"), ("beta", "gamma")]).clean("alpha") == "gamma")
  }

  @Test func r12_blank_from_entries_are_ignored() {
    #expect(dict([("", "nope"), ("   ", "nope"), ("ok", "fine")]).clean("all ok here") == "all fine here")
  }

  @Test func r12_caps_enforced() {
    let inert = (0..<Cleanup.mostEntries).map { ("inert\($0)", "unused\($0)") }
    #expect(dict(inert + [("target", "replaced")]).clean("the target stands") == "the target stands")
    let long = String(repeating: "x", count: Cleanup.mostCharacters + 1)
    #expect(dict([(long, "short")]).clean("keep \(long) intact") == "keep \(long) intact")
  }

  @Test func r12_empty_dictionary_is_identity() {
    let text = "so um the the plan is fine"
    #expect(dict([]).clean(text) == c(text))
  }

  @Test func r12_runs_after_fillers_and_repeats() {
    #expect(dict([("jorge pereira", "Jorge Pereira")]).clean("email jorge um pereira now") == "email Jorge Pereira now")
    var cleanup = dict([("yat yat", "Yat Yat")])
    #expect(cleanup.clean("open yat yat now") == "open yat now")
    cleanup.stutters = []
    #expect(cleanup.clean("open yat yat now") == "open Yat Yat now")
  }

  @Test func i2_cleanup_only_mode() {
    #expect(c("so um i think we should uh ship it on on tuesday") == "so i think we should ship it on tuesday")
  }

  // U4 and U10: changing the lists

  @Test func u4_adds_normalized_words() {
    var list = ["um"]
    list.add(filler: "  Basically ")
    #expect(list == ["um", "basically"])
  }

  @Test(arguments: ["um", "UM", "   ", "you know"]) func u4_rejects_duplicates_empties_and_multi_word_entries(word: String) {
    var list = ["um", "uh"]
    list.add(filler: word)
    #expect(list == ["um", "uh"])
  }

  @Test func u10_adds_changes_and_never_saves_without_heard() {
    var list: [Cleanup.Entry] = []
    list.set(Cleanup.Entry(heard: "  yat yat ", written: "Yat Yat"))
    list.set(Cleanup.Entry(heard: "acme corp", written: "AcmeCorp"))
    list.set(Cleanup.Entry(heard: "   ", written: "orphan"))
    list.set(Cleanup.Entry(heard: "", written: "orphan"), at: 0)
    #expect(list == [Cleanup.Entry(heard: "yat yat", written: "Yat Yat"), Cleanup.Entry(heard: "acme corp", written: "AcmeCorp")])
    list.set(Cleanup.Entry(heard: "acme corporation", written: "AcmeCorp"), at: 1)
    #expect(list[1].heard == "acme corporation")
    list.set(Cleanup.Entry(heard: "gone", written: ""), at: 2)
    #expect(list.count == 2, "its row may have been removed meanwhile")
    list.set(Cleanup.Entry(heard: String(repeating: "x", count: 150), written: ""))
    #expect(list.last?.heard.count == 100)
    list = Array(repeating: list[0], count: Cleanup.mostEntries)
    list.set(Cleanup.Entry(heard: "one more", written: ""))
    #expect(list.count == Cleanup.mostEntries)
  }
}
