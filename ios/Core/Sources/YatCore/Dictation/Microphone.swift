/// Something that records: the web page in the keyboard, or a stand-in for it in the tests.
///
/// Every recording has a number. All events carry it, so a late event of an old recording is recognized.
///
/// Every recording ends with one `closed` or `failed`, whatever happens: within half a minute after `start` if no real
/// sound arrives, and within a few seconds after `stop`. Nothing follows it.
@MainActor
public protocol Microphone: AnyObject {
  var onEvent: ((_ recording: Int, MicrophoneEvent) -> Void)? { get set }

  func start(_ recording: Int)
  /// The sound recorded so far still arrives, then `closed`. Also ends a recording that is still opening.
  func stop(_ recording: Int)
}

public enum MicrophoneEvent: Equatable, Sendable {
  /// The microphone is open. Real sound can still take a moment. A name would be too much: that of wireless headphones often
  /// holds the name of their owner.
  case opened(isWireless: Bool)
  /// One channel, values from -1 to 1.
  case sound([Float], rate: Double)
  /// The microphone is released.
  case closed(reason: String)
  /// Recording did not start.
  case failed(MicrophoneFailure)
}

public enum MicrophoneFailure: Equatable, Sendable {
  case noFullAccess
  /// The operator has not allowed the microphone in the app.
  case notAllowed
  /// This system offers no way to record, as in Lockdown Mode.
  case unavailable
  /// A call or another app uses the microphone, and iOS gives this one only silence.
  case taken
  case other(String)
}
