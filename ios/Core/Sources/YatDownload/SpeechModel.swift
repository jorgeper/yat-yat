import Foundation

/// A speech model that can be downloaded, as models.json describes it.
public struct SpeechModel: Decodable, Equatable, Identifiable, Sendable {
  public struct File: Decodable, Equatable, Sendable {
    /// Its place in the folder of the model.
    var path: String
    /// Its address, relative to that of the model.
    var source: String
    var bytes: Int
    /// In hexadecimal.
    var sha256: String
  }

  /// The name of its folder.
  public var id: String
  public var name: String
  /// What it is good at, in a few words.
  public var about: String
  var source: URL
  var files: [File]

  public var bytes: Int { files.reduce(0) { $0 + $1.bytes } }

  public static func all(in list: URL) throws -> [SpeechModel] { try JSONDecoder().decode([SpeechModel].self, from: Data(contentsOf: list)) }

  /// The same files on another server, where they have the names that they get here.
  public func mirrored(at server: URL) -> SpeechModel {
    var copy = self
    copy.source = server.appending(path: id, directoryHint: .isDirectory)
    for i in files.indices { copy.files[i].source = files[i].path }
    return copy
  }
}
