import CoreGraphics

/// What an effect draws with. iOS does not let a keyboard color the panel behind its keys, so there are only two sets: the
/// blue, cyan, indigo, purple, pink and orange of iOS 27 for its dark look, and those for its light one. They follow each
/// other around the color wheel, so no mixture of neighbors turns gray or brown.
public struct EffectColors: Sendable {
  private static let steps = 32

  /// Where layers overlap, they add light, as in Yat Yat.
  public static let dark = EffectColors([0x0091FF, 0x3CD3FE, 0x6D7CFF, 0xDB34F2, 0xFF375F, 0xFF9230], blend: .plusLighter)
  /// On a light ground, Yat Yat multiplies its colors, but these are strong and would turn black. The cyan and the orange
  /// are a little darker than those of iOS, which are pale on the light panel.
  public static let light = EffectColors([0x0088FF, 0x00A9D6, 0x6155F5, 0xCB30E0, 0xFF2D55, 0xFF7A14], blend: .normal)

  /// Made once, and not for every picture.
  private let ramp: [CGColor]
  /// Around the pen of the trace.
  let glow: CGColor
  let blend: CGBlendMode

  init(_ stops: [Int], blend: CGBlendMode) {
    let stops = stops.map { RGB($0) }
    ramp = (0..<Self.steps).map { step in
      let place = Double(step) / Double(Self.steps - 1) * Double(stops.count - 1)
      let stop = min(stops.count - 2, Int(place))
      return stops[stop].mixed(with: stops[stop + 1], place - Double(stop)).cgColor
    }
    glow = ramp[0].copy(alpha: 0.8)!
    self.blend = blend
  }

  /// The color at a place between 0 and 1.
  subscript(_ place: Double) -> CGColor { ramp[Int((place.clamped * Double(Self.steps - 1)).rounded())] }
}

/// Red, green and blue in sRGB, from 0 to 1.
private struct RGB {
  var red, green, blue: Double

  init(_ hex: Int) {
    func part(_ shift: Int) -> Double { Double(hex >> shift & 0xFF) / 255 }
    (red, green, blue) = (part(16), part(8), part(0))
  }

  func mixed(with other: RGB, _ t: Double) -> RGB {
    var copy = self
    (copy.red, copy.green, copy.blue) = (mix(red, other.red, t), mix(green, other.green, t), mix(blue, other.blue, t))
    return copy
  }

  var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}
