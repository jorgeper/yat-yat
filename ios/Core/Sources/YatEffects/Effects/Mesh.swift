import CoreGraphics
import Foundation

/// A net seen at an angle, like a landscape. Each sound sends a ripple from the front edge across it.
struct Mesh: Effect {
  private static let rows = 7, columns = 44, ribEvery = 4

  init(size: CGSize) {}

  mutating func advance(_ frame: Frame) {}

  func draw(_ frame: Frame, in context: CGContext) {
    let height = frame.height
    let net = (0..<Self.rows).map { row in
      let depth = Double(row) / Double(Self.rows - 1)
      let scale = 1 - 0.42 * depth
      let ground = height * (0.93 - 0.66 * pow(depth, 0.85))
      return (0...Self.columns).map { column in
        let place = Double(column) / Double(Self.columns) - 0.5
        let distance = hypot(place * 2, depth * 0.9)
        let index = frame.levels.count - 1 - Int((distance * 34).rounded())
        let level = index >= 0 ? frame.levels[index] : 0
        return CGPoint(
          x: frame.width / 2 + place * frame.width * 1.04 * scale,
          y: ground - level * height * 0.46 * scale * max(0, 1 - distance * 0.55))
      }
    }

    context.setBlendMode(frame.colors.blend)
    context.setLineJoin(.round)
    for (row, points) in net.enumerated().reversed() {
      let depth = Double(row) / Double(Self.rows - 1)
      context.setStrokeColor(frame.colors[depth])
      context.setAlpha(1 - depth * 0.55)
      context.setLineWidth(1.2 - depth * 0.5)
      context.stroke(points)
    }
    context.setLineWidth(0.6)
    context.setAlpha(0.4)
    for column in stride(from: 0, through: Self.columns, by: Self.ribEvery) {
      context.setStrokeColor(frame.colors[Double(column) / Double(Self.columns)])
      context.stroke(net.map { $0[column] })
    }
  }
}
