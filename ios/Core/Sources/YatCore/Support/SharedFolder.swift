import Foundation

/// The folder that the app and the keyboard share. Without Full Access the keyboard can neither read nor write it.
public struct SharedFolder: Sendable {
  public let url: URL

  public init(url: URL) { self.url = url }

  /// Nil when the signature lacks the App Group that `SharedFolder` in Info.plist names.
  public init?(bundle: Bundle = .main) {
    guard let group = bundle.object(forInfoDictionaryKey: "SharedFolder") as? String,
      let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    self.url = url
  }

  /// A folder inside, created when missing. Nothing in it goes into a backup: it can hold spoken words.
  public func folder(_ name: String) throws -> URL {
    var folder = url.appending(path: name, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    return folder
  }
}
