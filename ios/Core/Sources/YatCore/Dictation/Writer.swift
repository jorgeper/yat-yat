import Foundation
import Observation

/// Turns dictations into text: a preview while the operator speaks, and the whole text afterwards.
///
/// A new dictation can begin while the last one is still being read. The texts come in the order of the dictations, only
/// one without any sound is answered at once.
@MainActor
@Observable
public final class Writer {
  public enum Model: Equatable, Sendable {
    /// Nobody has looked for it yet.
    case unknown
    /// After an install or an update of iOS this can take minutes. After that, a second.
    case loading(since: Date)
    case ready
    case failed(String)
  }

  public private(set) var model = Model.unknown
  /// What the newest dictation says so far.
  public private(set) var preview = Transcript.Preview()
  /// Whether a dictation is over and its text is not there yet.
  public private(set) var isFinishing = false

  /// The number of the dictation and its text, or an error when it could not be read.
  @ObservationIgnored public var onText: (Int, Result<String, any Error>) -> Void = { _, _ in }

  /// So much new sound is worth another preview.
  private static let step = Sound.samples(1)

  private struct Dictation {
    let id = UUID()
    let number: Int
    let resampler: Resampler
    /// Sound that the recognizer does not have yet.
    var sound: [Float] = []
    var seconds = 0.0
    var loudest: Float = 0
    var slowestRead = Duration.zero
    var ended: ContinuousClock.Instant?
  }

  @ObservationIgnored private let events: Events
  @ObservationIgnored private let recognizer = Recognizer()
  /// Those without a text, oldest first.
  @ObservationIgnored private var dictations: [Dictation] = []
  @ObservationIgnored private var isReading = false

  public init(events: Events) { self.events = events }

  /// Loading takes long, so `makeReader` runs on a thread of its own. Dictations can begin meanwhile.
  public func load(_ makeReader: @escaping @Sendable () throws -> any SpeechReader) {
    if case .loading = model { return }
    guard model != .ready else { return }
    let start = ContinuousClock.now
    model = .loading(since: .now)
    Task {
      do {
        try await recognizer.load(makeReader)
        model = .ready
        events.log("model.loaded", measurements(since: start))
        read()
      } catch {
        model = .failed("\(error)")
        events.log("model.failed", ["reason": .text("\(error)")])
      }
    }
  }

  /// Adds sound to a dictation. The first sound begins it.
  public func add(_ samples: [Float], rate: Double, to number: Int) {
    if dictations.last?.number != number {
      dictations.append(Dictation(number: number, resampler: Resampler(from: rate)))
      preview = Transcript.Preview()
    }
    let last = dictations.count - 1
    dictations[last].sound += dictations[last].resampler.convert(samples)
    dictations[last].seconds += Double(samples.count) / rate
    read()
  }

  /// No more sound follows. Without any sound, the text is empty.
  public func end(_ number: Int) {
    guard let last = dictations.indices.last, dictations[last].number == number else { return onText(number, .success("")) }
    dictations[last].ended = .now
    isFinishing = true
    read()
  }

  /// One read at a time, the oldest dictation first.
  private func read() {
    guard !isReading, model == .ready, let next = dictations.first else { return }
    guard next.ended != nil || next.sound.count >= Self.step else { return }
    isReading = true
    dictations[0].sound = []
    dictations[0].loudest = max(next.loudest, Sound.loudestLevel(in: next.sound[...]))
    let start = ContinuousClock.now
    Task {
      if next.ended != nil {
        let text = await text(of: next)
        log(text, of: dictations.removeFirst())
        isFinishing = dictations.contains { $0.ended != nil }
        onText(next.number, text)
      } else {
        let preview = try? await recognizer.preview(next.id, adding: next.sound)
        if let preview, dictations.last?.id == next.id { self.preview = preview }
        dictations[0].slowestRead = max(next.slowestRead, ContinuousClock.now - start)
      }
      isReading = false
      read()
    }
  }

  /// An error can be temporary, so it tries twice.
  private func text(of dictation: Dictation) async -> Result<String, any Error> {
    do {
      return .success(try await recognizer.finish(dictation.id, adding: dictation.sound))
    } catch {
      do {
        return .success(try await recognizer.finish(dictation.id, adding: []))
      } catch {
        await recognizer.forget(dictation.id)
        return .failure(error)
      }
    }
  }

  // MARK: Numbers that only a real iPhone can tell, see Q4 to Q9 in the design

  private func log(_ text: Result<String, any Error>, of dictation: Dictation) {
    var values = measurements(since: dictation.ended ?? .now)
    values["recording"] = .number(Double(dictation.number))
    values["sound_s"] = .number(dictation.seconds)
    values["loudest_level"] = .number(Double(dictation.loudest))
    values["slowest_read_ms"] = .number((dictation.slowestRead / .milliseconds(1)).rounded())
    switch text {
    case .success(let text):
      values["words"] = .number(Double(text.split(separator: " ").count))  // never the words themselves
      events.log("text.ready", values)
    case .failure(let error):
      values["reason"] = .text("\(error)")
      events.log("text.failed", values)
    }
  }

  private func measurements(since start: ContinuousClock.Instant) -> [String: Events.Value] {
    let memory = Memory.now()
    var values: [String: Events.Value] = [
      "ms": .number(((ContinuousClock.now - start) / .milliseconds(1)).rounded()), "used_mb": .number(memory.used.rounded()),
      "peak_mb": .number(memory.peak.rounded()), "neural_engine_mb": .number(memory.neuralEngine.rounded()),
    ]
    if let left = memory.left { values["left_mb"] = .number(left.rounded()) }
    return values
  }
}
