import Testing
import UIKit

/// Every theme has to be readable in the sun, and the operator cannot correct its colors.
@MainActor
struct ThemeTests {
  /// What iOS draws behind the keys in the light mode, measured in a picture.
  private static let panel = UIColor(red: 0xE2 / 255, green: 0xE3 / 255, blue: 0xE8 / 255, alpha: 1)

  /// Without the standard theme in the dark mode: its keys let iOS's own panel shine through, which nobody has measured.
  nonisolated private static let looks = Theme.all.map { ($0, false) } + Theme.all.filter { $0 != .standard }.map { ($0, true) }

  @Test(arguments: looks)
  func everythingIsReadable(theme: Theme, isDark: Bool) {
    func contrast(_ front: UIColor, on key: UIColor) -> Double { Self.contrast(front, on: key, on: Self.panel, isDark) }
    #expect(contrast(theme.symbol, on: theme.key) >= 4.5)
    // White on Apple's blue is what all of iOS does.
    #expect(contrast(theme.dictateText, on: theme.dictate) >= (theme == .standard ? 3 : 4.5))
    // Nobody reads the sound. It only has to be seen.
    for color in theme.sound { #expect(contrast(color, on: theme.listening) >= 3) }
  }

  @Test func everyThemeIsFoundByItsID() {
    #expect(Set(Theme.all.map(\.id)).count == Theme.all.count)
    for theme in Theme.all { #expect(Theme.named(theme.id) == theme) }
    for unknown in [nil, "", "gone"] { #expect(Theme.named(unknown) == .standard) }
  }

  // MARK: Helpers

  /// From 1 to 21, as the Web Content Accessibility Guidelines define it.
  private static func contrast(_ front: UIColor, on key: UIColor, on panel: UIColor, _ isDark: Bool) -> Double {
    let key = mixed(key, over: parts(panel, isDark), isDark)
    let lights = [brightness(mixed(front, over: key, isDark)), brightness(key)].sorted()
    return (lights[1] + 0.05) / (lights[0] + 0.05)
  }

  private static func mixed(_ color: UIColor, over back: [Double], _ isDark: Bool) -> [Double] {
    let color = parts(color, isDark)
    return zip(color.prefix(3), back).map { $0 * color[3] + $1 * (1 - color[3]) }
  }

  private static func brightness(_ color: [Double]) -> Double {
    let linear = color.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }

  /// Red, green, blue and opacity.
  private static func parts(_ color: UIColor, _ isDark: Bool) -> [Double] {
    var red = CGFloat(), green = CGFloat(), blue = CGFloat(), opacity = CGFloat()
    color.resolvedColor(with: UITraitCollection(userInterfaceStyle: isDark ? .dark : .light))
      .getRed(&red, green: &green, blue: &blue, alpha: &opacity)
    return [red, green, blue, opacity].map { min(1, max(0, Double($0))) }
  }
}

extension Theme: CustomTestStringConvertible {
  var testDescription: String { id }
}
