import Foundation
import Observation

/// Turns dictations into text: guesses while the operator speaks, and the whole text afterwards.
///
/// All sound goes into the journal first and is read from there, so the words survive when iOS ends this process. A new
/// dictation can begin while the last one is still being read. The outcomes come in the order of the dictations, only
/// without any sound there is nothing to wait for.
@MainActor
@Observable
public final class Writer {
  public enum Model: Equatable, Sendable {
    /// It has to be loaded, for the first time or because it no longer reads.
    case unknown
    /// After an install or an update of iOS this can take minutes. After that, a second.
    case loading(since: Date)
    case ready
    case failed(String)
  }

  public enum Outcome {
    /// It is in the journal, under this ID.
    case text(UUID, String)
    case nothingHeard
    /// The operator did not want it, or another process has read it while iOS had frozen this one.
    case dropped
    /// Its sound stays in the journal, and `readLeftOver` tries again.
    case failed(any Error)
  }

  public private(set) var model = Model.unknown
  /// Whether a dictation is over and its text is not there yet.
  public private(set) var isFinishing = false
  /// Whether `undo` would bring a cancelled dictation back.
  public private(set) var canUndo = false

  /// What a dictation says so far, with its number and its ID in the journal.
  @ObservationIgnored public var onGuess: (Int, UUID, String) -> Void = { _, _, _ in }
  /// Every dictation ends once, with its number. Sound that another process has left behind has the number 0.
  @ObservationIgnored public var onEnd: (Int, Outcome) -> Void = { _, _ in }

  /// So much new sound is worth another guess. A read takes 0.1 s on an iPhone.
  private static let step = Sound.samples(0.3)
  private static let first = Sound.samples(0.6)
  /// After waiting for the model, there can be more sound than fits into the memory of a keyboard.
  private static let most = Sound.samples(60)

  private struct Dictation {
    var id = UUID()
    let number: Int
    var resampler: Resampler?
    /// Samples in the journal, and how many of them the recognizer has.
    var stored = 0
    var read = 0
    var loudest: Float = 0
    var slowestRead = Duration.zero
    var ended: ContinuousClock.Instant?
    /// Sound that the journal did not take yet, and why.
    var unsaved: [Float] = []
    var problem: (any Error)?
  }

  @ObservationIgnored private let events: Events
  @ObservationIgnored private let journal: Journal
  @ObservationIgnored private let modelGuard: ModelGuard
  @ObservationIgnored private let recognizer = Recognizer()
  /// Of the model that was loaded last.
  @ObservationIgnored private var name = ""
  /// Those without a text, oldest first.
  @ObservationIgnored private var dictations: [Dictation] = []
  @ObservationIgnored private var cancelled: Dictation? { didSet { canUndo = cancelled != nil } }
  @ObservationIgnored private var isReading = false
  @ObservationIgnored private var renewing: Task<Void, Never>?
  /// How often this process has tried to read what was left behind.
  @ObservationIgnored private var tries: [UUID: Int] = [:]

  public init(events: Events, journal: Journal, modelGuard: ModelGuard) {
    self.events = events
    self.journal = journal
    self.modelGuard = modelGuard
  }

  /// Loading takes long, so `makeReader` runs on a thread of its own. Dictations can begin meanwhile. A model with
  /// another name replaces the one that is loaded, but not during a dictation.
  public func load(_ name: String, _ makeReader: @escaping @Sendable () throws -> any SpeechReader) {
    if case .loading = model { return }
    if model == .ready, name == self.name || !dictations.isEmpty { return }
    let start = ContinuousClock.now
    model = .loading(since: .now)
    Task {
      do {
        try await recognizer.load { [modelGuard] in try modelGuard.load(makeReader) }
        model = .ready
        self.name = name
        events.log("model.loaded", measurements(since: start).merging(["model": .text(name)]) { $1 })
        read()
      } catch {
        model = .failed("\(error)")
        events.log("model.failed", ["reason": .text("\(error)")])
      }
    }
  }

  // MARK: One dictation

  /// The operator has tapped, and the sound follows.
  public func begin(_ number: Int) {
    forgetCancelled()
    add(Dictation(number: number))
  }

  public func add(_ samples: [Float], rate: Double, to number: Int) {
    guard let last = dictations.indices.last, dictations[last].number == number else { return }
    // When nothing can be kept for a minute, the rest is lost. The journal must not get sound with a hole.
    guard dictations[last].unsaved.count < Self.most else { return }
    let resampler = dictations[last].resampler ?? Resampler(from: rate)
    dictations[last].resampler = resampler
    dictations[last].unsaved += resampler.convert(samples)
    save(last)
    read()
  }

  /// An error can be temporary. Then the sound goes into the journal together with the next piece.
  private func save(_ place: Int) {
    let sound = dictations[place].unsaved
    do {
      try journal.append(sound, to: dictations[place].id)
      dictations[place].stored += sound.count
      dictations[place].unsaved = []
      dictations[place].problem = nil
    } catch {
      dictations[place].problem = error
    }
  }

  /// No more sound follows.
  public func end(_ number: Int) {
    guard let last = dictations.indices.last, dictations[last].number == number else { return }
    if !dictations[last].unsaved.isEmpty { save(last) }
    guard dictations[last].stored > 0 || dictations[last].problem != nil else { return end(dictations[last], .nothingHeard) }
    dictations[last].ended = .now
    isFinishing = true
    read()
  }

  /// The operator does not want this text. Its sound stays, until the next dictation begins or the operator leaves.
  public func cancel(_ number: Int) {
    guard let last = dictations.last, last.number == number else { return }
    guard last.stored > 0 else { return end(last, .dropped) }
    dictations.removeLast()
    journal.cancel(last.id)
    cancelled = last
    modelGuard.cancelled(.dictating)
  }

  /// The operator wants the text after all.
  public func undo() {
    guard var dictation = cancelled else { return }
    cancelled = nil
    journal.restore(dictation.id)
    dictation.ended = .now
    add(dictation)
    read()
  }

  public func forgetCancelled() {
    guard let dictation = cancelled else { return }
    cancelled = nil
    journal.finish(dictation.id)
    Task { await recognizer.forget(dictation.id) }
    onEnd(dictation.number, .dropped)
  }

  /// Looks for sound that nobody takes care of, for example because iOS has ended its process. Call this every few seconds.
  public func readLeftOver() {
    guard model == .ready, dictations.isEmpty else { return }
    for id in journal.leftOver() where tries[id, default: 0] < 3 {
      tries[id, default: 0] += 1
      add(Dictation(id: id, number: 0, ended: .now))
    }
    read()
  }

  private func add(_ dictation: Dictation) {
    dictations.append(dictation)
    isFinishing = dictations.contains { $0.ended != nil }
    modelGuard.began(.dictating)
    if renewing == nil { renewing = Task { await renew() } }
  }

  /// Another process reads sound that nobody has touched for 10 s. This sound is not left behind, it only waits.
  private func renew() async {
    while !dictations.isEmpty {
      for dictation in dictations { journal.renew(dictation.id) }
      try? await Task.sleep(for: .seconds(1))
    }
    renewing = nil
  }

  private func end(_ dictation: Dictation, _ outcome: Outcome) {
    dictations.removeAll { $0.id == dictation.id }
    isFinishing = dictations.contains { $0.ended != nil }
    if case .text = outcome { modelGuard.completed(.dictating) } else { modelGuard.cancelled(.dictating) }
    onEnd(dictation.number, outcome)
  }

  // MARK: Reading

  /// One read at a time, the oldest dictation first.
  private func read() {
    guard !isReading, model == .ready, let next = dictations.first else { return }
    if next.ended == nil {
      let isWorthIt = next.stored - next.read >= (next.read == 0 ? Self.first : Self.step)
      guard isWorthIt, next.problem == nil, modelGuard.hasRoomForRead() else { return }
    }
    var sound: [Float] = []
    do {
      sound = try journal.sound(of: next.id, from: next.read, count: Self.most)
    } catch {
      dictations[0].problem = next.problem ?? error  // after a full storage, the missing file is not the reason
    }
    dictations[0].read += sound.count
    dictations[0].loudest = max(next.loudest, Sound.loudestLevel(in: sound[...]))
    isReading = true
    let dictation = dictations[0]
    Task {
      if dictation.ended != nil, sound.count < Self.most {
        await finish(dictation, adding: sound)
      } else {
        await guess(dictation, adding: sound)
      }
      isReading = false
      read()
    }
  }

  private func guess(_ dictation: Dictation, adding sound: [Float]) async {
    let start = ContinuousClock.now
    let text = try? await recognizer.guess(dictation.id, adding: sound)  // after an error, the sound is still there
    // Without a place, it was cancelled meanwhile.
    guard let place = dictations.firstIndex(where: { $0.id == dictation.id }) else { return }
    dictations[place].slowestRead = max(dictation.slowestRead, ContinuousClock.now - start)
    if let text, !text.isEmpty { onGuess(dictation.number, dictation.id, text) }
  }

  private func finish(_ dictation: Dictation, adding sound: [Float]) async {
    let outcome: Outcome
    do {
      let text = try await text(of: dictation, adding: sound)
      if text.isEmpty { journal.finish(dictation.id) } else { try journal.store(text, for: dictation.id) }
      log("text.ready", dictation, ["words": .number(Double(text.split(separator: " ").count))])  // never the words themselves
      outcome = text.isEmpty ? .nothingHeard : .text(dictation.id, text)
    } catch {
      await recognizer.forget(dictation.id)
      log("text.failed", dictation, ["reason": .text("\(error)")])
      outcome = journal.needsText(dictation.id) ? .failed(error) : .dropped
    }
    end(dictation, outcome)
  }

  /// An error can be temporary, so it tries twice. After that, only loading the model again can help.
  private func text(of dictation: Dictation, adding sound: [Float]) async throws -> String {
    if let problem = dictation.problem { throw problem }
    do {
      return try await recognizer.finish(dictation.id, adding: sound)
    } catch {}
    do {
      return try await recognizer.finish(dictation.id, adding: [])
    } catch {
      await recognizer.unload()
      model = .unknown
      throw error
    }
  }

  // MARK: Numbers that only a real iPhone can tell, see Q4 to Q9 in the design

  private func log(_ event: String, _ dictation: Dictation, _ result: [String: Events.Value]) {
    var values = measurements(since: dictation.ended ?? .now).merging(result) { $1 }
    values["recording"] = .number(Double(dictation.number))
    values["sound_s"] = .number(Sound.seconds(dictation.read))
    values["loudest_level"] = .number(Double(dictation.loudest))
    values["slowest_read_ms"] = .number((dictation.slowestRead / .milliseconds(1)).rounded())
    events.log(event, values)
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
