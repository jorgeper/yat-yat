import Foundation
import YatCore

/// The text above the button.
@MainActor
enum StatusText {
  static func text(for center: DictationCenter) -> String {
    switch center.phase {
    case .refused(let failure): explanation(failure)
    case .ready: center.last.map(report) ?? "Tap and speak."
    case .starting, .listening, .interrupted, .stopping: ""
    }
  }

  private static func explanation(_ failure: MicrophoneFailure) -> String {
    switch failure {
    case .noFullAccess: "Recording needs Full Access. Open Settings, Apps, YatYat, Keyboards, and turn it on."
    case .notAllowed: "Open the YatYat app and allow the microphone."
    case .unavailable: "This iPhone does not let a web page record. Lockdown Mode causes that."
    case .other(let reason): "The microphone did not start: \(reason). Tap to try again."
    }
  }

  /// Until the keyboard can write text, it shows the numbers that only a real iPhone can tell.
  private static func report(_ last: DictationCenter.Summary) -> String {
    let memory = Memory.now()
    let limit = memory.limit.map { "\(Int($0)) MB" } ?? "unknown"
    return """
      Heard \(last.seconds.formatted(.number.precision(.fractionLength(1)))) s, \
      first sound after \(Int(last.firstSound / .milliseconds(1))) ms, \
      loudest \(last.loudest.formatted(.number.precision(.fractionLength(3)))).
      Memory: \(Int(memory.used)) MB used, limit \(limit).
      """
  }
}
