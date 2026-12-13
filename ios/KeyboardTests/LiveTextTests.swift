import Testing
import UIKit

@MainActor
struct LiveTextTests {
  private func text(_ words: Int) -> NSAttributedString {
    NSAttributedString(string: (1...words).map { "word\($0)" }.joined(separator: " "), attributes: [.font: UIFont.systemFont(ofSize: 20)])
  }

  @Test func aShortTextStaysWhole() {
    #expect(LiveText.lastLines(3, of: text(5), width: 300) == text(5))
    #expect(LiveText.lastLines(3, of: NSAttributedString(), width: 300).length == 0)
  }

  /// Otherwise all words would jump whenever one is added.
  @Test func linesStayWhileTheTextGrows() {
    var starts: [String] = []
    for words in 1...200 {
      let shown = LiveText.lastLines(3, of: text(words), width: 300).string
      #expect(text(words).string.hasSuffix(shown))
      let start = String(shown.prefix { $0 != " " })
      if start != starts.last { starts.append(start) }
    }
    #expect((20...60).contains(starts.count), "starts of the first line: \(starts)")
  }
}
