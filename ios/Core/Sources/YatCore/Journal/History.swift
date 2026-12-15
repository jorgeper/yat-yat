import Foundation

/// The last texts, for the app to show. There are none if the operator has switched that off.
public struct History: Sendable {
  public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var date: Date
    /// The ID of the model that has read it.
    public var model: String

    public init(id: UUID, text: String, date: Date = .now, model: String) {
      (self.id, self.text, self.date, self.model) = (id, text, date, model)
    }
  }

  public static let most = 20
  private let shared: SharedFolder

  public init(_ shared: SharedFolder) { self.shared = shared }

  /// Every text has a file of its own, because several keyboard processes can live at the same time. A text that cannot
  /// be written is left out: nobody waits for it.
  ///
  /// It asks the settings itself. iOS can have frozen this process since the operator switched the history off.
  public func add(_ entry: Entry) {
    guard keepsHistory, let file = try? file(entry.id) else { return }
    try? JSONEncoder().encode(entry).write(to: file, options: .atomic)
    // The app switches the history off first and then clears it. So a text written after the clear sees that here.
    guard keepsHistory else { return remove(entry.id) }
    entries().dropFirst(Self.most).map(\.id).forEach(remove)
  }

  private var keepsHistory: Bool { Settings(shared).read()?.keepsHistory == true }

  /// Newest first.
  public func entries() -> [Entry] {
    let files = try? FileManager.default.contentsOfDirectory(at: shared.folder("history"), includingPropertiesForKeys: nil)
    return (files ?? []).compactMap { file in
      (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }
    .sorted { $0.date > $1.date }
  }

  public func remove(_ id: UUID) { if let file = try? file(id) { try? FileManager.default.removeItem(at: file) } }

  public func clear() { if let folder = try? shared.folder("history") { try? FileManager.default.removeItem(at: folder) } }

  private func file(_ id: UUID) throws -> URL { try shared.folder("history").appending(path: "\(id.uuidString).json") }
}
