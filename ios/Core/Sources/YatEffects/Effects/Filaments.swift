import CoreGraphics
import Foundation

/// Hair-fine threads. They gather into knots that travel along with the voice, then comb back out.
struct Filaments: Effect {
  private var smooth = 0.0

  init(size: CGSize) {}

  mutating func advance(_ frame: Frame) { smooth = mix(smooth, frame.level, frame.follow(0.1)) }

  func draw(_ frame: Frame, in context: CGContext) {
    let height = frame.height, time = frame.isCalm ? 1 : frame.time
    let threads = max(14, Int(height / 1.6))
    let drift = sin(time * 0.4) * 2
    let columns = stride(from: 0, through: frame.width, by: 3).map { x in
      let swell = 0.5 + 0.5 * sin(x * 0.04 - time * 1.6 + drift)
      return (x: x, pinch: (0.25 + 0.72 * smooth) * swell * swell)
    }
    guard let sheet = ThreadSheet(size: frame.size, like: context) else { return }
    for thread in 0..<threads {
      let place = Double(thread) / Double(threads - 1)
      let home = 1.5 + place * (height - 3)
      let gathered = height / 2 + (place - 0.5) * height * 0.12
      let heights = columns.map { x, pinch in
        let ripple = sin(x * 0.07 + time * 2.2 + Double(thread) * 0.6) * (0.4 + smooth * 3.2)
        return mix(home, gathered, pinch) + ripple * (1 - pinch)
      }
      sheet.draw(heights, every: 3, width: 0.8, color: frame.colors[place], alpha: 0.9)
    }
    sheet.show(in: context, size: frame.size)
  }
}

/// Draws long threads from the left to the right, pixel column by pixel column. Core Graphics needs many times as long
/// for the same picture, because it treats each thread as a shape with an area.
private struct ThreadSheet {
  private let context: CGContext
  /// Red is the lowest byte, then green, blue and opacity.
  private let pixels: UnsafeMutablePointer<UInt32>
  private let scale: Double, perRow: Int

  init?(size: CGSize, like other: CGContext) {
    scale = abs(other.userSpaceToDeviceSpaceTransform.a)
    guard
      let context = CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let data = context.data
    else { return nil }
    self.context = context
    perRow = context.bytesPerRow / 4
    pixels = data.bindMemory(to: UInt32.self, capacity: perRow * context.height)
  }

  /// - Parameter heights: where the thread is at every `step` points, counted from the top.
  func draw(_ heights: [Double], every step: Double, width: Double, color: CGColor, alpha: Double) {
    let parts = (color.components ?? []).map { UInt32(($0 * 255).rounded()) }
    guard parts.count == 4 else { return }
    // Two channels at a time, each with 8 bits of room above it.
    let redBlue = parts[0] | parts[2] << 16, greenAlpha = parts[1] | 255 << 16, mask: UInt32 = 0xFF00FF
    let opacity = Float(alpha) * 256, rows = Float(context.height)
    for (number, (from, to)) in zip(heights, heights.dropFirst()).enumerated() {
      let left = Int(Double(number) * step * scale), right = min(context.width, Int(Double(number + 1) * step * scale))
      let rise = Float((to - from) / step), half = Float(width * scale) / 2 * (1 + rise * rise).squareRoot()
      for column in left..<max(left, right) {
        let middle = Float(from * scale) + (Float(column - left) + 0.5) * rise
        let top = max(0, middle - half), bottom = min(rows, middle + half)
        for row in Int(top)..<max(Int(top), Int(bottom.rounded(.up))) {
          let ink = UInt32(opacity * (min(bottom, Float(row + 1)) - max(top, Float(row)))), rest = 256 - ink
          let pixel = pixels + (row * perRow + column), old = pixel.pointee
          pixel.pointee =
            (redBlue * ink + (old & mask) * rest) >> 8 & mask
            | (greenAlpha * ink + (old >> 8 & mask) * rest) & ~mask
        }
      }
    }
  }

  func show(in other: CGContext, size: CGSize) {
    guard let image = context.makeImage() else { return }
    other.translateBy(x: 0, y: size.height)
    other.scaleBy(x: 1, y: -1)
    other.interpolationQuality = .none
    other.draw(image, in: CGRect(origin: .zero, size: size))
  }
}
