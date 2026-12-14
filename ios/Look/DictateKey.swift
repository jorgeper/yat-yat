import UIKit

/// The wide key. It starts and ends a dictation, and says what there is to know. While it listens, bars move with the
/// voice.
final class DictateKey: UIControl {
  enum Content: Equatable {
    /// A second, smaller line can say more.
    case words(title: String, detail: String, symbol: String)
    case sound(level: Double)
  }

  private let icon = UIImageView()
  private let title = UILabel()
  private let detail = UILabel()
  private let words: UIStackView
  private let stop = UIImageView(image: UIImage(systemName: "stop.fill"))
  private let bars = SoundBars()

  var theme = Theme.standard { didSet { paint() } }
  var content = Content.words(title: "", detail: "", symbol: "") { didSet { if content != oldValue { show(oldValue) } } }

  init() {
    let line = UIStackView(arrangedSubviews: [icon, title])
    line.spacing = 7
    line.alignment = .center
    words = UIStackView(arrangedSubviews: [line, detail])
    words.axis = .vertical
    words.alignment = .center
    words.spacing = 2
    super.init(frame: .zero)

    layer.cornerCurve = .continuous
    icon.preferredSymbolConfiguration = .init(pointSize: 17, weight: .semibold)
    detail.numberOfLines = 2
    detail.textAlignment = .center
    detail.adjustsFontSizeToFitWidth = true
    detail.minimumScaleFactor = 0.8
    stop.preferredSymbolConfiguration = .init(pointSize: 15, weight: .semibold)
    stop.contentMode = .center

    for view in [words, stop, bars] {
      view.isUserInteractionEnabled = false
      addSubview(view)
    }
    words.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      words.centerXAnchor.constraint(equalTo: centerXAnchor), words.centerYAnchor.constraint(equalTo: centerYAnchor),
      words.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 10),
    ])

    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityIdentifier = "dictate"
    accessibilityLabel = "Dictate"
    paint()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.75 : 1 } }

  private var isSound: Bool { if case .sound = content { true } else { false } }

  private func paint() {
    backgroundColor = isSound ? theme.listening : theme.dictate
    for label in [title, detail] { label.textColor = theme.dictateText }
    icon.tintColor = theme.dictateText
    stop.tintColor = theme.sound[0]
    if bars.theme != theme { bars.theme = theme }

    func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
      let system = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
      return UIFont(descriptor: system.fontDescriptor.withDesign(theme.font) ?? system.fontDescriptor, size: size)
    }
    (title.font, detail.font) = (font(17, .semibold), font(12, .regular))
    setNeedsLayout()
  }

  private func show(_ old: Content) {
    switch content {
    case .words(let title, let detail, let symbol):
      self.title.text = title
      self.detail.text = detail
      icon.image = UIImage(systemName: symbol)
      bars.isMoving = false
    case .sound(let level):
      bars.level = level
      bars.isMoving = true
    }
    for view in [stop, bars] { view.isHidden = !isSound }
    words.isHidden = isSound
    setNeedsLayout()
    accessibilityValue = switch content {
    case .words(let title, let detail, _): [title, detail].filter { !$0.isEmpty }.joined(separator: ". ")
    case .sound: "Listening"
    }
    if case .sound = old, isSound { return }
    UIView.transition(with: self, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.paint() }
  }

  override func layoutSubviews() {
    layer.borderWidth = 1
    layer.borderColor = theme.edge.resolvedColor(with: traitCollection).cgColor  // a layer does not follow the dark mode
    let hasRoomForWords = bounds.width >= 110  // less beside an offer
    title.isHidden = !hasRoomForWords
    detail.isHidden = !hasRoomForWords || detail.text?.isEmpty != false
    super.layoutSubviews()

    stop.frame = CGRect(x: 0, y: 0, width: 44, height: bounds.height)
    bars.frame = theme.style == .bars
      ? bounds.insetBy(dx: 42, dy: bounds.height * 0.2)
      : bounds.inset(by: .init(top: bounds.height * 0.1, left: 44, bottom: bounds.height * 0.1, right: 16))
  }
}
