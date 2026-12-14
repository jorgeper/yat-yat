import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import YatDownload

struct ModelDownloadTests {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let small = Data("words".utf8)
  /// More than is written in one piece.
  private let large = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ ($0 >> 8)) })

  @Test func bringsAllFiles() async throws {
    let server = try await TestServer { [small, large] in .file($0.path == "/model/b.bin" ? large : small) }
    let download = download(from: server)
    #expect(!download.isFinished)
    #expect(download.arrived == 0)
    let seen = Mutex<[Int]>([])
    try await download.run { bytes in seen.withLock { $0.append(bytes) } }
    #expect(download.isFinished)
    try expectTheModel()
    #expect(seen.withLock { $0 == $0.sorted() && $0.first == 5 && $0.last == 3_000_005 })
    #expect(server.requests.map(\.path) == ["/model/a.txt", "/model/b.bin"])
    #expect(Set(server.requests.map(\.agent)) == ["fetch"], "it says more about the operator than it has to")
  }

  @Test func goesOnWhereTheConnectionBroke() async throws {
    let server = try await TestServer { [small, large] in
      $0.path == "/model/a.txt" ? .file(small) : $0.start == nil ? .part(large, 1_200_000) : .file(large)
    }
    try await download(from: server).run { _ in }
    try expectTheModel()
    expectResumed(server.requests.map(\.start), after: 2)
  }

  /// iOS has ended the app, or the operator has stopped the download.
  @Test func goesOnAfterAStop() async throws {
    let broken = try await TestServer { [small, large] in
      $0.path == "/model/a.txt" ? .file(small) : $0.start == nil ? .part(large, 1_200_000) : .status(503)
    }
    await #expect(throws: ModelDownload.Problem.answer(503)) { try await download(from: broken).run { _ in } }
    #expect(!download(from: broken).isFinished)
    let arrived = download(from: broken).arrived
    #expect((6...1_200_005).contains(arrived))

    let server = try await TestServer { [large] _ in .file(large) }
    try await download(from: server).run { _ in }
    try expectTheModel()
    #expect(server.requests.map(\.start) == [arrived - 5], "it asks for something that is already there")
  }

  @Test func aServerThatSendsEverythingAgain() async throws {
    let server = try await TestServer { [small, large] in
      $0.path == "/model/a.txt" ? .file(small) : $0.start == nil ? .part(large, 1_200_000) : .whole(large)
    }
    try await download(from: server).run { _ in }
    try expectTheModel()
  }

  @Test(arguments: ["wordz", "word", "words and more"])
  func refusesWhatIsNotTheFile(sent: String) async throws {
    let server = try await TestServer { _ in .file(Data(sent.utf8)) }
    await #expect(throws: (any Error).self) { try await download(from: server).run { _ in } }
    #expect(!download(from: server).isFinished)
    #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "test").path))
  }

  @Test func wrongBytesDoNotStay() async throws {
    let wrong = try await TestServer { _ in .file(Data("wordz".utf8)) }
    await #expect(throws: ModelDownload.Problem.wrongFile("sub/a.txt")) { try await download(from: wrong).run { _ in } }
    #expect(download(from: wrong).arrived == 0)
    let server = try await TestServer { [small, large] in .file($0.path == "/model/b.bin" ? large : small) }
    try await download(from: server).run { _ in }
    try expectTheModel()
  }

  /// Hugging Face sends large files from somewhere else.
  @Test func followsToAnotherAddress() async throws {
    let server = try await TestServer { [small, large] request in
      switch request.path {
      case "/model/a.txt": .file(small)
      case "/model/b.bin": .redirect("/elsewhere")
      default: request.start == nil ? .part(large, 1_200_000) : .file(large)
      }
    }
    try await download(from: server).run { _ in }
    try expectTheModel()
    expectResumed(server.requests.map(\.start), after: 3)
  }

  @Test func givesUpWhenNothingArrives() async throws {
    let server = try await TestServer { [large] _ in .part(large, 0) }
    await #expect(throws: URLError.self) { try await download(from: server).run { _ in } }
    #expect(server.requests.count == 2)
  }

  @Test func canBeStopped() async throws {
    let server = try await TestServer { [small, large] in $0.path == "/model/a.txt" ? .file(small) : .part(large, 1_200_000) }
    let running = Task { try await download(from: server).run { _ in } }
    while server.requests.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
    running.cancel()
    await #expect(throws: (any Error).self) { try await running.value }
    #expect(server.requests.count <= 3)
  }

  /// The list that ships with the app.
  @Test func theRealList() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..")
    let models = try SpeechModel.all(in: root.appending(path: "models.json"))
    #expect(models.first?.id == "ultra", "the default comes first")
    for model in models {
      #expect(model.source.absoluteString.hasSuffix("/"), "the last part would be replaced")
      #expect((600_000_000...640_000_000).contains(model.bytes))
      #expect(Set(model.files.map(\.path)).count == model.files.count)
      let mirror = model.mirrored(at: URL(string: "http://127.0.0.1:1/")!)
      #expect(mirror.source.absoluteString == "http://127.0.0.1:1/\(model.id)/")
      #expect(mirror.files.map(\.source) == model.files.map(\.path))
    }
  }

  // MARK: Helpers

  private func download(from server: TestServer) -> ModelDownload {
    func file(_ path: String, _ source: String, _ data: Data) -> SpeechModel.File {
      .init(path: path, source: source, bytes: data.count, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }
    let model = SpeechModel(
      id: "test", name: "Test", about: "", source: server.url, files: [file("sub/a.txt", "a.txt", small), file("b.bin", "b.bin", large)])
    return ModelDownload(model, into: folder)
  }

  /// The connection broke after 1,200,000 bytes. The last of them can get lost on the way, and on a busy Mac all of them,
  /// which costs one more try.
  private func expectResumed(_ starts: [Int?], after count: Int) {
    #expect(starts.prefix(count) == Array(repeating: nil, count: count)[...])
    #expect(starts.count > count && (1...1_200_000).contains(starts.last.flatMap(\.self) ?? 0), "\(starts)")
  }

  private func expectTheModel() throws {
    #expect(try Data(contentsOf: folder.appending(path: "test/sub/a.txt")) == small)
    #expect(try Data(contentsOf: folder.appending(path: "test/b.bin")) == large)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["test"])
  }
}
