import UIKit

/// How the keys look. The panel around them belongs to iOS, which does not let a keyboard color it.
struct Theme: Identifiable, Equatable, Sendable {
  /// What moves while somebody speaks.
  enum Style { case bars, segments, glyphs }

  let id: String
  let name: String
  /// Globe, delete, return and the other small keys.
  var key, symbol: UIColor
  /// The wide key, as long as it waits for a tap.
  var dictate, dictateText: UIColor
  /// The wide key while it listens.
  var listening: UIColor
  /// The sound, from the middle outwards.
  var sound: [UIColor]
  /// A glyph that has just changed.
  var flash = UIColor.white
  /// A thin line around all keys.
  var edge = UIColor.clear
  var style = Style.bars
  var font = UIFontDescriptor.SystemDesign.default

  static let all = [standard, matrix, paper, midnight, blossom, amber]

  /// The one with this ID, or the standard.
  static func named(_ id: String?) -> Theme { all.first { $0.id == id } ?? standard }

  static let standard = Theme(
    id: "standard", name: "Standard",
    key: grey, symbol: .label, dictate: .systemBlue, dictateText: .white,
    listening: grey, sound: [.systemBlue])

  private static let grey = UIColor { $0.userInterfaceStyle == .dark ? .white.withAlphaComponent(0.16) : .white }

  static let matrix = Theme(
    id: "matrix", name: "Matrix",
    key: UIColor(0x04190A), symbol: UIColor(0x00FF41), dictate: UIColor(0x04190A), dictateText: UIColor(0x00FF41),
    listening: UIColor(0x001B07), sound: [UIColor(0x00FF41), UIColor(0x00C234)],
    flash: UIColor(0xD6FFE0), edge: UIColor(0x008F11), style: .glyphs, font: .monospaced)

  static let paper = Theme(
    id: "paper", name: "Paper",
    key: UIColor(0xFFFDF8, dark: 0x4A4843), symbol: UIColor(0x1C1B19, dark: 0xF6F1E6),
    dictate: UIColor(0x1C1B19, dark: 0xF6F1E6), dictateText: UIColor(0xFFFDF8, dark: 0x1C1B19),
    listening: UIColor(0x1C1B19, dark: 0xF6F1E6),
    sound: [UIColor(0xFF8A70, dark: 0xA3271C)], font: .serif)

  static let midnight = Theme(
    id: "midnight", name: "Midnight",
    key: UIColor(0xFFFFFF, dark: 0x3A4A86), symbol: UIColor(0x1B2A5C, dark: 0xEAF0FF),
    dictate: UIColor(0x1B2A5C, dark: 0x3F52B5), dictateText: UIColor(0xFFFFFF),
    listening: UIColor(0x1B2A5C, dark: 0x0E1533),
    sound: [UIColor(0x7FE3FF), UIColor(0x8ED4FF), UIColor(0x9CC4FF), UIColor(0xAAB5FF), UIColor(0xB9A6FF)])

  static let blossom = Theme(
    id: "blossom", name: "Blossom",
    key: UIColor(0xFFEAF0, dark: 0x6B3D4D), symbol: UIColor(0x7A1F3D, dark: 0xFFDCE6),
    dictate: UIColor(0xA62B57, dark: 0xF4A6BF), dictateText: UIColor(0xFFFFFF, dark: 0x3A1020),
    listening: UIColor(0xA62B57, dark: 0xF4A6BF),
    sound: [UIColor(0xFFFFFF, dark: 0x3A1020)], font: .rounded)

  static let amber = Theme(
    id: "amber", name: "Amber",
    key: UIColor(0x2A1900), symbol: UIColor(0xFFB000), dictate: UIColor(0x2A1900), dictateText: UIColor(0xFFB000),
    listening: UIColor(0x1C1000), sound: [UIColor(0xFFD77A), UIColor(0xFFB000), UIColor(0xFF6A00)],
    edge: UIColor(0x9A6A00), style: .segments, font: .monospaced)
}

extension UIColor {
  /// Red, green and blue as on the web, and other ones for the dark mode.
  fileprivate convenience init(_ light: Int, dark: Int? = nil) {
    self.init { traits in
      let color = traits.userInterfaceStyle == .dark ? dark ?? light : light
      func part(_ shift: Int) -> Double { Double(color >> shift & 0xFF) / 255 }
      return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
    }
  }
}
