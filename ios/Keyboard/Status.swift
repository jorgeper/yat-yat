import Foundation
import YatCore

/// What the keyboard shows.
struct Status: Equatable {
  /// What is there instead of the keys.
  var recording: RecordingView.State?
  /// What nobody can dictate without. Until it is there, there are no keys either.
  var missing: SetupBar.State?
  /// What the operator must know before the words.
  var notice: String?
  /// What the wide key says.
  var key = DictateKey.Content()
  /// What the keyboard offers beside it.
  var offer: String?
  /// Time alone changes it.
  var isMoving = false
}

@MainActor
extension Status {
  /// After this time without the text, the operator has to know that it still comes.
  private static let patience = 2.0
  /// A start that takes longer needs a word. 9 of 10 take less than 1.1 s, and a word that only flashes disturbs.
  private static let usualStart = 1.5

  static func now(_ center: DictationCenter, _ writer: Writer, _ delivery: Delivery, missing: SetupBar.State?) -> Status {
    switch center.phase {
    case .starting:
      let isLate = center.askedAt.map { Date.now.timeIntervalSince($0) >= usualStart } == true
      return Status(recording: .starting, notice: isLate ? "Starting…" : nil, isMoving: !isLate)
    case .listening:
      return Status(recording: .listening(since: center.listeningSince ?? .now), notice: gettingReady(writer), isMoving: isLoading(writer))
    case .interrupted: return Status(recording: .paused, notice: "Paused. Microphone in use")
    case .ready, .stopping, .refused:  // who has stopped wants the keys back, and the text is there in a blink
      var status: Status
      if delivery.note == .unsaved {
        status = Status(key: .init(message: "Couldn’t save audio", detail: "Check available storage"))
      } else {
        if let missing { return Status(missing: missing, isMoving: true) }
        if case .refused(let failure) = center.phase { return Status(key: problem(failure)) }
        status = ready(writer, delivery)
      }
      if center.phase == .ready { status.offer = delivery.offer?.text }
      return status
    }
  }

  private static func ready(_ writer: Writer, _ delivery: Delivery) -> Status {
    if case .failed = writer.model { return Status(key: .init(message: "The model did not load", detail: "Tap to try again")) }
    if let since = writer.waitsSince {
      let seconds = Date.now.timeIntervalSince(since)
      return Status(key: .init(detail: seconds < patience ? "" : "Text follows, \(Int(seconds)) s"), isMoving: true)
    }
    // Usually for half a second, and nobody needs to know. Until then, the keyboard looks twice a second what is missing.
    if writer.model == .unknown || isLoading(writer) { return Status(isMoving: true) }
    return switch delivery.note {
    case .nothingHeard: Status(key: .init(message: "Nothing heard"))
    case .failed: Status(key: .init(detail: "No text yet, trying again"))
    case nil, .unsaved: Status()
    }
  }

  private static func isLoading(_ writer: Writer) -> Bool { if case .loading = writer.model { true } else { false } }

  /// Only for a dictation that has begun before anybody could know that it takes long this time.
  private static func gettingReady(_ writer: Writer) -> String? {
    guard case .loading(let start) = writer.model, Date.now.timeIntervalSince(start) >= 2 else { return nil }
    return "Getting ready, \(Int(Date.now.timeIntervalSince(start))) s"
  }

  /// Two short lines, and a tap tries again. The events have all that is known.
  private static func problem(_ failure: MicrophoneFailure) -> DictateKey.Content {
    switch failure {
    case .notAllowed: .init(message: "Allow the microphone", detail: "Open Yat Yat")
    case .unavailable: .init(message: "No microphone", detail: "Lockdown Mode is on")
    case .taken: .init(message: "The microphone is taken", detail: "By a call or another app")
    case .other: .init(message: "The microphone did not start", detail: "Tap to try again")
    }
  }
}
