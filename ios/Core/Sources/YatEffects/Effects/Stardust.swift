import CoreGraphics
import Foundation

/// Glowing motes that drift across. Speech turns the drift into a rush, and the brightest ones flare.
struct Stardust: Effect {
  private struct Mote {
    var x, y: Double
    let depth, phase: Double
    var speed = CGVector.zero
  }

  private static let count = 90
  private var motes: [Mote] = []
  private var dice = Dice(seed: 0x57A2D)
  private var smooth = 0.0

  init(size: CGSize) {
    for _ in 0..<Self.count {
      motes.append(
        Mote(
          x: dice.roll() * size.width, y: 2 + dice.roll() * max(1, size.height - 4),
          depth: dice.roll(), phase: dice.roll() * .pi * 2))
    }
  }

  mutating func advance(_ frame: Frame) {
    smooth = mix(smooth, frame.level, frame.follow(0.1))
    for i in motes.indices {
      var mote = motes[i]
      mote.speed.dx = (10 + smooth * 110) * (0.4 + mote.depth)
      mote.speed.dy = sin(mote.x * 0.05 + frame.time * 1.2 + mote.phase) * (3 + smooth * 16)
      if !frame.isCalm {
        mote.x += mote.speed.dx * frame.step
        mote.y += mote.speed.dy * frame.step
        if mote.x > frame.width + 4 { (mote.x, mote.y) = (-4, 2 + dice.roll() * max(1, frame.height - 4)) }
        mote.y = max(1, min(frame.height - 1, mote.y))
      }
      motes[i] = mote
    }
  }

  func draw(_ frame: Frame, in context: CGContext) {
    context.setBlendMode(frame.colors.blend)
    context.setLineCap(.round)
    let tail = 0.03 + smooth * 0.07
    for mote in motes {
      let twinkle = frame.isCalm ? 0.8 : 0.45 + 0.55 * sin(frame.time * 5 * (0.5 + mote.depth) + mote.phase)
      context.setStrokeColor(frame.colors[mote.y / frame.height])
      context.setAlpha(0.35 + 0.6 * twinkle)
      context.setLineWidth(0.6 + mote.depth * 1.3)
      context.move(to: CGPoint(x: mote.x, y: mote.y))
      context.addLine(to: CGPoint(x: mote.x - mote.speed.dx * tail, y: mote.y - mote.speed.dy * tail))
      context.strokePath()
      guard mote.depth > 0.86 else { continue }
      // The original asks for less than nothing when a mote is at its darkest. A canvas ignores that and keeps the
      // opacity of the tail, so the cross never goes out completely.
      if twinkle >= 0 { context.setAlpha(0.8 * twinkle) }
      let reach = 2 + twinkle * (2 + smooth * 4)
      context.setLineWidth(0.7)
      context.move(to: CGPoint(x: mote.x - reach, y: mote.y))
      context.addLine(to: CGPoint(x: mote.x + reach, y: mote.y))
      context.move(to: CGPoint(x: mote.x, y: mote.y - reach))
      context.addLine(to: CGPoint(x: mote.x, y: mote.y + reach))
      context.strokePath()
    }
  }
}
