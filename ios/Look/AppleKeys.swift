import UIKit
import YatCore

/// The keys of Apple's own keyboard on this screen, in points. Ours look the same and stand where its last row stands, so
/// that nothing jumps when somebody goes from one keyboard to the other.
///
/// All numbers were measured in pictures of iOS 27.2: of an iPhone 18 Pro, an 18 Pro Max, an Air and a Duo, in every way to
/// hold them. Larger letters and bold text do not change Apple's keys, so they do not change ours.
struct AppleKeys: Equatable {
  /// The ways to hold an iPhone. The Duo has a small screen outside and a large one inside.
  enum Screen: CaseIterable { case upright, side, duo, duoSide, openDuo, openDuoUpright }

  let screen: Screen
  /// From one row to the next.
  let row: CGFloat
  let height: CGFloat
  /// Between two keys.
  let gap: CGFloat
  let radius: CGFloat
  /// The signs on them.
  let symbol: CGFloat
  /// From the side of our keyboard to its first key. Beside the keyboard itself, iOS leaves room on all but an upright iPhone.
  let margin: CGFloat
  /// From the last row to the lower end of our keyboard.
  let below: CGFloat
  /// A small key of the last row, like the one for the emoji, on the Duo.
  private let small: CGFloat?

  /// `row` is what iOS says, if somebody has asked it.
  init(on screen: Screen, row: CGFloat? = nil) {
    let usual: CGFloat, between: CGFloat, lowest: CGFloat
    (usual, between, gap, radius, symbol, margin, lowest, small) = switch screen {
    //                    row  between gap radius signs margin below small
    case .upright:        (54,     11,  6,  7.75,    19,   6.5,    0, nil)
    case .side:           (40,      8,  6,  7.75,    18,     4,    2, nil)
    case .duo:            (56,     11,  6,   9.5,    20,     0,    7, 39.8)
    case .duoSide:        (42.3,    9,  7,   9.5,    20,     5,    4, 45.6)
    case .openDuo:        (51.7,   13, 10,  11.9,    20,    10,    4, 63.7)
    case .openDuoUpright: (59.7,   14,  9,  11.9,    20,    11,    3, 51)
    }
    self.screen = screen
    self.row = row ?? usual
    height = self.row - between
    // The lower keys of the smaller iPhones stand a little deeper than ours can.
    below = screen == .upright && self.row > 55 ? 7 : lowest
  }

  var isLow: Bool { screen == .side || screen == .duoSide }
  /// There, iOS draws no globe below a keyboard, and the last row has room for one more key.
  var isDuo: Bool { screen != .upright && screen != .side }

  /// How wide a small key of the last row is. The other iPhones are not equally wide, and ten letters fill a row there.
  func width(in room: CGFloat) -> CGFloat { small ?? (room + gap) / 10 * (isLow ? 1 : 1.25) - gap }

  /// Where a finger means the keys in `row`, although it is beside or below them.
  func area(around row: CGRect) -> CGRect {
    row.inset(by: UIEdgeInsets(top: -gap / 2, left: -margin, bottom: -max(gap / 2, below), right: -margin))
  }

  /// iOS knows how high a row is, for every iPhone, and for the larger display that can be chosen in its settings. This is
  /// undocumented, and it takes half a millisecond, so nobody should ask while something moves.
  static func row(on screen: Screen) -> CGFloat? {
    let name = Selector(("defaultSizeForInterfaceOrientation:"))
    guard let keyboard = NSClassFromString("UIKeyboardImpl"), let method = class_getClassMethod(keyboard, name) else { return nil }
    typealias Size = @convention(c) (AnyClass, Selector, Int) -> CGSize
    let side: UIInterfaceOrientation = [.side, .duoSide, .openDuo].contains(screen) ? .landscapeRight : .portrait
    return row(in: unsafeBitCast(method_getImplementation(method), to: Size.self)(keyboard, name, side.rawValue).height, on: screen)
  }

  /// `height` is that of four rows. In an app, iOS adds the 17 points above and below them while a keyboard is open, and one
  /// that cannot be turned is told the height of upright keys for an iPhone on its side. Such an answer does not count.
  static func row(in height: CGFloat, on screen: Screen) -> CGFloat? {
    [height / 4, (height - 17) / 4].first { abs($0 - AppleKeys(on: screen).row) < 3.5 }
  }
}

extension AppleKeys.Screen {
  /// iOS calls the height compact when the screen is low.
  init(size: CGSize, traits: UITraitCollection) { self.init(size: size, isLow: traits.verticalSizeClass == .compact) }

  /// `size` is that of the whole screen. The size classes do not tell the two ways to hold the open Duo apart.
  init(size: CGSize, isLow: Bool, isDuo: Bool = Device.isDuo) {
    let isOpen = min(size.width, size.height) > 600
    self = switch (isDuo, isLow) {
    case (false, _): isLow ? .side : .upright
    case (true, true): .duoSide
    case (true, false): !isOpen ? .duo : size.width > size.height ? .openDuo : .openDuoUpright
    }
  }
}

extension UIView {
  /// The nearest place where a key has a sharp edge.
  func pixel(_ points: CGFloat) -> CGFloat {
    let scale = max(1, traitCollection.displayScale)
    return (points * scale).rounded() / scale
  }
}
