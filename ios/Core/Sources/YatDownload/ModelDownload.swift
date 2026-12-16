import CryptoKit
import Foundation

/// Brings a speech model from the internet into the folder of all models.
///
/// Everything that has arrived stays, also when iOS ends the app. The next download goes on from there. The model gets
/// its final folder in one step, after every file was checked, so whoever finds the folder finds all of the model.
public struct ModelDownload: Sendable {
  public enum Problem: Error, Equatable {
    case answer(Int)
    /// The server has sent something else than models.json promises. Nothing of it stays.
    case wrongFile(String)
  }

  private static let session = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpAdditionalHeaders = ["User-Agent": "fetch"]  // otherwise the name of this app
    configuration.timeoutIntervalForRequest = 30  // without any data
    return URLSession(configuration: configuration)
  }()

  private let model: SpeechModel
  private let unfinished, finished: URL

  public init(_ model: SpeechModel, into folder: URL) {
    self.model = model
    finished = folder.appending(path: model.id)
    unfinished = folder.appending(path: "\(model.id).download")
  }

  public var isFinished: Bool { FileManager.default.fileExists(atPath: finished.path) }

  /// Bytes that are there, from this download or an earlier one.
  public var arrived: Int { isFinished ? model.bytes : model.files.reduce(0) { $0 + min(size($1), $1.bytes) } }

  /// Runs until the model is there. `progress` gets the bytes that are there so far.
  public func run(progress: @escaping @Sendable (Int) -> Void) async throws {
    guard !isFinished else { return }
    for file in model.files {
      // A connection can break at any time. As long as something arrives in between, another try is worth it.
      var before = -1
      while size(file) < file.bytes {
        do {
          try await receive(file, progress)
        } catch let error as URLError where error.code != .cancelled && size(file) > before {
          before = size(file)
          try await Task.sleep(for: .seconds(1))
        }
      }
      try check(file)
    }
    try FileManager.default.moveItem(at: unfinished, to: finished)
  }

  /// Asks for the part that is missing and appends it.
  private func receive(_ file: SpeechModel.File, _ progress: @escaping @Sendable (Int) -> Void) async throws {
    var request = URLRequest(url: model.source.appending(path: file.source))
    let start = size(file), others = arrived - start
    if start > 0 { request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range") }
    let output = try open(file), task = Self.session.dataTask(with: request)
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { done in
        task.delegate = Receiver(output, start: start, done: done) { progress(others + $0) }
        task.resume()
      }
    } onCancel: {
      task.cancel()
    }
    if size(file) < file.bytes { throw URLError(.networkConnectionLost) }
  }

  private func check(_ file: SpeechModel.File) throws {
    let input = try FileHandle(forReadingFrom: place(file))
    defer { try? input.close() }
    var hash = SHA256()
    while let piece = try input.read(upToCount: 1 << 20), !piece.isEmpty { hash.update(data: piece) }
    guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == file.sha256 else {
      try FileManager.default.removeItem(at: place(file))
      throw Problem.wrongFile(file.path)
    }
  }

  // MARK: Files

  private func place(_ file: SpeechModel.File) -> URL { unfinished.appending(path: file.path) }

  private func size(_ file: SpeechModel.File) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: place(file).path))?[.size] as? Int) ?? 0
  }

  private func open(_ file: SpeechModel.File) throws -> FileHandle {
    let place = place(file)
    if !FileManager.default.fileExists(atPath: place.path) {
      try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: place)
    }
    return try FileHandle(forWritingTo: place)
  }
}

/// Writes every piece into the file as soon as it arrives. The session calls one method at a time.
private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let output: FileHandle
  private let done: CheckedContinuation<Void, any Error>
  private let progress: (Int) -> Void
  /// Bytes in the file.
  private var count: Int
  private var problem: (any Error)?

  init(_ output: FileHandle, start: Int, done: CheckedContinuation<Void, any Error>, progress: @escaping (Int) -> Void) {
    (self.output, count, self.done, self.progress) = (output, start, done, progress)
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    switch status {
    case 206 where count > 0: break
    case 200: count = 0  // the server sends all of it, whatever was asked
    default: problem = ModelDownload.Problem.answer(status)
    }
    attempt { try output.truncate(atOffset: UInt64(count)) }
    completionHandler(problem == nil ? .allow : .cancel)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    attempt { try output.write(contentsOf: data) }
    if problem != nil { return dataTask.cancel() }
    count += data.count
    progress(count)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
    attempt { try output.close() }
    if let error = problem ?? error { done.resume(throwing: error) } else { done.resume() }
  }

  /// The storage can be full, for example.
  private func attempt(_ write: () throws -> Void) {
    guard problem == nil else { return }
    do { try write() } catch { problem = error }
  }
}

/// For the operator.
extension ModelDownload.Problem: CustomStringConvertible {
  public var description: String {
    switch self {
    case .answer(let status): "the server answers with \(status)."
    case .wrongFile(let path): "\(path) is not the file that this app expects. It was deleted."
    }
  }
}
