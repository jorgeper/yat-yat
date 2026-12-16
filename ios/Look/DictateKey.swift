import UIKit

/// The wide key. It starts a dictation, and shows messages.
final class DictateKey: UIControl {
  struct Content: Equatable {
    /// Something that the operator has to know or do first. It takes the place of "Dictate".
    var message: String?
    /// A second line.
    var detail = ""
  }

  private let icon = UIImageView(image: UIImage(named: "tray-idle"))
  private let title = UILabel()
  private let detail = UILabel()
  /// The detail stands below the title, or beside it when the key is low.
  private let words = UIStackView()
  private lazy var sides = [icon.heightAnchor, icon.widthAnchor].map { $0.constraint(equalToConstant: 0) }

  var look = Look() { didSet { if look != oldValue { paint() } } }
  var content = Content() { didSet { if content != oldValue { show() } } }
  /// Where a finger has touched it last, from the left side of the window. This belongs to the dictation and not to the
  /// view: iOS makes a new one when somebody goes to another text field while they speak.
  static var touched: CGFloat?

  init() {
    super.init(frame: .zero)
    let line = UIStackView(arrangedSubviews: [icon, title])
    line.spacing = 7
    line.alignment = .center
    for part in [line, detail] { words.addArrangedSubview(part) }
    words.alignment = .center
    words.isUserInteractionEnabled = false
    icon.contentMode = .scaleAspectFit
    for label in [title, detail] {
      label.adjustsFontSizeToFitWidth = true
      label.minimumScaleFactor = Self.smallest
    }
    words.translatesAutoresizingMaskIntoConstraints = false
    addSubview(words)
    let edge = words.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8)
    edge.priority = .init(999)  // beside an offer, there is hardly room for the sign
    NSLayoutConstraint.activate(
      [words.centerXAnchor.constraint(equalTo: centerXAnchor), words.centerYAnchor.constraint(equalTo: centerYAnchor), edge] + sides)
    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityIdentifier = "dictate"
    accessibilityLabel = "Dictate"
    layer.cornerCurve = .continuous
    (title.textColor, detail.textColor, icon.tintColor) = (.label, .secondaryLabel, .label)
    paint()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// Smaller than this, nobody could read the letters.
  static let smallest = 0.7

  override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { paint() } } }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    Self.touched = touch.location(in: nil).x
    return super.beginTracking(touch, with: event)
  }

  private func paint() {
    backgroundColor = isHighlighted ? .pressedKey : .key
    layer.cornerRadius = look.radius
    (words.axis, words.spacing) = look.hasLowKeys ? (.horizontal, 8) : (.vertical, 1)
    show()
  }

  private func show() {
    let name = "Dictate"
    title.text = content.message ?? name
    // A message can be long, and the key is not wider in a larger size.
    title.font = content.message == nil ? .systemFont(ofSize: look.title, weight: .semibold) : .systemFont(ofSize: 13, weight: .medium)
    detail.text = content.detail
    detail.font = .systemFont(ofSize: 12)
    for side in sides { side.constant = look.title * 1.3 }
    accessibilityValue = [content.message ?? name, content.detail].filter { !$0.isEmpty }.joined(separator: ". ")
    setNeedsLayout()
  }

  override func layoutSubviews() {
    let hasRoomForWords = bounds.width >= 110  // less beside an offer
    icon.isHidden = hasRoomForWords && content.message != nil  // as on the Mac
    title.isHidden = !hasRoomForWords
    detail.isHidden = !hasRoomForWords || content.detail.isEmpty
    super.layoutSubviews()
  }
}
