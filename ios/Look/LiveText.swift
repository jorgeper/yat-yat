import UIKit
import YatCore

/// The words while somebody speaks, at the bottom. New lines push the old ones up and out.
final class LiveText: UIView {
  enum Content: Equatable {
    case words(LiveWords)
    /// A sentence of the keyboard. "Listening…" is as strong as the words, as in Yat Yat.
    case hint(String, isFaint: Bool)
  }

  /// Of the letters.
  var size: CGFloat = 17 { didSet { if size != oldValue { show() } } }
  var content = Content.hint("", isFaint: true) { didSet { if content != oldValue { show() } } }

  private let hint = UILabel()
  private let words = Lines()
  private let fade = CAGradientLayer()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    clipsToBounds = true
    hint.adjustsFontSizeToFitWidth = true
    for view in [hint, words] {
      view.accessibilityIdentifier = "preview"
      addSubview(view)
    }
    fade.colors = [UIColor(white: 0, alpha: 0.45).cgColor, UIColor.black.cgColor]
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// Of two lines.
  static func height(_ size: CGFloat) -> CGFloat { (2 * lineHeight(size)).rounded() }
  private static func lineHeight(_ size: CGFloat) -> CGFloat { size * 1.28 }

  private func show() {
    // A hint can be longer than the place beside the time. Smaller than this, nobody could read it.
    hint.minimumScaleFactor = min(0.7, 11 / size)
    let style = NSMutableParagraphStyle()
    (style.minimumLineHeight, style.maximumLineHeight) = (Self.lineHeight(size), Self.lineHeight(size))
    func text(_ text: String, _ color: UIColor, _ font: UIFont = .systemFont(ofSize: size)) -> NSMutableAttributedString {
      NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
    switch content {
    case .hint(let sentence, let isFaint):
      hint.attributedText = text(sentence, isFaint ? .secondaryLabel : .label, .italicSystemFont(ofSize: size))
      (hint.isHidden, words.isHidden) = (false, true)
    case .words(let preview):
      let all = text(String(Self.end(of: preview.settled)), .label)
      if !preview.settled.isEmpty, !preview.open.isEmpty { all.append(text(" ", .label)) }
      all.append(text(preview.open, .secondaryLabel))  // these may still change
      words.text = all
      (hint.isHidden, words.isHidden) = (true, false)
    }
    setNeedsLayout()
  }

  /// Only the last lines can be seen. After ten minutes, measuring all of them would take longer than reading the sound.
  /// The beginning moves in large steps, because all lines break anew when it does.
  private static func end(of text: String) -> Substring {
    let step = 1_000, start = (text.count / step - 1) * step
    guard start > 0 else { return text[...] }
    return text.dropFirst(start).drop { $0 != " " }.dropFirst()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let line = Self.lineHeight(size)
    hint.frame = CGRect(x: 0, y: pixel(bounds.height - line), width: bounds.width, height: line)
    words.frame = bounds
    fade.frame = bounds
    fade.locations = [0, NSNumber(value: 12 / max(12, bounds.height))]
    layer.mask = !words.isHidden && words.height > bounds.height + 2 ? fade : nil
  }
}

/// The end of a text, at the bottom. A label would draw all of its lines: after two minutes of speech, that is a picture of
/// 13 MB three times a second, and a keyboard has few.
private final class Lines: UIView {
  var text = NSAttributedString() {
    didSet {
      accessibilityLabel = text.string
      setNeedsDisplay()
    }
  }

  init() {
    super.init(frame: .zero)
    (isOpaque, contentMode) = (false, .redraw)
    (isAccessibilityElement, accessibilityTraits) = (true, .staticText)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// Of all lines.
  var height: CGFloat {
    let room = CGSize(width: bounds.width, height: .greatestFiniteMagnitude)
    return text.boundingRect(with: room, options: .usesLineFragmentOrigin, context: nil).height.rounded(.up)
  }

  override func draw(_ rect: CGRect) {
    let height = height
    text.draw(
      with: CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height), options: .usesLineFragmentOrigin, context: nil)
  }
}
