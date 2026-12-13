import Testing

@testable import yat

struct ScoreTests {
  @Test(arguments: [
    ("Yes, it's fine.", "yes it’s fine", Errors()),
    ("one two three", "one too three", Errors(wrong: 1)),
    ("one two three", "one three", Errors(missing: 1)),
    ("one two three", "one two or three", Errors(extra: 1)),
    ("one two three four", "two tree four five", Errors(wrong: 1, missing: 1, extra: 1)),
    ("one two", "", Errors(missing: 2)),
  ])
  func countsTheWordsThatDiffer(said: String, heard: String, expected: Errors) {
    #expect(Errors(said: said.spokenWords, heard: heard.spokenWords) == expected)
  }
}
