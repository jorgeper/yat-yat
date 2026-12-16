import CoreGraphics
import Foundation

/// Four translucent ribbons of silk that twist through each other and swell with the voice.
struct Ribbon: Effect {
  private static let layers = 4
  private var smooth = 0.0

  init(size: CGSize) {}

  mutating func advance(_ frame: Frame) { smooth = mix(smooth, frame.level, frame.follow(0.12)) }

  func draw(_ frame: Frame, in context: CGContext) {
    let width = frame.width, middle = frame.height / 2, time = frame.isCalm ? 0 : frame.time
    context.setBlendMode(frame.colors.blend)
    context.setAlpha(0.6)
    for layer in 0..<Self.layers {
      let number = Double(layer)
      let swing = (0.1 + smooth * 0.95) * middle * (1 - number * 0.14)
      let waves = (1.2 + number * 0.55) * .pi * 2 / width
      let phase = time * (1.1 + number * 0.5) * (layer % 2 == 0 ? 2 : -2) + number * 1.7
      let heights = stride(from: 0, through: width, by: 3).map { x in
        let envelope = sin(.pi * x / width)
        return CGPoint(x: x, y: sin(x * waves + phase) * swing * envelope * envelope)
      }
      context.addLines(
        between: heights.map { CGPoint(x: $0.x, y: middle - $0.y) }
          + heights.reversed().map { CGPoint(x: $0.x, y: middle + $0.y * 0.4) })
      context.setFillColor(frame.colors[number / Double(Self.layers - 1)])
      context.fillPath()
    }
  }
}
