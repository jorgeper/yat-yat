import CoreGraphics
import Foundation

/// The pen of a seismograph. The voice is one fine line that runs away to the left and fades.
struct Trace: Effect {
  private static let rate = 90.0, spacing = 1.4, bands = 6, inset = 8.0
  /// Oldest first, as many as fit into the width.
  private var samples: [Double] = []
  private var pending = 0.0, phase = 0.0
  private let room: Int

  init(size: CGSize) { room = max(2, Int(((size.width - Self.inset - 2) / Self.spacing).rounded(.up))) }

  mutating func advance(_ frame: Frame) {
    pending += frame.step
    while pending > 1 / Self.rate {
      pending -= 1 / Self.rate
      phase += (18 + frame.level * 26) / Self.rate
      samples.append(frame.level * sin(phase) * (0.75 + 0.25 * sin(phase * 0.37)))
    }
    samples.removeFirst(max(0, samples.count - room))
  }

  func draw(_ frame: Frame, in context: CGContext) {
    let middle = frame.height / 2, pen = frame.width - Self.inset
    context.setAlpha(0.22)
    context.setFillColor(frame.colors[0])
    context.fill(stride(from: 4, to: pen, by: 8).map { CGRect(x: $0, y: middle - 0.5, width: 3, height: 1) })

    let points = samples.enumerated().map { number, sample in
      CGPoint(x: pen - Double(samples.count - 1 - number) * Self.spacing, y: middle - sample * frame.height * 0.46)
    }
    context.setLineWidth(1.6)
    context.setLineJoin(.round)
    context.setLineCap(.round)
    let length = max(1, (points.count + Self.bands - 1) / Self.bands)
    for (band, from) in stride(from: 0, to: points.count, by: length).enumerated() {
      let place = Double(band + 1) / Double(Self.bands)
      context.setAlpha(place * place)
      context.setStrokeColor(frame.colors[place])
      context.stroke(Array(points[from...min(points.count - 1, from + length)]))
    }

    let tip = points.last ?? CGPoint(x: pen, y: middle)
    context.setAlpha(1)
    Glow.draw(frame.colors.glow, at: tip, in: context)
    context.setFillColor(frame.colors[1])
    context.fillCircle(tip.x, tip.y, radius: 2.4)
  }
}

/// The shadow of the pen. The original asks the canvas for a blur of 6 pixels, which are 3 points on a Mac.
/// A gradient with the same course looks alike at every scale. A shadow counts in pixels, not in points.
enum Glow {
  /// What is left of a disc with a radius of 2.4 points after a Gaussian blur of 1.5 points, for each point outwards.
  private static let course = [0.721, 0.645, 0.454, 0.242, 0.093, 0.025, 0.005, 0]

  static func draw(_ color: CGColor, at center: CGPoint, in context: CGContext) {
    let colors = course.map { color.copy(alpha: color.alpha * $0)! } as CFArray
    guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil)
    else { return }
    context.drawRadialGradient(
      gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: Double(course.count - 1), options: [])
  }
}
