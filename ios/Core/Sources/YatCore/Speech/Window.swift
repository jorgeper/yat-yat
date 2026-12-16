/// One read takes at most 15 s. Longer sound is cut in a pause, so that no word is cut in half.
///
/// Measured on 109 minutes of read speech (2026-12-13): the longest pause gives as few word errors as the
/// latest one, and is more often a real sentence end. Windows that overlap lose words at the joins.
enum Window {
  private static let step = Sound.samples(0.02)
  private static let earliest = Sound.samples(8) / step
  private static let shortestPause = 12  // steps, 240 ms

  struct Cut {
    /// Where the first window of the sound ends.
    var end: Int
    /// Softer pieces of this window are pauses, so this is how loud the room can be.
    var room: Float
  }

  /// Nil while all of the sound fits into one read.
  static func cut(in sound: ArraySlice<Float>) -> Cut? {
    guard sound.count > Parakeet.maxSamples else { return nil }
    let levels = Sound.levels(of: sound.prefix(Parakeet.maxSamples), every: step), sorted = levels.sorted()
    let quiet = sorted[levels.count / 10], loud = sorted[levels.count * 9 / 10]
    let room = quiet + 0.15 * (loud - quiet)
    let place = longestPause(in: levels, below: room) ?? quietestPlace(in: levels)
    return Cut(end: sound.startIndex + place * step, room: room)
  }

  private static func longestPause(in levels: [Float], below limit: Float) -> Int? {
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
