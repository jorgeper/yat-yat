import Foundation

/// Small values that the app writes and the keyboard reads.
public struct Settings: Sendable {
  private let shared: SharedFolder

  public init(_ shared: SharedFolder) { self.shared = shared }

  private var file: URL? { try? shared.folder("settings").appending(path: "settings.json") }

  /// Whether the app has the permission for the microphone. It counts for the keyboard, too.
  public var mayUseMicrophone: Bool {
    get { values.mayUseMicrophone ?? false }
    nonmutating set { change { $0.mayUseMicrophone = newValue } }
  }

  private struct Values: Codable {
    var mayUseMicrophone: Bool?
  }

  private var values: Values {
    guard let file, let data = try? Data(contentsOf: file) else { return Values() }
    return (try? JSONDecoder().decode(Values.self, from: data)) ?? Values()
  }

  private func change(_ edit: (inout Values) -> Void) {
    guard let file else { return }
    var values = values
    edit(&values)
    try? JSONEncoder().encode(values).write(to: file, options: .atomic)
  }
}
