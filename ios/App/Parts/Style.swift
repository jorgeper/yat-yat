import SwiftUI

/// The colors that are not Apple's. The accent is Yat Yat's.
extension Color {
  static let page = Color(0xFCFCFC, dark: 0x000000)
  static let card = Color(0xFFFFFF, dark: 0x212121)
  /// The thin line around a card.
  static let outline = Color(0xE6E6E8, dark: 0x424242, contrast: (0x8E8E93, 0x8E8E93))
  static let heading = Color(0x5D5D5D, dark: 0xAFAFAF, contrast: (0x3A3A3C, 0xD1D1D6))
  /// For small texts. Apple's own gray is too pale for them on a light page.
  static let muted = Color(0x6A6A6F, dark: 0x98989E, contrast: (0x48484A, 0xC2C2C8))
  /// For what can be tapped.
  static let accent = Color(0x5560E8, dark: 0x7C86FF, contrast: (0x3A44C0, 0xAEB5FF))
  /// The same for what lies behind white words.
  static let filled = Color(0x5560E8, dark: 0x5560E8, contrast: (0x3A44C0, 0x3A44C0))
  /// For what deletes, and for what has gone wrong.
  static let danger = Color(0xD70015, dark: 0xFF453A, contrast: (0xA8000F, 0xFF8A80))

  /// Each as #rrggbb. `contrast`: instead of them, when "Increase Contrast" is on in iOS.
  private init(_ light: Int, dark: Int, contrast: (light: Int, dark: Int)? = nil) {
    self.init(uiColor: UIColor { traits in
      let colors = traits.accessibilityContrast == .high ? contrast ?? (light, dark) : (light, dark)
      let color = traits.userInterfaceStyle == .dark ? colors.1 : colors.0
      func part(_ shift: Int) -> Double { Double(color >> shift & 0xFF) / 255 }
      return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
    })
  }
}
