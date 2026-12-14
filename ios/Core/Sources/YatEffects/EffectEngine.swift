import CoreGraphics
import Foundation

/// Runs one effect: takes the levels of the microphone, decides when a frame is due, and draws it.
public struct EffectEngine {
  /// Yat Yat keeps 96 levels, enough for its 272 points at most. The dots of the halftone need one level for every 6
  /// points, so an effect as wide as an iPhone needs more.
  private static let remembered = 256
  /// After a late picture, the effect goes on from where it was. If it went to where it should be, waves that travel would
  /// jump.
  private static let longestStep = 1.0 / 40

  private var effect: any Effect
  private var frame: Frame
  /// The last level, which settles in silence.
  private var level = 0.0
  private var last: TimeInterval?

  public init(_ kind: EffectKind, colors: EffectColors, size: CGSize, isCalm: Bool = false) {
    effect = kind.type.init(size: size)
    frame = Frame(colors: colors, isCalm: isCalm, size: size)
  }

  /// A new level from 0 to 1, about 30 times a second.
  public mutating func hear(_ level: Double) {
    self.level = level.clamped
    frame.levels.append(self.level)
    if frame.levels.count > Self.remembered { frame.levels.removeFirst() }
  }

  /// Moves on to this time. False if the last frame is too young: about 60 a second are enough, and 30 when it is calm.
  public mutating func advance(to time: TimeInterval) -> Bool {
    if let last {
      // At 80 pictures a second, all are drawn. If every second one were left out, 40 would remain.
      guard time - last >= 1 / (frame.isCalm ? 30 : 60) - 0.005 else { return false }
      frame.step = min(0.1, time - last)
      frame.time += min(Self.longestStep * (frame.isCalm ? 2 : 1), time - last)
    }
    last = time
    frame.level = level
    level *= pow(0.92, frame.step * 60)
    effect.advance(frame)
    return true
  }

  public func draw(in context: CGContext) {
    context.saveGState()
    effect.draw(frame, in: context)
    context.restoreGState()
  }
}
