import Foundation
import Observation

/// Turns dictations into text: guesses while the operator speaks, and the whole text afterwards.
///
/// All sound goes into the journal first, in pieces of 0.3 s, and is read from there. So the words survive when iOS ends
/// this process. A new dictation can begin while the last one is still being read. The outcomes come in the order of the dictations, only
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
    /// Some audio could not be saved. Only an earlier, saved portion can be recovered.
    case unsaved
    /// Its sound stays in the journal, and `readLeftOver` tries again.
    case failed(any Error)
  }

  public private(set) var model = Model.unknown
  /// Since when the operator waits for the text of a dictation that is over. Nil when all texts are there.
  public private(set) var waitsSince: Date?
  public var isFinishing: Bool { waitsSince != nil }

  /// What a dictation says so far, with its number and its ID in the journal.
  @ObservationIgnored public var onGuess: (Int, UUID, String) -> Void = { _, _, _ in }
  /// Every dictation ends once, with its number. Sound that another process has left behind has the number 0.
  @ObservationIgnored public var onEnd: (Int, Outcome) -> Void = { _, _ in }
  /// What the operator has chosen. How a text is cleaned up is settled when its dictation begins.
  @ObservationIgnored public var choices = Settings.Values()

  /// So much new sound is worth another guess. A read takes 0.1 s on an iPhone.
  private static let step = Sound.samples(0.3)
  private static let first = Sound.samples(0.6)
  /// Only used when the journal cannot write. Recognition reads at most one model window at a time.
  private static let unsavedLimit = Sound.samples(60)
  /// So long the end of a dictation waits for a journal that does not take it.
  @ObservationIgnored var patience = Duration.seconds(60)

  private struct Dictation {
    var id = UUID()
    let number: Int
    /// For the guesses and for the text. If they differed, the keyboard could not tell which words it has typed already.
    let cleanup: Cleanup
    var resampler: Resampler?
    /// Samples in the journal, and how many of them the recognizer has.
    var stored = 0
    var read = 0
    var loudest: Float = 0
    var slowestRead = Duration.zero
    var ended: ContinuousClock.Instant?
    var previewsStopped = false
    /// Sound that the journal did not take yet, and why.
    var unsaved: [Float] = []
    var problem: (any Error)?
  }

  @ObservationIgnored private let events: Events
  @ObservationIgnored private let journal: Journal
  @ObservationIgnored private let history: History
  @ObservationIgnored private let modelGuard: ModelGuard
  @ObservationIgnored private let recognizer = Recognizer()
  /// Of the model that was loaded last.
  @ObservationIgnored public private(set) var name = ""
  /// Those without a text, oldest first.
  @ObservationIgnored private var dictations: [Dictation] = []
  @ObservationIgnored private var isReading = false
  @ObservationIgnored private var renewing: Task<Void, Never>?
  /// How often this process has tried to read what was left behind.
  @ObservationIgnored private var tries: [UUID: Int] = [:]

  public init(events: Events, journal: Journal, history: History, modelGuard: ModelGuard) {
    self.events = events
    self.journal = journal
    self.history = history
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
    add(Dictation(number: number, cleanup: choices.cleanup))
  }

  /// Stop live edits immediately. The microphone can still send the last syllable before it closes.
  func stopPreviews(_ number: Int) {
    guard let last = dictations.indices.last, dictations[last].number == number else { return }
    dictations[last].previewsStopped = true
  }

  var bufferFull: Bool { (dictations.last?.unsaved.count ?? 0) >= Self.unsavedLimit }

  public func add(_ samples: [Float], rate: Double, to number: Int) {
    guard let last = dictations.indices.last, dictations[last].number == number else { return }
    // When nothing can be kept for a minute, the rest is lost. The journal must not get sound with a hole.
    guard !bufferFull else { return }
    let resampler = dictations[last].resampler ?? Resampler(from: rate)
    dictations[last].resampler = resampler
    dictations[last].unsaved += resampler.convert(samples)
    // For every piece, iOS writes far more than its sound. A guess needs as much anyway.
    guard dictations[last].unsaved.count >= Self.step else { return }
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
    dictations[last].resampler = nil
    updateWait()
    read()
  }

  /// The operator does not want this text. Its sound is gone for good.
  public func cancel(_ number: Int) {
    guard let last = dictations.last, last.number == number else { return }
    if last.stored > 0 {
      journal.finish(last.id)
      Task { await recognizer.forget(last.id) }
    }
    end(last, .dropped)
  }

  /// Looks for sound that nobody takes care of, for example because iOS has ended its process. Call this every few seconds.
  public func readLeftOver() {
    guard model == .ready, dictations.isEmpty else { return }
    for id in journal.leftOver() where tries[id, default: 0] < 3 {
      tries[id, default: 0] += 1
      add(Dictation(id: id, number: 0, cleanup: choices.cleanup, ended: .now))
    }
    read()
  }

  private func add(_ dictation: Dictation) {
    dictations.append(dictation)
    updateWait()
    modelGuard.began(.dictating)
    if renewing == nil {
      renewing = Task { [weak self] in
        while !Task.isCancelled, self?.renew() == true { try? await Task.sleep(for: .seconds(1)) }
      }
    }
  }

  private func updateWait() {
    let oldest = dictations.lazy.compactMap(\.ended).first
    waitsSince = oldest.map { Date.now - (ContinuousClock.now - $0) / .seconds(1) }
  }

  /// Another process reads sound that nobody has touched for 10 s. This sound is not left behind, it only waits.
  private func renew() -> Bool {
    guard !dictations.isEmpty else {
      renewing = nil
      return false
    }
    // The model can be loading or unavailable for minutes. Expire unsaved audio independently of it.
    var expired: [Dictation] = []
    for place in dictations.indices {
      if let ended = dictations[place].ended, !dictations[place].unsaved.isEmpty {
        save(place)
        if let error = dictations[place].problem, ContinuousClock.now - ended >= patience {
          log("text.failed", dictations[place], ["reason": .text("\(error)")])
          expired.append(dictations[place])
        }
      }
      journal.renew(dictations[place].id)
    }
    for dictation in expired {
      let id = dictation.id
      Task { [recognizer] in await recognizer.forget(id) }
      end(dictation, journal.needsText(id) ? .unsaved : .dropped)
    }
    read()
    return true
  }

  private func end(_ dictation: Dictation, _ outcome: Outcome) {
    guard let place = dictations.firstIndex(where: { $0.id == dictation.id }) else { return }
    dictations.remove(at: place)
    switch outcome {
    case .failed: break  // keep the retry count for this file
    default: tries[dictation.id] = nil
    }
    updateWait()
    if case .text = outcome { modelGuard.completed(.dictating) } else { modelGuard.cancelled(.dictating) }
    onEnd(dictation.number, outcome)
  }

  // MARK: Reading

  /// One read at a time, the oldest dictation first.
  private func read() {
    guard !isReading, model == .ready, let next = dictations.first else { return }
    if next.ended != nil {
      // Without its end, the text would look whole. `renew` retries the save or reports its failure.
      guard next.unsaved.isEmpty else { return }
    } else {
      let isWorthIt = next.stored - next.read >= (next.read == 0 ? Self.first : Self.step)
      guard isWorthIt, !next.previewsStopped, next.problem == nil, modelGuard.hasRoomForRead() else { return }
    }
    isReading = true
    Task {
      // Stop may have arrived or a save may have failed since this task was queued.
      if let current = dictations.first, current.id == next.id, current.ended == next.ended {
        await readBatch(current)
      }
      isReading = false
      read()
    }
  }

  /// Only the first dictation can be in the recognizer. A cancel can remove it at any suspension point.
  private func readBatch(_ next: Dictation) async {
    let id = next.id
    do {
      if let problem = next.problem { throw problem }
      let sound = try journal.sound(of: id, from: next.read, count: Parakeet.maxSamples)
      // An older process can wake up after the journal file was replaced. Never spin at EOF or publish a prefix.
      if next.number != 0, sound.count < min(Parakeet.maxSamples, next.stored - next.read) {
        // A preview error can be retried at Stop. Only the original writer knows the final length.
        guard next.ended != nil else { throw CocoaError(.fileReadCorruptFile) }
        // A frozen process may have appended to a new file after the real text was stored.
        let incomplete = journal.needsText(id)
        if incomplete { try journal.setAsideIncompleteSound(id) }
        await recognizer.forget(id)
        return end(next, incomplete ? .unsaved : .dropped)
      }
      dictations[0].read += sound.count
      dictations[0].loudest = max(next.loudest, Sound.loudestLevel(in: sound[...]))
      let dictation = dictations[0]
      if dictation.ended == nil {
        try await guess(dictation, adding: sound)
      } else {
        let isLast = dictation.number == 0 ? sound.count < Parakeet.maxSamples : dictation.read >= dictation.stored
        if let heard = try await finalBatch(id, adding: sound, isLast: isLast) {
          let text = await Self.clean(heard, dictation.cleanup)
          guard dictations.first?.id == id else { return }
          try deliver(text, heard: heard, for: dictation)
        }
      }
    } catch {
      await recognizer.forget(id)
      guard dictations.first?.id == id else { return }
      if next.ended == nil {
        // Stop feeding a failing reader. Replay from the journal once the microphone has closed.
        dictations[0].previewsStopped = true
        dictations[0].read = 0
      } else {
        log("text.failed", dictations[0], ["reason": .text("\(error)")])
        if !journal.needsText(id) { return end(next, .dropped) }
        end(next, .failed(error))
      }
    }
  }

  private func guess(_ dictation: Dictation, adding sound: [Float]) async throws {
    let start = ContinuousClock.now
    let heard = try await recognizer.guess(dictation.id, adding: sound)
    let slowestRead = max(dictation.slowestRead, ContinuousClock.now - start)
    let text = await Self.clean(heard, dictation.cleanup)
    guard dictations.first?.id == dictation.id else { return }
    dictations[0].slowestRead = slowestRead
    if dictations[0].ended == nil, !dictations[0].previewsStopped, !text.isEmpty {
      onGuess(dictation.number, dictation.id, text)
    }
  }

  /// Only the process that won the journal write may deliver the result.
  private func deliver(_ text: String, heard: String, for dictation: Dictation) throws {
    let id = dictation.id
    guard try journal.store(text, for: id) else { return end(dictation, .dropped) }
    if text.isEmpty {
      journal.finish(id)
    } else {
      history.add(History.Entry(id: id, text: text, model: name))
    }
    let words = Self.words(text)
    log("text.ready", dictation, ["words": .number(words), "cleaned": .number(Self.words(heard) - words)])
    end(dictation, text.isEmpty ? .nothingHeard : .text(id, text))
  }

  /// Not on the main thread: an entry in the dictionary goes over the whole text.
  @concurrent nonisolated private static func clean(_ text: String, _ cleanup: Cleanup) async -> String { cleanup.clean(text) }

  nonisolated private static func words(_ text: String) -> Double { Double(text.split(separator: " ").count) }

  /// A failed read retains its input. Retry in place before fetching any more audio.
  private func finalBatch(_ id: UUID, adding sound: [Float], isLast: Bool) async throws -> String? {
    func consume(_ samples: [Float]) async throws -> String? {
      if isLast { return try await recognizer.finish(id, adding: samples) }
      try await recognizer.advance(id, adding: samples)
      return nil
    }
    do {
      return try await consume(sound)
    } catch {
      guard dictations.first?.id == id else { throw error }
      do {
        return try await consume([])
      } catch {
        await recognizer.unload()
        model = .unknown
        throw error
      }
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
