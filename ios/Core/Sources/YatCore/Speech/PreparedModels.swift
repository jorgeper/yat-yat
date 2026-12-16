import Foundation

/// What iOS has prepared of the speech models, for the keyboard alone. It is of use only for one version of Yat Yat and one of
/// iOS, and iOS does not delete it: after some installs, an iPhone Duo had about 706 MB that nobody needed. 595 MB of them came
/// from one preparation that was interrupted.
public enum PreparedModels {
  /// Deletes all that nobody can use any more. Call this in the keyboard, before its first load.
  public static func cleanUp() { cleanUp(folder(in: .cachesDirectory), for: "\(Device.system), \(Device.build)") }

  static func cleanUp(_ folder: URL, for version: String) {
    let home = folder.deletingLastPathComponent(), note = home.appending(path: "yatyat.version")
    if (try? String(contentsOf: note, encoding: .utf8)) != version {
      let old = contents(folder)
      // First the note, also before the very first load: what is there without it looks old, and iOS would need another minute.
      do {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try version.write(to: note, atomically: true, encoding: .utf8)
      } catch { return }
      old.forEach(remove)
    }
    let models = contents(folder).flatMap(contents)
    for part in models.flatMap(contents) where isAbandoned(part.lastPathComponent) { remove(part) }
  }

  static func folder(in caches: URL) -> URL {
    let process = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
    return caches.appending(path: "\(process)/com.apple.e5rt.e5bundlecache")
  }

  /// As in "80B7….tmp.1696_4560396608.bundle": process 1696 was at work on it, and does not exist any more.
  static func isAbandoned(_ name: String) -> Bool {
    guard let rest = name.components(separatedBy: ".tmp.").dropFirst().first, let process = pid_t(rest.prefix { $0.isNumber }) else {
      return false
    }
    return getpgid(process) == -1 && errno == ESRCH
  }

  private static func contents(_ folder: URL) -> [URL] {
    (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
  }
  private static func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }
}
