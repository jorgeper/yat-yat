/// One read takes at most 15 s. Longer sound is cut in a pause, so that no word is cut in half.
///
/// Measured on 109 minutes of read speech (2026-12-13): the longest pause gives as few word errors as the
/// latest one, and is more often a real sentence end. Windows that overlap lose words at the joins.
enum Window {
  private static let step = Sound.samples(0.02)
  private static let earliest = Sound.samples(8) / step
  private static let shortestPause = 12  // steps, 240 ms

  /// Where the first window of this sound ends, or nil while all of it fits into one read.
  static func end(in sound: ArraySlice<Float>) -> Int? {
    guard sound.count > Parakeet.maxSamples else { return nil }
    let levels = Sound.levels(of: sound.prefix(Parakeet.maxSamples), every: step)
    return sound.startIndex + (longestPause(in: levels) ?? quietestPlace(in: levels)) * step
  }

  private static func longestPause(in levels: [Float]) -> Int? {
    let sorted = levels.sorted()
    let quiet = sorted[levels.count / 10]
    let loud = sorted[levels.count * 9 / 10]
    let limit = quiet + 0.15 * (loud - quiet)

    var longest = 0..<0
    var start = 0
    for (i, level) in levels.enumerated() {
      guard level <= limit else {
        start = i + 1
        continue
      }
      let pause = start..<i + 1
      let middle = (start + i) / 2
      if pause.count >= max(shortestPause, longest.count), (earliest..<levels.count - 5).contains(middle) {
        longest = pause
      }
    }
    return longest.isEmpty ? nil : (longest.lowerBound + longest.upperBound) / 2
  }

  /// Nobody paused: take the quietest 100 ms.
  private static func quietestPlace(in levels: [Float]) -> Int {
    let width = 5
    let sums = (earliest..<levels.count - width).map { (place: $0 + width / 2, sum: levels[$0..<$0 + width].reduce(0, +)) }
    return sums.min { $0.sum < $1.sum }!.place
  }
}
