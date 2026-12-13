import Foundation
import YatCore

/// What the keyboard says above the big button, and what it offers beside that.
struct Status: Equatable {
  enum Offer: String {
    case undo = "Undo"
    case insert = "Insert"
    case insertAgain = "Insert again"
    case discard = "Discard"
    case tryAgain = "Try again"
  }

  /// Its pale part can still change.
  var text: Transcript.Preview
  /// At most two, the likely one first.
  var offers: [Offer] = []
}

@MainActor
extension Status {
  static func now(_ center: DictationCenter, _ writer: Writer, _ delivery: Delivery) -> Status {
    switch center.phase {
    case .refused(let failure): say(explanation(failure))
    case .starting: say("")
    case .listening, .interrupted, .stopping: obstacle(writer.model) ?? Status(text: writer.preview)
    case .ready where writer.canUndo: say("Cancelled.", .undo)
    case .ready where writer.isFinishing && writer.model == .ready: Status(text: Transcript.Preview(tentative: writer.preview.text))
    case .ready: waiting(delivery) ?? obstacle(writer.model) ?? delivery.last.map(result) ?? say("Tap and speak.")
    }
  }

  private static func say(_ text: String, _ offers: Offer...) -> Status {
    Status(text: Transcript.Preview(settled: text), offers: offers)
  }

  private static func waiting(_ delivery: Delivery) -> Status? {
    delivery.waiting.first.map { say($0.text, $0.isClaimed ? .insertAgain : .insert, .discard) }
  }

  private static func result(_ outcome: Delivery.Outcome) -> Status {
    switch outcome {
    case .inserted(let text): say(text, .insertAgain)
    case .nothingHeard: say("Nothing heard.")
    case .failed(let reason): say("No text yet. The keyboard tries again by itself, with the sound that it could keep: \(short(reason))")
    }
  }

  /// Why there are no words yet. Dictating works all the same, and the text follows when the model is there.
  private static func obstacle(_ model: Writer.Model) -> Status? {
    switch model {
    case .unknown, .ready: nil
    case .loading(let start):
      say("Preparing the speech model, \(Int(Date.now.timeIntervalSince(start))) s. After an install, this can take minutes.")
    case .failed(let reason): say("The speech model does not work: \(short(reason))", .tryAgain)
    }
  }

  /// Errors of iOS can fill pages. All of it is in the events.
  private static func short(_ reason: String) -> String { String(reason.prefix(120)) }

  private static func explanation(_ failure: MicrophoneFailure) -> String {
    switch failure {
    case .noFullAccess: "Recording needs Full Access. Open Settings, Apps, YatYat, Keyboards, and turn it on."
    case .notAllowed: "Open the YatYat app and allow the microphone."
    case .unavailable: "This iPhone does not let a web page record. Lockdown Mode causes that."
    case .other(let reason): "The microphone did not start: \(reason). Tap to try again."
    }
  }
}
