import Foundation
import YatCore

/// Nobody has loaded the speech model in the app yet.
struct NoModel: Error {}

/// What the wide key says, and what the keyboard offers beside it.
struct Status: Equatable {
  var key: DictateKey.Content
  var offer: KeyRow.Offer?
}

@MainActor
extension Status {
  static func now(_ center: DictationCenter, _ writer: Writer, _ delivery: Delivery) -> Status {
    switch center.phase {
    // Words spoken now would be lost, so this must not look like listening.
    case .starting: Status(key: .words(title: "Starting", detail: "", symbol: "mic.fill"))
    case .stopping where center.listeningSince == nil: Status(key: ready(writer, delivery))
    case .listening, .stopping: Status(key: .sound(level: center.level))
    case .interrupted: Status(key: .words(title: "Interrupted", detail: "The microphone is taken", symbol: "pause.fill"))
    case .refused(let failure): Status(key: problem(failure))
    case .ready: Status(key: ready(writer, delivery), offer: offer(writer, delivery))
    }
  }

  private static func ready(_ writer: Writer, _ delivery: Delivery) -> DictateKey.Content {
    var detail = ""
    switch writer.model {
    case .failed("\(NoModel())"): return problem("No speech model", "Get it in the YatYat app")
    case .failed(let reason): return problem("Try again", reason)
    case .loading(let start):
      // Usually it takes a second, and after an install or an update of iOS a minute.
      let seconds = Int(Date.now.timeIntervalSince(start))
      if seconds > 1 { detail = "\(writer.isFinishing ? "Text follows" : "Getting ready"), \(seconds) s" }
    case .unknown, .ready:
      switch delivery.note {
      case .nothingHeard: detail = "Nothing heard"
      case .failed: detail = "No text yet, it tries again"
      case nil: break
      }
    }
    return .words(title: "Dictate", detail: detail, symbol: "mic.fill")
  }

  private static func offer(_ writer: Writer, _ delivery: Delivery) -> KeyRow.Offer? {
    writer.canUndo ? .undo : delivery.offer.map { .insert($0.text) }
  }

  /// The key has room for two short lines below the title. The events have all that is known.
  private static func problem(_ title: String, _ detail: String) -> DictateKey.Content {
    .words(title: title, detail: detail, symbol: "arrow.clockwise")
  }

  private static func problem(_ failure: MicrophoneFailure) -> DictateKey.Content {
    switch failure {
    case .noFullAccess: problem("Full Access off", "Settings, Apps, YatYat, Keyboards")
    case .notAllowed: problem("Microphone off", "Allow it in the YatYat app")
    case .unavailable: problem("No microphone", "Lockdown Mode takes it away")
    case .taken: problem("Microphone in use", "By a call or another app")
    case .other: problem("Try again", "The microphone did not start")
    }
  }
}
