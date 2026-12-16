import Foundation

/// How far iOS probably is with getting a speech model ready, which it does once after every install and every update. It
/// does not tell, so this goes by how long it took the last time.
public struct ModelWait {
  /// For how long it has been at work, as far as somebody has looked.
  public private(set) var seconds = 0.0
  private var looked: ContinuousClock.Instant?

  public init() {}

  /// Call this at least once a second. iOS freezes a keyboard that nobody sees, and the model waits with it, so longer
  /// gaps do not count.
  public mutating func goOn(now: ContinuousClock.Instant = .now) {
    if let looked { seconds += min(1, (now - looked) / .seconds(1)) }
    looked = now
  }

  /// How much is probably done, from 0 to 1. Near the end it gets slower, instead of standing still there. On an iPhone
  /// Duo, 11 of them took 44 to 76 s.
  public func part(usual: Double?) -> Double {
    let part = seconds / (usual ?? 55)
    return part < 0.8 ? part : 1 - 0.2 * exp((0.8 - part) / 0.2)
  }
}
