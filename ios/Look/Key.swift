import UIKit

/// A small key, with the colors and the signs of Apple's keys.
final class Key: UIButton {
  /// The face on Apple's own key for the emoji.
  static let emoji = "emoji.face.grinning"

  var look = Look() { didSet { if look != oldValue { paint() } } }

  init(_ name: String, _ symbol: String?, color: UIColor = .label) {
    super.init(frame: .zero)
    var configuration = UIButton.Configuration.plain()
    configuration.image = symbol.flatMap(Self.sign)
    configuration.contentInsets = .init(top: 0, leading: 4, bottom: 0, trailing: 4)
    configuration.baseForegroundColor = color
    configuration.cornerStyle = .fixed  // or larger letters in iOS would make circles of the keys
    self.configuration = configuration
    (accessibilityLabel, accessibilityIdentifier) = (name, name.lowercased())
    paint()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func show(_ name: String, _ symbol: String) {
    configuration?.image = Self.sign(symbol)
    accessibilityLabel = name
  }

  /// Undocumented: some signs are for Apple's own apps only.
  private static func sign(_ name: String) -> UIImage? {
    let all = Selector(("_systemImageNamed:"))
    if let sign = UIImage(systemName: name) { return sign }
    let sign = UIImage.responds(to: all) ? UIImage.perform(all, with: name)?.takeUnretainedValue() as? UIImage : nil
    return sign ?? UIImage(systemName: "face.smiling")
  }

  override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { paint() } } }

  private func paint() {
    configuration?.background.backgroundColor = isHighlighted ? .pressedKey : .key
    configuration?.background.cornerRadius = look.radius
    // Without a scale, a button draws them larger than Apple's keys.
    configuration?.preferredSymbolConfigurationForImage = .init(pointSize: look.symbol, weight: .regular, scale: .medium)
  }
}
