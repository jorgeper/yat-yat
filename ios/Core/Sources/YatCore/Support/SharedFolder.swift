import Foundation

/// The folder that the app and the keyboard share. Without Full Access the keyboard can neither read nor write it.
public struct SharedFolder: Sendable {
  private let locate: @Sendable () -> URL?

  public init(url: URL) { locate = { url } }

  /// The folder Library in the App Group that `SharedFolder` in Info.plist names. iOS makes it when it installs the app,
  /// and a Mac can copy files only to a folder that exists.
  public init(bundle: Bundle = .main) {
    let group = bundle.object(forInfoDictionaryKey: "SharedFolder") as? String ?? ""
    locate = { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "Library") }
  }

  /// A folder inside, created when missing. Nothing in it goes into a backup: it can hold spoken words.
  ///
  /// An error can be temporary: iOS may grant Full Access a moment after the keyboard has started. So ask again later.
  public func folder(_ name: String) throws -> URL {
    guard let url = locate() else { throw CocoaError(.fileNoSuchFile) }
    var folder = url.appending(path: name, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    if values.isExcludedFromBackup != true {
      values.isExcludedFromBackup = true
      try folder.setResourceValues(values)
    }
    return folder
  }
}
