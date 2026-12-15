import Observation
import YatCore

/// The settings as the pages show them. Every change goes into the file at once, and only the value that has changed.
@MainActor
@Observable
@dynamicMemberLookup
final class Choices {
  private(set) var values = Settings.Values()
  @ObservationIgnored private let settings: Settings

  init(_ settings: Settings) {
    self.settings = settings
    refresh()
  }

  /// iOS can start the app before it lets it read.
  func refresh() { if let new = settings.read(), new != values { values = new } }

  subscript<Value>(dynamicMember path: WritableKeyPath<Settings.Values, Value>) -> Value {
    get { values[keyPath: path] }
    set {
      values[keyPath: path] = newValue
      settings[dynamicMember: path] = newValue
    }
  }
}
