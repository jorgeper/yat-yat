import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import YatEffects

/// The pictures in the folder Original were drawn by Yat Yat's own code in Chromium: 182 x 38 points with 2 pixels each,
/// after 75 frames with the levels in levels.json. The port has to look the same, not only similar.
///
/// One after the other: when several tests draw at the same time, Core Graphics now and then leaves something out.
@Suite(.serialized) struct PictureTests {
  private var size = CGSize(width: 182, height: 38)
  private let scale = 2
  private let originals = Bundle.module.url(forResource: "Original", withExtension: nil)!

  /// The edges of the fine filaments are smoothed differently, and nobody can see that.
  @Test(arguments: EffectKind.allCases)
  func looksLikeTheOriginal(effect: EffectKind) throws {
    let picture = try draw(try engine(effect).draw)
    let difference = try difference(picture, "midnight-\(effect.rawValue)")
    #expect(difference < (effect == .filaments ? 5 : 2), "\(difference)")
  }

  /// On the panel of iOS, whose colors were measured in pictures. 3 is what a sign needs that somebody has to understand.
  /// Nobody has to understand these, and 2 is enough to see them well. The sizes are the smallest, the usual and the largest one
  /// of the keyboard.
  @Test(arguments: [CGSize(width: 110, height: 34), CGSize(width: 250, height: 40), CGSize(width: 340, height: 48)], EffectKind.allCases)
  mutating func canBeSeenOnThePanel(size: CGSize, effect: EffectKind) throws {
    self.size = size
    for isDark in [true, false] { try canBeSeen(effect, isDark) }
  }

  private func canBeSeen(_ effect: EffectKind, _ isDark: Bool) throws {
    let picture = try bytes(try draw(try engine(effect, isDark ? .dark : .light).draw))
    let pixels = stride(from: 0, to: picture.count, by: 4).filter { picture[$0 + 3] > 200 }.map { at in
      (0..<3).map { Double(picture[at + $0]) }
    }
    #expect(pixels.count > 100, "hardly anything is drawn")
    let panel = brightness([Double](repeating: isDark ? 32 : 227, count: 3))
    let contrasts = pixels.map(brightness).map { (max($0, panel) + 0.05) / (min($0, panel) + 0.05) }.sorted()
    #expect(contrasts[contrasts.count / 2] > 2, "\(contrasts[contrasts.count / 2]), dark: \(isDark)")
  }

  /// As the Web Content Accessibility Guidelines define it.
  private func brightness(_ color: [Double]) -> Double {
    let linear = color.map { $0 / 255 }.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }

  /// Otherwise this file shows nothing.
  @Test func anotherEffectIsFarAway() throws {
    let picture = try draw(try engine(.mesh).draw)
    #expect(try difference(picture, "midnight-ribbon") > 10)
  }

  private func engine(_ effect: EffectKind, _ colors: EffectColors = .midnight) throws -> EffectEngine {
    let levels = try JSONDecoder().decode([Double].self, from: Data(contentsOf: originals.appending(path: "levels.json")))
    var engine = EffectEngine(effect, colors: colors, size: size)
    for frame in 0...75 {
      if frame % 2 == 0 { engine.hear(levels[frame / 2]) }
      _ = engine.advance(to: Double(frame) / 60)
    }
    return engine
  }

  /// As UIKit draws: in points, with y pointing down.
  private func draw(_ paint: (CGContext) -> Void) throws -> CGImage {
    let context = try #require(context())
    context.translateBy(x: 0, y: size.height * Double(scale))
    context.scaleBy(x: Double(scale), y: -Double(scale))
    paint(context)
    return try #require(context.makeImage())
  }

  private func context() -> CGContext? {
    CGContext(
      data: nil, width: Int(size.width) * scale, height: Int(size.height) * scale, bitsPerComponent: 8,
      bytesPerRow: Int(size.width) * scale * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }

  /// On average over all pixels and colors, from 0 to 255. Where nothing is drawn, both are empty.
  private func difference(_ picture: CGImage, _ name: String) throws -> Double {
    let file = originals.appending(path: "\(name).png")
    let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
    let original = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let (one, other) = (try bytes(picture), try bytes(original))
    #expect(one.contains { $0 > 100 }, "nothing is drawn")
    return zip(one, other).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(one.count)
  }

  private func bytes(_ image: CGImage) throws -> [UInt8] {
    let context = try #require(context())
    try #require(image.width == context.width && image.height == context.height)
    context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
    return Array(UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * context.height))
  }
}

/// Yat Yat's standard colors, in which the original pictures were drawn.
extension EffectColors {
  static let midnight = EffectColors([0x7AA8FF, 0x7FD6FF, 0xA4D873, 0xE6B673, 0xB99CFF, 0xFF7D95], blend: .plusLighter)
}
