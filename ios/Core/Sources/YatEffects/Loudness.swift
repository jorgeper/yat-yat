import Foundation

/// Cuts sound into 30 pieces a second and says how loud each one is, from 0 to 1.
public struct Loudness {
  private var power: Float = 0
  private var count = 0

  public init() {}

  /// From -55 dB to -8 dB, bent so that soft speech shows too.
  public mutating func levels(of samples: [Float], rate: Double) -> [Double] {
    var levels: [Double] = []
    for sample in samples {
      power += sample * sample
      count += 1
      guard count >= Int(rate / 30) else { continue }
      let decibels = 10 * log10(Double(max(power / Float(count), 1e-18)))
      levels.append(pow(((decibels + 55) / 47).clamped, 0.7))
      (power, count) = (0, 0)
    }
    return levels
  }
}
