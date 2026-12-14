import CoreGraphics
import Foundation

/// Drifting points that link up into a web where they come close. The voice speeds them up and lengthens their reach.
struct Constellation: Effect {
  /// Places from 0 to 1 across and down.
  private struct Star { var x, y, dx, dy: Double }

  private static let count = 30, inset = 3.0
  private var stars: [Star] = []
  private var smooth = 0.0

  init(size: CGSize) {
    var dice = Dice(seed: 0xC0457E)
    for _ in 0..<Self.count {
      let heading = dice.roll() * .pi * 2
      stars.append(Star(x: dice.roll(), y: dice.roll(), dx: cos(heading) * 0.12, dy: sin(heading) * 0.3))
    }
  }

  mutating func advance(_ frame: Frame) {
    smooth = mix(smooth, frame.level, frame.follow(0.1))
    let way = frame.isCalm ? 0 : frame.step * (0.25 + smooth * 2.6)
    for i in stars.indices {
      (stars[i].x, stars[i].dx) = Self.bounce(stars[i].x + stars[i].dx * way, stars[i].dx)
      (stars[i].y, stars[i].dy) = Self.bounce(stars[i].y + stars[i].dy * way, stars[i].dy)
    }
  }

  private static func bounce(_ place: Double, _ speed: Double) -> (Double, Double) {
    (place.clamped, place < 0 || place > 1 ? -speed : speed)
  }

  func draw(_ frame: Frame, in context: CGContext) {
    let height = max(1, frame.height - Self.inset * 2), reach = 20 + smooth * 40
    let places = stars.map { CGPoint(x: $0.x * frame.width, y: Self.inset + $0.y * height) }
    context.setLineWidth(0.9)
    for (i, a) in places.enumerated() {
      for (j, b) in places.enumerated().dropFirst(i + 1) {
        let distance = hypot(a.x - b.x, a.y - b.y)
        guard distance < reach else { continue }
        context.setStrokeColor(frame.colors[Double(i + j) / Double(2 * Self.count)])
        context.setAlpha((1 - distance / reach) * 0.75)
        context.stroke([a, b])
      }
    }
    context.setAlpha(1)
    for (i, place) in places.enumerated() {
      context.setFillColor(frame.colors[Double(i) / Double(Self.count - 1)])
      context.fillCircle(place.x, place.y, radius: 1.1 + smooth * 1.5)
    }
  }
}
