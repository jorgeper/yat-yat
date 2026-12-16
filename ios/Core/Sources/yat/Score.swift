import Foundation
import YatCore

/// Counts wrong, missing and extra words, the way speech recognition is usually measured.
struct Score {
  /// The highest share of word errors that passes, in percent.
  var limit: Double

  func run(_ recordings: [Recording], with reader: Parakeet) throws {
    var total = Errors(), words = 0, empty = 0, seconds = 0.0
    for recording in recordings {
      let sound = try recording.sound()
      var transcript = Transcript()
      transcript.append(sound)
      let heard = try transcript.finish(with: reader).spokenWords, said = recording.text.spokenWords
      total += Errors(said: said, heard: heard)
      words += said.count
      seconds += Sound.seconds(sound.count)
      if heard.isEmpty { empty += 1 }
    }
    let rate = 100 * Double(total.count) / Double(words)
    Yat.report(
      String(
        format: "%d recordings, %.0f minutes: %.2f%% word errors (limit %.1f%%), %d wrong, %d missing, %d extra of %d words; %d without text",
        recordings.count, seconds / 60, rate, limit, total.wrong, total.missing, total.extra, words, empty),
      passes: rate <= limit && empty == 0)
  }
}

/// The smallest number of changes that turns what was said into what was heard.
struct Errors: Equatable {
  var wrong = 0, missing = 0, extra = 0
  var count: Int { wrong + missing + extra }

  init(wrong: Int = 0, missing: Int = 0, extra: Int = 0) {
    (self.wrong, self.missing, self.extra) = (wrong, missing, extra)
  }

  init(said: [String], heard: [String]) {
    var row = (0...heard.count).map { Errors(extra: $0) }
    for word in said {
      var next = [row[0] + Errors(missing: 1)]
      for (i, other) in heard.enumerated() {
        let options = [row[i] + Errors(wrong: word == other ? 0 : 1), row[i + 1] + Errors(missing: 1), next[i] + Errors(extra: 1)]
        next.append(options.min { $0.count < $1.count }!)
      }
      row = next
    }
    self = row[heard.count]
  }

  static func + (a: Errors, b: Errors) -> Errors {
    Errors(wrong: a.wrong + b.wrong, missing: a.missing + b.missing, extra: a.extra + b.extra)
  }
  static func += (a: inout Errors, b: Errors) { a = a + b }
}

extension String {
  /// Without commas, full stops and capital letters.
  var spokenWords: [String] {
    lowercased().replacing("’", with: "'").split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
  }
}
