import Foundation
import Synchronization

/// Decides whether the speech model may be loaded and used. There is one guard per process.
///
/// iOS ends a keyboard without warning when it takes too much memory. The model fits only because it lies on the Neural
/// Engine, which iOS does not count. So the guard measures first, and leaves a note in case iOS ends the keyboard.
public final class ModelGuard: Sendable {
  public enum Refusal: Error, Equatable {
    /// MB that iOS allows this process.
    case limitTooLow(Double)
    /// MB that are left.
    case memoryFull(Double)
    /// GB that are free.
    case storageFull(Double)
    /// iOS could not keep the prepared model, and would charge all of it to this process.
    case cacheNotWritable
    /// The model lies in the memory that counts. MB there, and on the Neural Engine.
    case notOnNeuralEngine(grown: Double, neuralEngine: Double)
    /// iOS ended the keyboard twice in a row in this phase.
    case endedTwice(Phase)
  }

  public enum Phase: String, Codable, Sendable { case loading, dictating }

  /// What a keyboard needs at least: MB that iOS allows, MB that are left, and GB of free storage.
  fileprivate static let needed = (limit: 131.0, left: 60.0, storage: 3.0)
  public static var neededStorage: Double { needed.storage }

  /// Loads the model and reads once, if the measurements allow it.
  func load(_ makeReader: () throws -> any SpeechReader) throws -> any SpeechReader {
    let before = memory()
    if let refusal = activity.withLock(\.refusal) ?? refusal(before: Surroundings(before)) { throw refusal }
    began(.loading)
    do {
      let reader = try makeReader()
      _ = try reader.read([Float](repeating: 0, count: Sound.samples(1))[...])
      let after = memory()
      if let refusal = refusal(before, after) {
        activity.withLock { $0.refusal = refusal }
        throw refusal
      }
      completed(.loading)
      return reader
    } catch {
      cancelled(.loading)
      throw error
    }
  }

  /// For a guess while the operator speaks. The text itself is worth the risk.
  func hasRoomForRead() -> Bool { memory().left.map { $0 >= 26 } ?? true }

  // MARK: Measurements

  struct Surroundings: Equatable, Sendable {
    /// MB that iOS allows this process, and what is left of them. Nil in the simulator and on the Mac.
    var limit: Double?
    var left: Double?
    var freeStorage: Double
    var isCacheWritable: Bool

    init(limit: Double?, left: Double?, freeStorage: Double, isCacheWritable: Bool) {
      (self.limit, self.left, self.freeStorage, self.isCacheWritable) = (limit, left, freeStorage, isCacheWritable)
    }

    init(_ memory: Memory, caches: URL = .cachesDirectory) {
      // iOS creates this folder at the first load. Until then, the nearest one above it has to do.
      var folder = PreparedModels.folder(in: caches)
      while !FileManager.default.fileExists(atPath: folder.path) { folder.deleteLastPathComponent() }
      let test = folder.appending(path: "yatyat.test")
      let isWritable = (try? Data([0]).write(to: test)) != nil
      try? FileManager.default.removeItem(at: test)
      self.init(limit: memory.limit, left: memory.left, freeStorage: ModelGuard.freeStorage(folder), isCacheWritable: isWritable)
    }
  }

  /// GB. Without the space that iOS could clear, because it would clear the prepared model, too.
  public static func freeStorage(_ folder: URL = .cachesDirectory) -> Double {
    let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
    return Double(free ?? .max) / 1e9
  }

  /// Here and below: where no limit is known, every measurement is good enough.
  func refusal(before loading: Surroundings, now: Date = .now) -> Refusal? {
    if let phase = pause(now) { return .endedTwice(phase) }
    guard let limit = loading.limit, let left = loading.left else { return nil }
    if limit < Self.needed.limit { return .limitTooLow(limit) }
    if left < Self.needed.left { return .memoryFull(left) }
    if loading.freeStorage < Self.needed.storage, !activity.withLock(\.insists) { return .storageFull(loading.freeStorage) }
    return loading.isCacheWritable ? nil : .cacheNotWritable
  }

  /// Before loading and after the first read. Right after loading, the memory on the Neural Engine can still be low.
  private func refusal(_ before: Memory, _ after: Memory) -> Refusal? {
    let grown = after.used - before.used
    if after.limit == nil || (after.neuralEngine >= 100 && grown < 60) { return nil }
    return .notOnNeuralEngine(grown: grown, neuralEngine: after.neuralEngine)
  }

  // MARK: Endings

  private struct Activity {
    /// Several at once: a dictation can begin while the model loads, or while the one before it is still being read.
    var running: [Phase] = []
    var isHidden = false
    /// Loading showed that the model lies in the wrong place. Trying this again takes long and helps only rarely.
    var refusal: Refusal?
    /// Short storage does not matter.
    var insists = false

    /// What an ending would count for. While the model loads, a dictation only waits for it and is not at fault.
    var phase: Phase? { isHidden ? nil : running.contains(.loading) ? .loading : running.first }

    mutating func end(_ phase: Phase) {
      if let index = running.firstIndex(of: phase) { running.remove(at: index) }
    }
  }

  /// What a process is doing on screen. It takes its entry out itself, so an entry whose process is gone is an ending.
  private struct Entry: Codable {
    var process: pid_t
    var system: String
    var phase: Phase
    var date = Date.now
    /// Nobody knows whether an iPhone tells one app about the processes of another. Only a clear "no" counts.
    var isEnding: Bool { getpgid(process) == -1 && errno == ESRCH }
  }

  private let shared: SharedFolder
  private let system: String
  private let process: pid_t
  private let memory: @Sendable () -> Memory
  private let activity = Mutex(Activity())

  /// Without access to the folder nothing is counted. `system` is iOS version and app build: a change forgives all.
  public init(
    _ shared: SharedFolder, system: String, process: pid_t = getpid(), memory: @escaping @Sendable () -> Memory = Memory.now
  ) {
    self.shared = shared
    self.system = system
    self.process = process
    self.memory = memory
  }

  private var file: URL? { try? shared.folder("endings").appending(path: "keyboard.json") }

  /// How often iOS has ended a keyboard in a row, as far as it matters.
  public var endings: Int { read().count { $0.isEnding } }

  /// After two endings in a row in one phase: that phase, for a day. A wrong clock can have dated them far ahead.
  private func pause(_ now: Date) -> Phase? {
    Dictionary(grouping: read().filter(\.isEnding), by: \.phase).first { _, endings in
      endings.count >= 2 && endings.contains { abs(now.timeIntervalSince($0.date)) < 24 * 60 * 60 }
    }?.key
  }

  /// Call this before every load and every dictation, and `completed` or `cancelled` after it.
  public func began(_ phase: Phase) { change { activity, _ in activity.running.append(phase) } }

  /// It worked, so earlier endings no longer matter. A finished dictation also shows that the model can be loaded.
  public func completed(_ phase: Phase) {
    change { activity, entries in
      activity.end(phase)
      entries = phase == .dictating ? [] : entries.filter { $0.phase == .dictating }
    }
  }

  /// It is over and shows nothing: the operator cancelled, nothing was heard, or there was an error.
  public func cancelled(_ phase: Phase) { change { activity, _ in activity.end(phase) } }

  /// The keyboard was hidden, or its host app is no longer in front. An ending now says nothing about the model.
  public func left() { change { activity, _ in activity.isHidden = true } }
  public func returned() { change { activity, _ in activity.isHidden = false } }

  /// iOS has prepared the model before, and needs no storage for it.
  public func expectsPreparedModel() { activity.withLock { $0.insists = true } }

  /// The operator wants to try again.
  public func forgive() {
    change { activity, entries in
      activity.refusal = nil
      activity.insists = true
      entries = []
    }
  }

  /// Every host app can have its own keyboard process, and they share this file. Two that write at the same moment can
  /// lose an entry, but not break the file.
  private func change(_ edit: (inout Activity, inout [Entry]) -> Void) {
    activity.withLock { activity in
      var entries = read()
      edit(&activity, &entries)
      // Only one keyboard is on screen. Another one that still runs was left, even if iOS froze it before it said so.
      entries.removeAll { $0.process == process || (activity.phase != nil && !$0.isEnding) }
      if let phase = activity.phase { entries.append(Entry(process: process, system: system, phase: phase)) }
      if let file { try? JSONEncoder().encode(entries).write(to: file, options: .atomic) }
    }
  }

  private func read() -> [Entry] {
    guard let file, let all = try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: file)) else { return [] }
    return all.filter { $0.system == system }
  }
}

/// For the operator. The key has room for two short lines.
extension ModelGuard.Refusal: CustomStringConvertible {
  public var description: String {
    switch self {
    case .limitTooLow(let limit): "iOS allows \(Int(limit)) MB of memory, it needs \(Int(ModelGuard.needed.limit))"
    case .memoryFull(let left): "\(Int(left)) MB of memory are free, it needs \(Int(ModelGuard.needed.left))"
    case .storageFull(let free):
      "\(free.formatted(.number.precision(.fractionLength(1)))) GB of storage are free, it needs \(Int(ModelGuard.needed.storage))"
    case .cacheNotWritable: "iOS does not let it keep the speech model"
    case .notOnNeuralEngine(let grown, let neuralEngine):
      "Not on the Neural Engine: \(Int(neuralEngine)) MB there, \(Int(grown)) MB here"
    case .endedTwice(let phase): "iOS ended the keyboard twice while \(phase.rawValue)"
    }
  }
}
