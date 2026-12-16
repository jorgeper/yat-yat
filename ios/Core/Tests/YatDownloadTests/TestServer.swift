import Foundation
import Network
import Synchronization

/// A web server on this Mac that does what a test wants, also what a good server would not do.
final class TestServer: Sendable {
  struct Request: Sendable {
    var path: String
    /// Where the wanted part begins, or nil if all is wanted.
    var start: Int?
    var agent: String
  }

  enum Answer: Sendable {
    /// Sends all of it, or the part that was asked for.
    case file(Data)
    /// Sends all of it, whatever was asked for.
    case whole(Data)
    /// Breaks off after so many bytes.
    case part(Data, Int)
    case redirect(String)
    case status(Int)
  }

  private let listener: NWListener
  private let seen = Mutex<[Request]>([])
  private let answer: @Sendable (Request) -> Answer

  var requests: [Request] { seen.withLock { $0 } }
  var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/model/")! }

  init(_ answer: @escaping @Sendable (Request) -> Answer) async throws {
    self.answer = answer
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    listener = try NWListener(using: parameters)
    listener.newConnectionHandler = { [weak self] in self?.serve($0) }
    await withCheckedContinuation { ready in
      listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
      listener.start(queue: .global())
    }
  }

  deinit { listener.cancel() }

  private func serve(_ connection: NWConnection) {
    connection.start(queue: .global())
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [self] data, _, _, _ in
      let lines = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: "\r\n")
      func value(_ header: String) -> String? {
        lines.first { $0.lowercased().hasPrefix(header + ": ") }.map { String($0.dropFirst(header.count + 2)) }
      }
      let request = Request(
        path: String(lines[0].split(separator: " ")[1]), start: value("range").flatMap { Int($0.dropFirst("bytes=".count).dropLast()) },
        agent: value("user-agent") ?? "")
      seen.withLock { $0.append(request) }
      connection.send(content: reply(to: request), completion: .contentProcessed { _ in connection.cancel() })
    }
  }

  private func reply(to request: Request) -> Data {
    func head(_ status: Int, _ length: Int, _ header: String = "") -> Data {
      Data("HTTP/1.1 \(status) -\r\nContent-Length: \(length)\r\nConnection: close\r\n\(header)\r\n".utf8)
    }
    switch answer(request) {
    case .file(let data):
      guard let start = request.start else { return head(200, data.count) + data }
      return head(206, data.count - start, "Content-Range: bytes \(start)-\(data.count - 1)/\(data.count)\r\n") + data.dropFirst(start)
    case .whole(let data): return head(200, data.count) + data
    case .part(let data, let count):
      let start = request.start ?? 0
      let header = request.start == nil ? "" : "Content-Range: bytes \(start)-\(data.count - 1)/\(data.count)\r\n"
      return head(start == 0 ? 200 : 206, data.count - start, header) + data.dropFirst(start).prefix(count)
    case .redirect(let path): return head(302, 0, "Location: \(path)\r\n")
    case .status(let status): return head(status, 0)
    }
  }
}
