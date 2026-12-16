import Foundation

/// Owns the loaded model and a thread of its own, because the first load after an install can take minutes.
public actor Recognizer {
  private let queue = DispatchSerialQueue(label: "yatyat.recognizer", qos: .userInitiated)
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  private var reader: (any SpeechReader)?
  private var transcripts: [UUID: Transcript] = [:]

  public init() {}

  public func load(_ makeReader: @Sendable () throws -> any SpeechReader) throws {
    reader = nil  // two at once could be too much for a keyboard
    reader = try autoreleasepool { try makeReader() }
  }

  /// The dictations stay, and go on after the next load.
  public func unload() { reader = nil }

  /// Adds sound to a dictation and reads what it has so far. After an error, the sound is still there.
  public func guess(_ id: UUID, adding sound: [Float]) throws -> String {
    transcripts[id, default: Transcript()].append(sound)
    return try transcripts[id]!.guess(with: loadedReader())
  }

  /// Catch up without guessing at the unfinished window. Each failed batch stays here for a single retry.
  func advance(_ id: UUID, adding sound: [Float]) throws {
    transcripts[id, default: Transcript()].append(sound)
    try transcripts[id]!.closeFullWindows(with: loadedReader())
  }

  /// Adds the last sound and returns the whole text. After an error, call it again without new sound.
  public func finish(_ id: UUID, adding sound: [Float]) throws -> String {
    transcripts[id, default: Transcript()].append(sound)
    let text = try transcripts[id]!.finish(with: loadedReader())
    transcripts[id] = nil
    return text
  }

  public func forget(_ id: UUID) { transcripts[id] = nil }

  private func loadedReader() throws -> any SpeechReader {
    guard let reader else { throw RecognizerError.notLoaded }
    return reader
  }
}

public enum RecognizerError: Error { case notLoaded }
