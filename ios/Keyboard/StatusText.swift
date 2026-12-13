import Foundation
import YatCore

/// The text above the button. Its pale part can still change.
@MainActor
enum StatusText {
  static func text(for center: DictationCenter, _ writer: Writer, _ delivery: Delivery) -> Transcript.Preview {
    switch center.phase {
    case .refused(let failure): firm(explanation(failure))
    case .starting: firm("")
    case .listening, .interrupted, .stopping: explanation(writer.model).map(firm) ?? writer.preview
    case .ready where writer.isFinishing: explanation(writer.model).map(firm) ?? pale(writer.preview.text)
    case .ready: firm(delivery.waiting.first ?? delivery.last.map(result) ?? explanation(writer.model) ?? "Tap and speak.")
    }
  }

  private static func firm(_ text: String) -> Transcript.Preview { Transcript.Preview(settled: text) }
  private static func pale(_ text: String) -> Transcript.Preview { Transcript.Preview(tentative: text) }

  private static func result(_ outcome: Delivery.Outcome) -> String {
    switch outcome {
    case .inserted(let text): text
    case .nothingHeard: "Nothing heard."
    case .failed(let reason): "That could not be turned into text: \(reason)"
    }
  }

  private static func explanation(_ model: Writer.Model) -> String? {
    switch model {
    case .unknown, .ready: nil
    case .loading(let start):
      "Preparing the speech model, \(Int(Date.now.timeIntervalSince(start))) s. After an install, this can take minutes."
    case .failed(let reason): "The speech model does not work: \(reason)"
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
}
