import UIKit

/// Shows the last lines of a text that grows. Only these are drawn, because a view that scrolls needs far more memory.
final class LiveText: UIView {
  private let label = UILabel()

  var text = NSAttributedString() {
    didSet {
      guard text != oldValue else { return }
      accessibilityLabel = text.string
      setNeedsLayout()
    }
  }

  init() {
    super.init(frame: .zero)
    clipsToBounds = true
    label.numberOfLines = 0
    addSubview(label)
    isAccessibilityElement = true
    accessibilityTraits = .staticText
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// A short text begins at the top, a long one ends at the bottom.
  override func layoutSubviews() {
    super.layoutSubviews()
    label.attributedText = Self.lastLines(8, of: text, width: bounds.width)
    let height = label.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
    label.frame = CGRect(x: 0, y: min(0, bounds.height - height), width: bounds.width, height: height)
  }

  /// Cut at the beginning of a line, so that the lines stay as they are while the text grows.
  static func lastLines(_ count: Int, of text: NSAttributedString, width: CGFloat) -> NSAttributedString {
    let path = CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 1_000_000), transform: nil)
    let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), path, nil)
    let lines = CTFrameGetLines(frame) as! [CTLine]
    guard lines.count > count else { return text }
    let start = CTLineGetStringRange(lines[lines.count - count]).location
    return text.attributedSubstring(from: NSRange(location: start, length: text.length - start))
  }
}
