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
    public var longest = Duration.seconds(600)
    public init() {}
  }

  /// What a recording was like.
  public struct Summary: Equatable, Sendable {
    /// From the tap to the first sound.
    public var firstSound: Duration
    public var seconds = 0.0
    public var loudest: Float = 0
  }

  public private(set) var phase = Phase.ready
  /// How loud it is now, from 0 to 1 as a person hears it.
  public private(set) var level = 0.0
  /// When the first sound of the running dictation arrived.
  public private(set) var listeningSince: Date?
  /// The last recording. Nil if it had no sound.
  public private(set) var last: Summary?

  @ObservationIgnored private let microphone: any Microphone
  @ObservationIgnored private let events: Events
  @ObservationIgnored private let limits: Limits

  /// The number of the running recording, or of the last one.
  @ObservationIgnored private var recording = 0
  @ObservationIgnored private var asked = ContinuousClock.now
  @ObservationIgnored private var lastSound = ContinuousClock.now
  /// Nil until the first sound of the running recording.
  @ObservationIgnored private var summary: Summary?
  @ObservationIgnored private var watch: Task<Void, Never>?

  public init(microphone: any Microphone, events: Events, limits: Limits = Limits()) {
    self.microphone = microphone
    self.events = events
    self.limits = limits
    microphone.onEvent = { [weak self] recording, event in self?.received(event, of: recording) }
  }

  /// The big button.
  public func tap() {
    switch phase {
    case .ready, .refused: start()
    case .starting: stop(because: "cancelled")
    case .listening, .interrupted: stop(because: "tap")
    case .stopping: break
    }
  }

  /// The keyboard left the screen. iOS takes the microphone away then, so the dictation ends here.
  public func hidden() {
    if isRecording, phase != .stopping { stop(because: "hidden") }
  }

  private var isRecording: Bool {
    switch phase {
    case .starting, .listening, .interrupted, .stopping: true
    case .ready, .refused: false
    }
  }

  private func start() {
    recording += 1
    asked = .now
    phase = .starting
    log("mic.start")
    microphone.start(recording)
  }

  private func stop(because reason: String) {
    phase = .stopping
    log("mic.stop", ["reason": .text(reason)])
    microphone.stop(recording)
  }

  private func received(_ event: MicrophoneEvent, of recording: Int) {
    guard recording == self.recording, isRecording else { return }
    switch event {
    case .opened(let device):
      log("mic.opened", ["device": .text(device)])
    case .sound(let samples, let rate):
      heard(samples, rate: rate)
    case .closed(let reason):
      log("mic.closed", [
        "reason": .text(reason), "seconds": .number(summary?.seconds ?? 0), "loudest": .number(Double(summary?.loudest ?? 0)),
      ])
      end(.ready)
    case .failed(let failure):
      log("mic.failed", ["reason": .text("\(failure)")])
      end(phase == .stopping ? .ready : .refused(failure))  // after a cancel, nobody wants to know why
    }
  }

  private func heard(_ samples: [Float], rate: Double) {
    let loudest = samples.reduce(0) { max($0, abs($1)) }
    // A microphone that is not ready yet, or that iOS has muted, delivers exact zeros. A quiet room does not.
    guard loudest > 0 else { return }
    lastSound = .now
    var summary = summary ?? begin()
    summary.seconds += Double(samples.count) / rate
    summary.loudest = max(summary.loudest, loudest)
    self.summary = summary
    if phase == .starting || phase == .interrupted { phase = .listening }
    level = Self.loudness(samples)
  }

  private func begin() -> Summary {
    let firstSound = ContinuousClock.now - asked
    log("mic.first_sound", ["ms": .number((firstSound / .milliseconds(1)).rounded())])
    listeningSince = .now
    watch = Task { [weak self, limits] in
      while !Task.isCancelled {
        try? await Task.sleep(for: limits.quiet / 4)
        guard let self else { return }
        checkForSound()
      }
    }
    return Summary(firstSound: firstSound)
  }

  private func checkForSound() {
    guard phase == .listening || phase == .interrupted else { return }
    let silence = ContinuousClock.now - lastSound
    if silence > limits.lost {
      stop(because: "no sound arrives")
    } else if ContinuousClock.now - asked > limits.longest {
      stop(because: "longest dictation")
    } else if silence > limits.quiet {
      phase = .interrupted
      level = 0
    }
  }

  private func end(_ phase: Phase) {
    watch?.cancel()
    watch = nil
    last = summary
    summary = nil
    level = 0
    listeningSince = nil
    self.phase = phase
  }

  private func log(_ event: String, _ values: [String: Events.Value] = [:]) {
    events.log(event, values.merging(["recording": .number(Double(recording))]) { $1 })
  }

  /// From silence at -60 dB to loud speech at -10 dB.
  static func loudness(_ samples: [Float]) -> Double {
    let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
    let decibels = 10 * log10(Double(max(power, 1e-10)))
    return min(1, max(0, (decibels + 60) / 50))
  }
}
