import Foundation
import YatCore

/// Plays recordings to the live transcript second by second, as the keyboard does, and counts what the operator would
/// see go wrong. The limits are those of the design document.
struct Replay {
  /// The first two in percent, the last one in MB.
  private static let mostLost = 0.2, mostChanged = 0.5, mostGrowth = 20.0

  func run(_ recordings: [Recording], model: URL) async throws {
    let recognizer = Recognizer()
    try await recognizer.load { try Parakeet(folder: model) }
    var previews = 0, lost = 0, settled = 0, changed = 0, slowest = 0.0, total = 0.0
    var lowest = Double.infinity
    for recording in recordings {
      let sound = try recording.sound()
      let dictation = UUID()
      var shown: [Transcript.Preview] = []
      for start in stride(from: 0, to: sound.count, by: Sound.rate) {
        let clock = ContinuousClock.now
        shown.append(try await recognizer.preview(dictation, adding: Array(sound[start..<min(start + Sound.rate, sound.count)])))
        let time = (ContinuousClock.now - clock) / .milliseconds(1)
        slowest = max(slowest, time)
        total += time
        lowest = min(lowest, Memory.now().used)
      }
      previews += shown.count
      let counts = shown.map(\.text.spokenWords.count)
      lost += zip(counts, counts.dropFirst()).count { $1 * 10 < $0 * 8 }
      let final = try await recognizer.finish(dictation, adding: []).spokenWords
      for preview in shown {
        let words = preview.settled.spokenWords
        let errors = Errors(said: Array(final.prefix(words.count)), heard: words)
        settled += words.count
        changed += errors.wrong + max(errors.missing, errors.extra)  // a moved word is missing here and extra there
      }
    }
    let lostShare = 100 * Double(lost) / Double(previews), changedShare = 100 * Double(changed) / Double(settled)
    let growth = Memory.now().used - lowest
    Yat.report(
      String(
        format: "%d previews: %.2f%% lost over a fifth of the shown words (limit %.1f%%), %.2f%% of the settled words changed (limit %.1f%%), %.0f MB more memory (limit %.0f), %.0f ms each, slowest %.0f ms",
        previews, lostShare, Self.mostLost, changedShare, Self.mostChanged, growth, Self.mostGrowth, total / Double(previews), slowest),
      passes: lostShare <= Self.mostLost && changedShare <= Self.mostChanged && growth <= Self.mostGrowth)
  }
}
