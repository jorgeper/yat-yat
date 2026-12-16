import ISEmojiView
import Testing
import UIKit
import YatCore

/// The emoji come from ISEmojiView. These tests hold what the keyboard needs from it.
@MainActor
struct EmojiPickerTests {
  @Test(arguments: Settings.Size.allCases, [AppleKeys.Screen.upright, .side])
  func aTapTypesAnEmoji(size: Settings.Size, screen: AppleKeys.Screen) throws {
    var typed: [String] = []
    let picker = EmojiPicker { typed.append($0) }
    picker.frame = CGRect(x: 0, y: 0, width: 386, height: Look(.init(.all, size), on: screen).emojiHeight)
    picker.layoutIfNeeded()
    let all = lists(in: picker), emoji = try #require(all.first), categories = try #require(all.last)
    #expect(all.count == 2 && emoji.numberOfSections == 9 && categories.numberOfItems(inSection: 0) == 9)
    #expect(emoji.topEdgeEffect.isHidden, "iOS blurs the first row")
    #expect((0..<9).map { emoji.numberOfItems(inSection: $0) }.reduce(0, +) > 1_800)

    // The first section has the ones that were used last.
    for item in [0, 1] { emoji.delegate?.collectionView?(emoji, didSelectItemAt: IndexPath(item: item, section: 1)) }
    #expect(typed == ["😀", "😃"])
    for path in emoji.indexPathsForVisibleItems {
      let frame = try #require(emoji.layoutAttributesForItem(at: path)).frame
      #expect(frame.height >= 34 && frame.width >= 34, "nobody can hit it")
      #expect(frame.maxY <= emoji.bounds.maxY + 0.5, "only half of it can be seen")
    }
  }

  /// The keyboard has its own key for that, in the same place as always.
  @Test func hasNoDeleteKey() {
    let picker = EmojiPicker { _ in }
    func buttons(in view: UIView) -> [UIButton] { view.subviews.flatMap { ($0 as? UIButton).map { [$0] } ?? buttons(in: $0) } }
    #expect(!buttons(in: picker).contains { !$0.isHidden })
  }

  /// All of them take several megabytes, and the keyboard has few.
  @Test func isGoneWhenNobodyNeedsIt() async throws {
    let panel = KeyPanel()
    panel.above = EmojiPicker { _ in }
    let picker = Weak(view: panel.above)
    #expect(picker.view != nil)
    panel.above = nil
    for _ in 0..<100 where picker.view != nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(picker.view == nil)
  }

  private struct Weak { weak var view: UIView? }

  private func lists(in view: UIView) -> [UICollectionView] {
    view.subviews.flatMap { ($0 as? UICollectionView).map { [$0] } ?? lists(in: $0) }
  }
}
