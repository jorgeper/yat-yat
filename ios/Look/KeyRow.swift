import UIKit

/// All keys of the keyboard, in one row. The app shows the same row as the preview of a theme.
final class KeyRow: UIView {
  /// Something that makes sense only for a while.
  enum Offer: Equatable {
    /// Brings a cancelled dictation back.
    case undo
    /// Words that were said somewhere else.
    case insert(String)
  }

  /// iOS adds 12 points above the keyboard and at least 32 below it, so there is hardly a margin here.
  static func height(isLow: Bool) -> CGFloat { (isLow ? 44 : 60) + top }
  private static let top = 3.0

  let globe = KeyRow.key("globe", "Next keyboard")
  let hide = KeyRow.key("keyboard.chevron.compact.down", "Hide keyboard")
  let dictate = DictateKey()
  let undo = KeyRow.key("arrow.uturn.backward", "Undo")
  let accept = UIButton(configuration: .plain())
  let discard = KeyRow.key("xmark", "Discard")
  let delete = KeyRow.key("delete.left", "Delete")
  let cancel = KeyRow.key("xmark", "Cancel")
  let newline = KeyRow.key("return", "Return")

  var theme = Theme.standard { didSet { paint() } }
  /// While it records, `cancel` takes the place of `delete`.
  var isRecording = false {
    didSet {
      guard isRecording != oldValue else { return }
      turned = .now
      showKeys()
    }
  }
  var offer: Offer? { didSet { if offer != oldValue { showKeys() } } }
  /// What the app does after a return. Apple's keyboard shows it with the same signs.
  var returnKey = UIReturnKeyType.default {
    didSet {
      let symbol = switch returnKey {
      case .send: "arrow.up"
      case .search, .google, .yahoo: "magnifyingglass"
      case .go, .next, .route, .join, .continue: "arrow.right"
      case .done: "checkmark"
      default: "return"
      }
      if returnKey != oldValue { newline.configuration?.image = UIImage(systemName: symbol) }
    }
  }
  var onDictate: () -> Void = {}
  var onAccept: (Offer) -> Void = { _ in }

  /// Taps that follow within this time come from the same quick finger, as in iOS.
  private static let doubleTap = Duration.seconds(0.35)
  /// When the recording has begun or ended, and when other keys have appeared.
  private var turned, changed: ContinuousClock.Instant?
  private let narrow: NSLayoutConstraint

  init(hasGlobe: Bool) {
    narrow = dictate.widthAnchor.constraint(equalTo: dictate.heightAnchor)
    super.init(frame: .zero)
    globe.isHidden = !hasGlobe
    hide.configuration?.preferredSymbolConfigurationForImage = .init(pointSize: 16, weight: .medium)  // it is a wide symbol
    accept.accessibilityIdentifier = "accept"
    accept.configuration?.title = "Insert"
    accept.configuration?.titleLineBreakMode = .byTruncatingTail
    accept.configuration?.subtitleLineBreakMode = .byTruncatingTail

    let row = UIStackView(arrangedSubviews: [globe, hide, dictate, undo, accept, discard, delete, cancel, newline])
    row.spacing = 8
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 8),
      row.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -8),
      row.topAnchor.constraint(equalTo: topAnchor, constant: Self.top),
      row.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    for key in smallKeys where key !== accept { key.widthAnchor.constraint(equalToConstant: 52).isActive = true }
    // On touch-down: a dictation should not lose the time a finger needs to lift.
    dictate.addAction(UIAction { [weak self] _ in self?.onDictate() }, for: .touchDown)
    for key in [undo, accept] {
      key.addAction(UIAction { [weak self] _ in if let offer = self?.offer { self?.onAccept(offer) } }, for: .touchUpInside)
    }
    showKeys()
    changed = nil
    paint()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override func layoutSubviews() {
    super.layoutSubviews()
    let radius = (bounds.height - Self.top) * 0.3
    dictate.layer.cornerRadius = radius
    for key in smallKeys { key.configuration?.background.cornerRadius = radius }
  }

  private var smallKeys: [UIButton] { [globe, hide, undo, accept, discard, delete, cancel, newline] }

  private func paint() {
    dictate.theme = theme
    for key in smallKeys {
      key.configuration?.background.backgroundColor = theme.key
      key.configuration?.background.strokeColor = theme.edge
      key.configuration?.baseForegroundColor = theme.symbol
    }
  }

  /// The second tap of a quick finger would end at once what the first one has begun, or hit a key that has just
  /// appeared there. An offer leaves the wide key where it was, and many tap that as soon as they see it.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let key = super.hitTest(point, with: event), now = ContinuousClock.now
    func isRecent(_ change: ContinuousClock.Instant?) -> Bool { change.map { now - $0 < Self.doubleTap } ?? false }
    return isRecent(turned) || isRecent(changed) && key !== dictate ? nil : key
  }

  private func showKeys() {
    changed = .now
    let words: String? = if case .insert(let words) = offer { words } else { nil }
    accept.configuration?.subtitle = words
    accept.accessibilityLabel = "Insert. \(words ?? "")"
    undo.isHidden = offer != .undo
    accept.isHidden = words == nil
    discard.isHidden = words == nil
    delete.isHidden = isRecording || words != nil  // the words need the place
    newline.isHidden = words != nil
    cancel.isHidden = !isRecording
    narrow.isActive = words != nil
  }

  private static func key(_ symbol: String, _ name: String) -> UIButton {
    var configuration = UIButton.Configuration.plain()
    configuration.image = UIImage(systemName: symbol)
    configuration.preferredSymbolConfigurationForImage = .init(pointSize: 18, weight: .medium)
    let key = UIButton(configuration: configuration)
    key.accessibilityLabel = name
    key.accessibilityIdentifier = name.lowercased()
    return key
  }
}
