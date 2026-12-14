import Foundation
import Observation

/// Runs dictations and knows their state. There is one per process: iOS replaces keyboard views while one is used.
@MainActor
@Observable
public final class DictationCenter {
  public enum Phase: Equatable, Sendable {
    case ready
    /// The microphone was asked for, but no sound has arrived. Words spoken now would be lost.
    case starting
    case listening
    /// Sound stopped arriving, for example because of a call. The microphone tries to get it back.
    case interrupted
    /// The last sound arrives, and the microphone closes. This takes a fraction of a second.
    case stopping
    case refused(MicrophoneFailure)
  }

  public struct Limits: Sendable {
    /// Without sound for this long, the operator is told.
    public var quiet = Duration.seconds(1)
    /// Without sound for this long, the dictation ends with what was heard.
    public var lost = Duration.seconds(6)
    /// Without a voice for this long, the operator has forgotten the microphone.
    public var silent = Duration.seconds(60)
    public var longest = Duration.seconds(600)
    public init() {}
  }

  public private(set) var phase = Phase.ready
  /// How loud it is now, from 0 to 1 as a person hears it. Goes with the old keys.
  public private(set) var level = 0.0
  /// When the operator has tapped for the running dictation, or for the last one.
  public private(set) var askedAt: Date?
  /// When the first sound of the running dictation arrived.
  public private(set) var listeningSince: Date?
  /// Whether the operator did not want the running dictation, or the last one.
  public private(set) var isCancelled = false
  /// All sound that the microphone hears, and its rate.
  @ObservationIgnored public var onSound: ([Float], Double) -> Void = { _, _ in }

  @ObservationIgnored private let microphone: any Microphone
  @ObservationIgnored private let writer: Writer
  @ObservationIgnored private let events: Events
  @ObservationIgnored private let limits: Limits

  /// The number of the running recording, or of the last one.
  @ObservationIgnored public private(set) var recording = 0
  @ObservationIgnored private var asked = ContinuousClock.now
  @ObservationIgnored private var lastSound = ContinuousClock.now
  @ObservationIgnored private var lastVoice = ContinuousClock.now
  /// What the running recording was like so far. Nil until its first sound.
  @ObservationIgnored private var summary: (seconds: Double, loudest: Float, quietest: Float)?
  @ObservationIgnored private var watch: Task<Void, Never>?

  public init(microphone: any Microphone, writer: Writer, events: Events, limits: Limits = Limits()) {
    self.microphone = microphone
    self.writer = writer
    self.events = events
    self.limits = limits
    microphone.onEvent = { [weak self] recording, event in self?.received(event, of: recording) }
  }

  /// The big button.
  public func tap() {
    switch phase {
    case .ready, .refused: start()
    case .listening, .interrupted: stop(because: "tap")
    case .starting, .stopping: break  // out of impatience. Who does not want it any more has ✕
    }
  }

  /// The operator does not want the text of this dictation. Its sound goes at once: the microphone takes a moment to
  /// close, and iOS can end this process before that.
  public func cancel() {
    guard isRecording else { return }
    isCancelled = true
    stop(because: "cancelled")
    writer.cancel(recording)
  }

  /// The keyboard left the screen. iOS takes the microphone away then, so the dictation ends here.
  public func hidden() {
    stop(because: "hidden")
    if case .refused = phase { phase = .ready }  // the operator may have gone to allow the microphone
  }

  public var isRecording: Bool {
    switch phase {
    case .starting, .listening, .interrupted, .stopping: true
    case .ready, .refused: false
    }
  }

  private func start() {
    recording += 1
    isCancelled = false
    (asked, askedAt) = (.now, .now)
    phase = .starting
    log("mic.start")
    writer.begin(recording)
    microphone.start(recording)
  }

  /// The dictation is over, and its text follows.
  public func stop(because reason: String) {
    guard isRecording, phase != .stopping else { return }
    phase = .stopping
    log("mic.stop", ["reason": .text(reason)])
    microphone.stop(recording)
  }

  private func received(_ event: MicrophoneEvent, of recording: Int) {
    guard recording == self.recording, isRecording else { return }
    switch event {
    case .opened(let isWireless):
      log("mic.opened", ["wireless": .flag(isWireless)])
    case .sound(let samples, let rate):
      heard(samples, rate: rate)
    case .closed(let reason):
      log("mic.closed", [
        "reason": .text(reason), "seconds": .number(summary?.seconds ?? 0), "loudest": .number(Double(summary?.loudest ?? 0)),
        "quietest": .number(Double(summary?.quietest ?? 0)),
      ])
      end(.ready)
    case .failed(let failure):
      log("mic.failed", ["reason": .text("\(failure)")])
      end(phase == .stopping ? .ready : .refused(failure))  // after a cancel, nobody wants to know why
    }
  }

  private func heard(_ samples: [Float], rate: Double) {
    let loudest = samples.reduce(0) { max($0, abs($1)) }
    if loudest > 0 || summary != nil { writer.add(samples, rate: rate, to: recording) }
    // A microphone that is not ready yet, or that iOS has muted, delivers exact zeros. A quiet room does not.
    guard loudest > 0 else { return }
    lastSound = .now
    var summary = summary ?? begin()
    summary.seconds += Double(samples.count) / rate
    summary.loudest = max(summary.loudest, loudest)
    summary.quietest = min(summary.quietest, loudest)
    // On the iPhone, the softest of 78 dictations reached 0.24.
    if loudest > 0.02 { lastVoice = .now }
    self.summary = summary
    if phase == .starting || phase == .interrupted { phase = .listening }
    level = Self.loudness(samples)
    onSound(samples, rate)
  }

  private func begin() -> (seconds: Double, loudest: Float, quietest: Float) {
    log("mic.first_sound", ["ms": .number(((ContinuousClock.now - asked) / .milliseconds(1)).rounded())])
    listeningSince = .now
    lastVoice = .now
    watch = Task { [weak self, limits] in
      while !Task.isCancelled {
        try? await Task.sleep(for: limits.quiet / 4)
        guard let self else { return }
        checkForSound()
      }
    }
    return (0, 0, 1)
  }

  func checkForSound() {
    guard phase == .listening || phase == .interrupted else { return }
    let silence = ContinuousClock.now - lastSound
    if silence > limits.lost {
      stop(because: "no sound arrives")
    } else if ContinuousClock.now - lastVoice > limits.silent {
      stop(because: "nobody speaks")
    } else if ContinuousClock.now - asked > limits.longest {
      stop(because: "longest dictation")
    } else if silence > limits.quiet {
      phase = .interrupted
      level = 0
    }
  }

  private func end(_ phase: Phase) {
    if !isCancelled { writer.end(recording) }
    watch?.cancel()
    watch = nil
    summary = nil
    listeningSince = nil
    level = 0
    self.phase = phase
  }

  /// From silence at -60 dB to loud speech at -10 dB.
  static func loudness(_ samples: [Float]) -> Double {
    let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
    let decibels = 10 * log10(Double(max(power, 1e-10)))
    return min(1, max(0, (decibels + 60) / 50))
  }

  private func log(_ event: String, _ values: [String: Events.Value] = [:]) {
    events.log(event, values.merging(["recording": .number(Double(recording))]) { $1 })
  }
}
