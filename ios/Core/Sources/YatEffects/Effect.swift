// Ported from Yat Yat, https://github.com/jorgeper/yat-yat, MIT License, Copyright (c) 2026 Jorge Pereira.
import CoreGraphics
import Foundation

/// What moves while somebody speaks.
///
/// `advance` changes what it remembers, `draw` only reads it. So iOS can ask for the same picture twice.
protocol Effect {
  init(size: CGSize)
  mutating func advance(_ frame: Frame)
  func draw(_ frame: Frame, in context: CGContext)
}

/// One moment. Points, with y pointing down.
struct Frame {
  /// From 0 to 1. Falls between two sounds.
  var level = 0.0
  /// The last levels as they came in, oldest first.
  var levels: [Double] = []
  /// Seconds since the start, and since the last frame.
  var time = 0.0, step = 0.0
  var colors: EffectColors
  var isCalm = false
  var size: CGSize

  var width: Double { size.width }
  var height: Double { size.height }

  /// How far something goes towards its goal in this frame, when it goes `part` of the way in a 60th of a second, or
  /// in a 30th when it is calm. So it looks alike at every frame rate.
  func follow(_ part: Double) -> Double { 1 - pow(1 - part, step * (isCalm ? 30 : 60)) }
}

public enum EffectKind: String, CaseIterable, Sendable {
  case ribbon, filaments, trace, halftone, stardust, mesh, constellation

  public var name: String { rawValue.capitalized }

  var type: any Effect.Type {
    switch self {
    case .ribbon: Ribbon.self
    case .filaments: Filaments.self
    case .trace: Trace.self
    case .halftone: Halftone.self
    case .stardust: Stardust.self
    case .mesh: Mesh.self
    case .constellation: Constellation.self
    }
  }
}

extension CGContext {
  func stroke(_ points: [CGPoint]) {
    addLines(between: points)
    strokePath()
  }

  func fillCircle(_ x: Double, _ y: Double, radius: Double) {
    fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
  }
}

func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

extension Double {
  var clamped: Double { min(1, max(0, self)) }
}

/// The same numbers in the same order each time, so that the points always start in the same places ("mulberry32").
struct Dice {
  private var state: UInt32
  init(seed: UInt32) { state = seed }

  /// From 0 up to 1.
  mutating func roll() -> Double {
    state &+= 0x6D2B_79F5
    var t = (state ^ (state >> 15)) &* (1 | state)
    t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
    return Double(t ^ (t >> 14)) / 4_294_967_296
  }
}
