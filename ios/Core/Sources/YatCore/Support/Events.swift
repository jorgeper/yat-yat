import Foundation
import os

/// What happened, one line of JSON per event, for the diagnostics in the app and on the Mac.
///
/// Never write dictated text or text from the host app here.
public final class Events: Sendable {
  public enum Value: Encodable, Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral {
    case text(String)
    case number(Double)
    case flag(Bool)

    public init(stringLiteral value: String) { self = .text(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(booleanLiteral value: Bool) { self = .flag(value) }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .text(let text): try container.encode(text)
      case .number(let number): try container.encode(number)
      case .flag(let flag): try container.encode(flag)
      }
    }
  }

  private static let largestFile = 500_000

  private let file: URL?
  private let queue = DispatchQueue(label: "yatyat.events", qos: .utility)
  private let logger: Logger

  /// `process` is the name of the file: each process writes only its own.
  public init(process: String, in shared: SharedFolder?) {
    logger = Logger(subsystem: "yatyat", category: process)
    file = (try? shared?.folder("events"))?.appending(path: "\(process).jsonl")
    queue.async { [self] in startAgainIfLarge() }
  }

  public func log(_ name: String, _ values: [String: Value] = [:]) {
    var line = values
    line["event"] = .text(name)
    line["time"] = .text(Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    guard let json = try? encoder.encode(line) else { return }
    logger.notice("\(String(decoding: json, as: UTF8.self), privacy: .public)")
    queue.async { [self] in append(json + Data("\n".utf8)) }
  }

  /// Waits until everything is in the file.
  func flush() { queue.sync {} }

  private func append(_ line: Data) {
    guard let file else { return }
    // iOS can run two keyboard processes. The system appends in one step, so they cannot write over each other.
    let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
    guard descriptor >= 0 else { return }  // without Full Access there is nowhere to write to
    defer { close(descriptor) }
    _ = line.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
  }

  private func startAgainIfLarge() {
    guard let file, let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.largestFile else { return }
    let old = file.deletingPathExtension().appendingPathExtension("old.jsonl")
    try? FileManager.default.removeItem(at: old)
    try? FileManager.default.moveItem(at: file, to: old)
  }
}
