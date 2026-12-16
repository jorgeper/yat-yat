import Testing

@testable import YatCore

/// The cases of Yat Yat, with its words: R43 from chunking.rs, U6 and U25 from liveText.test.ts, and both rules together.
struct LiveWordsTests {
  /// Only the second rule: what is shown after these texts, when all of each can be trusted.
  private func shown(_ texts: [String]) -> LiveWords {
    texts.reduce(into: LiveWords()) { $0.show($1.split(separator: " ").map(String.init)) }
  }

  @Test func r43_shows_only_what_two_guesses_agree_on() {
    var preview = LiveWords()
    func shown(_ guess: String) -> String {
      preview.guess(guess)
      return [preview.settled, preview.open].filter { !$0.isEmpty }.joined(separator: " ")
    }
    #expect(shown("We should rewrite the report.") == "")
    #expect(preview.isEmpty && preview != LiveWords(), "it looks empty, and has the guess in mind")
    #expect(shown("We should rewrite the onboarding copy.") == "We should rewrite the")
    #expect(!preview.isEmpty)
    #expect(shown("We should rewrite the onboarding copy we can't be able to.") == "We should rewrite the onboarding copy")
    #expect(shown("We should rewrite the onboarding copy rather than add.") == "We should rewrite the onboarding copy")
    #expect(shown("We should rewrite the onboarding copy, rather than add.") == "We should rewrite the onboarding copy rather than add")
  }

  @Test func r43_a_word_that_is_read_anew_hides_nothing_behind_it() {
    var preview = LiveWords()
    preview.guess("its own memory, how will it load its memory.")
    preview.guess("its own memory, how we it will load its memory and so")
    #expect(preview.open == "its own memory, how we it will load its memory")
  }

  @Test func u6_agreement_settles_words_as_the_text_grows() {
    #expect(shown(["hello world"]).settled == "")
    #expect(shown(["hello world"]).open == "hello world")
    let grown = shown(["hello", "hello world", "hello world again"])
    #expect((grown.settled, grown.open) == ("hello world", "again"))
    let other = shown(["hello ward", "hello world"])
    #expect((other.settled, other.open) == ("hello", "world"))
  }

  @Test func u6_settled_words_never_go_and_never_change() {
    var preview = shown(["hello world", "hello world how are", "hello world how are you"])
    #expect(preview.settled == "hello world how are")
    preview.show(["hello"])
    #expect(preview.settled == "hello world how are")
    #expect(shown(["Hello world", "Hello world again", "HELLO WORLD again more"]).settled == "Hello world again")
    let signs = shown(["hello.", "hello there"])
    #expect((signs.settled, signs.open) == ("hello.", "there"))
  }

  @Test(arguments: [[], ["."], ["..."]]) func u6_a_guess_without_words_changes_nothing(words: [String]) {
    let before = shown(["hello world", "hello world friend"])
    var after = before
    after.show(words)
    #expect(after == before)
  }

  @Test func u25_words_that_merge_or_split_are_neither_repeated_nor_swallowed() {
    let merged = shown(Array(repeating: "update the third party notices since we bumped two", count: 2)
      + ["update the third-party notices since we bumped two dependencies"])
    #expect((merged.settled, merged.open) == ("update the third party notices since we bumped two", "dependencies"))
    let split = shown(Array(repeating: "write the changelog tonight and tomorrow", count: 2)
      + ["write the change log tonight and tomorrow we test"])
    #expect((split.settled, split.open) == ("write the changelog tonight and tomorrow", "we test"))
    let unclear = shown(["one two three four", "one two three four", "alpha beta gamma delta epsilon"])
    #expect((unclear.settled, unclear.open) == ("one two three four", "epsilon"))
  }

  /// In Yat Yat, nothing settles any more after that.
  @Test func aSettledWordThatIsReadDifferentlyStopsNothing() {
    let start = ["his sawtoothed knife was", "his sawtoothed knife was on the"]
    let split = shown(start + ["his saw toothed knife was on the table", "his saw toothed knife was on the table and"])
    #expect((split.settled, split.open) == ("his sawtoothed knife was on the table", "and"))
    let other = shown(start + ["this sawtoothed knife was on the table", "this sawtoothed knife was on the table and"])
    #expect((other.settled, other.open) == ("his sawtoothed knife was on the table", "and"))
  }

  /// A guess comes every 0.3 s. One later a word appears, two later it is settled.
  @Test func aWordAppearsWithTheNextGuessAndSettlesWithTheOneAfter() {
    var preview = LiveWords()
    var seen: [[String]] = []
    for guess in ["Ich", "Ich komme", "Ich komme heute", "Ich komme heute später", "Ich komme heute später."] {
      preview.guess(guess)
      seen.append([preview.settled, preview.open])
    }
    #expect(seen == [["", ""], ["", "Ich"], ["Ich", "komme"], ["Ich komme", "heute"], ["Ich komme heute", "später"]])
  }

  /// Ten minutes are about 1,500 words, and a guess must not hold up the keyboard. The second guess reads the first word
  /// differently, so all others have to be compared: those of 400 words are, and 3,000 would take too long.
  @Test(arguments: [(400, "word398"), (3_000, "")])
  func aLongTextTakesNoTime(count: Int, last: String) {
    let words = (0..<count).map { "word\($0)" }
    var preview = LiveWords()
    let time = ContinuousClock().measure {
      preview.guess(words.dropLast().joined(separator: " "))
      preview.guess((["other"] + words.dropFirst()).joined(separator: " "))
    }
    #expect(preview.open.hasSuffix(last) && preview.open.isEmpty == last.isEmpty)
    #expect(time < .seconds(1))
  }
}
