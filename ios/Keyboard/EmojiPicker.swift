import ISEmojiView
import UIKit

/// Emoji to tap, above the row of keys. No keyboard can open Apple's emoji keyboard, so these come from ISEmojiView, see
/// `Vendor`.
final class EmojiPicker: UIView, @preconcurrency EmojiViewDelegate {
  private let onEmoji: (String) -> Void

  init(_ onEmoji: @escaping (String) -> Void) {
    self.onEmoji = onEmoji
    super.init(frame: .zero)
    let settings = KeyboardSettings(bottomType: .categories)
    settings.needToShowDeleteButton = false  // the row of keys below has one
    settings.updateRecentEmojiImmediately = false  // otherwise all others move under the finger
    let emoji = EmojiView(keyboardSettings: settings)
    (emoji.delegate, emoji.backgroundColor) = (self, .clear)
    emoji.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(emoji)
    accessibilityIdentifier = "emoji picker"
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func emojiViewDidSelectEmoji(_ emoji: String, emojiView: EmojiView) { onEmoji(emoji) }
}
