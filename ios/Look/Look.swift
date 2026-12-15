import UIKit
import YatCore
import YatEffects

/// How the keyboard looks: what the operator has chosen in the app, and the sizes that follow from it, in points. The keys
/// follow those of Apple's keyboard, and the words follow the text size of iOS.
///
/// All colors are those of iOS, for its light and its dark look. iOS does not let a keyboard color the panel behind its
/// keys, and keys in a color of their own would be spots on it. The effect has the strong ones, see `EffectColors`.
struct Look: Equatable {
  var size = Settings.Size.system
  var layout = Settings.Layout.all
  var effect = EffectKind.ribbon
  let apple: AppleKeys
  /// How large iOS writes the text of an app.
  private let letters: CGFloat

  init(_ choices: Settings.Values = .init(), on screen: AppleKeys.Screen = .upright, row: CGFloat? = nil, letters: CGFloat = 17) {
    (size, layout) = (choices.size, choices.layout)
    effect = choices.effectKind
    apple = AppleKeys(on: screen, row: row)
    self.letters = letters
  }

  /// With the sizes that iOS has at the moment.
  init(_ choices: Settings.Values, on screen: AppleKeys.Screen, for traits: UITraitCollection) {
    let letters = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
    self.init(choices, on: screen, row: AppleKeys.row(on: screen), letters: letters)
  }

  private var scale: CGFloat {
    switch size {
    case .smaller: 0.88
    case .system: 1
    case .larger: 1.2
    }
  }

  var isLow: Bool { apple.isLow }
  /// Too low for two lines, so what is said on them stands side by side. They are so wide that there is room for it.
  var hasLowKeys: Bool { apple.height < 40 }
  /// The height of the keys. While somebody speaks, the line with the effect has the same.
  var height: CGFloat { (apple.height * scale).rounded() }
  var radius: CGFloat { apple.radius * scale }
  /// The signs on the small keys.
  var symbol: CGFloat { apple.symbol * scale }
  /// The letters of "Dictate".
  var title: CGFloat { 17 * scale }
  /// The words while somebody speaks. Two lines of them have to fit above the keys, or beside the effect.
  var text: CGFloat { min(isLow ? height / 2.7 : 26, letters * scale) }
  /// A single line in their place, without a preview.
  var notice: CGFloat { min(isLow ? height / 1.6 : 26, letters * scale) }
  /// The time, the red dot and the effect.
  var time: CGFloat { 16 * scale }
  var dot: CGFloat { 11 * scale }
  var effectHeight: CGFloat { height * 0.8 }
  /// Four lines of emoji and their categories, about as high as Apple's keyboard. On its side, an iPhone has room for two.
  var emojiHeight: CGFloat { isLow ? 130 : (222 * scale).rounded() }
}

extension UIColor {
  /// Apple's keys on the panel of iOS 27, measured in pictures: 255 on 227 in the light look, 68 on 32 in the dark one.
  static let key = UIColor { $0.userInterfaceStyle == .dark ? .white.withAlphaComponent(0.16) : .white }
  static let pressedKey = UIColor { .white.withAlphaComponent($0.userInterfaceStyle == .dark ? 0.08 : 0.5) }
}

extension Settings.Values {
  /// An unknown name, for example of a newer version, means the first effect.
  var effectKind: EffectKind { EffectKind(rawValue: effect) ?? .ribbon }
}
