import Foundation

/// What only the keyboard knows, and the app has to show. Without Full Access, iOS does not let the keyboard write it.
public struct KeyboardReport: Codable, Equatable, Sendable {
  /// When the keyboard was last on the screen.
  public var at: Date
  /// Why the chosen model could not be loaded.
  public var modelProblem: String?
  /// Since when the keyboard has been loading the model. After an install or an update of iOS, iOS prepares it first,
  /// and that takes minutes.
  public var loadingSince: Date?
  /// The last model that the keyboard could load, see `ready(_:)`.
  public var readyModel: String?
  /// How long iOS took the last time to get one ready, in seconds.
  public var readyAfter: Double?

  public init(at: Date = .now, modelProblem: String? = nil, loadingSince: Date? = nil, readyModel: String? = nil) {
    (self.at, self.modelProblem, self.loadingSince, self.readyModel) = (at, modelProblem, loadingSince, readyModel)
  }

  /// What iOS has prepared counts only for one version of Yat Yat and one of iOS.
  public static func ready(_ model: String) -> String { "\(model), \(Device.system), \(Device.build)" }

  /// `start`: when the setup was started again, or when the keyboard was last missing from the list.
  public func confirmsFullAccess(since start: Date) -> Bool { at >= start }

  public static func read(from shared: SharedFolder) -> KeyboardReport? {
    (try? Data(contentsOf: file(in: shared))).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
  }

  public func write(to shared: SharedFolder) throws {
    try JSONEncoder().encode(self).write(to: Self.file(in: shared), options: .atomic)
  }

  private static func file(in shared: SharedFolder) throws -> URL {
    try shared.folder("settings").appending(path: "keyboard.json")
  }
}
