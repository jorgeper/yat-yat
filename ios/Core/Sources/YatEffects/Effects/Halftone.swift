import CoreGraphics
import Foundation

/// A grid of dots as in print. They swell where the sound is, and the sound runs through like on an LED sign.
struct Halftone: Effect {
  private static let cell = 6.0

  init(size: CGSize) {}

  mutating func advance(_ frame: Frame) {}

  func draw(_ frame: Frame, in context: CGContext) {
    let cell = Self.cell
    let columns = max(1, Int(frame.width / cell)), rows = max(1, Int(frame.height / cell))
    let left = (frame.width - Double(columns - 1) * cell) / 2, top = (frame.height - Double(rows - 1) * cell) / 2
    let middle = Double(rows - 1) / 2
    for column in 0..<columns {
      // The newest level is on the right.
      let index = frame.levels.count - columns + column
      let shimmer = frame.isCalm ? 0 : sin(frame.time * 3 - Double(column) * 0.45) * 0.07
      let level = (index >= 0 ? frame.levels[index] : 0) + shimmer
      context.setFillColor(frame.colors[columns > 1 ? Double(column) / Double(columns - 1) : 0])
      for row in 0..<rows {
        let offCenter = middle > 0 ? abs(Double(row) - middle) / middle : 0
        let light = (level * 1.7 - offCenter * 0.85).clamped
        context.setAlpha(0.22 + light * 0.78)
        context.fillCircle(left + Double(column) * cell, top + Double(row) * cell, radius: 0.55 + light * 2.1)
      }
    }
  }
}
