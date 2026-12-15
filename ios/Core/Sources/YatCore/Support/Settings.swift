import Foundation

/// What the operator has chosen. The app writes it, and the keyboard reads it.
@dynamicMemberLookup
public struct Settings: Sendable {
  /// How large the keys are, and all that is there while somebody speaks. `system` is the size of Apple's keyboard, and the
  /// others are a part of that or more.
  public enum Size: String, CaseIterable, Codable, Sendable { case smaller, system, larger }
  /// Which keys there are, and how they share the row: all of them, the widest key for dictating with the others on a
  /// second page, or all without the one for emoji.
  public enum Layout: String, CaseIterable, Codable, Sendable { case all, pages, noEmoji }

  public struct Values: Encodable, Equatable, Sendable {
    /// Whether the app has the permission for the microphone. It counts for the keyboard, too.
    public var mayUseMicrophone = false
    /// The folder of the speech model.
    public var model = "v3"
    /// The words appear in the keyboard while somebody speaks, and go into the text field at the end. Otherwise they go
    /// there at once.
    public var showsPreview = false
    /// The microphone is open before anybody taps, for a few seconds. Otherwise a dictation starts about a second after
    /// the tap.
    public var keepsMicrophoneReady = true
    public var size = Size.system
    public var layout = Layout.all
    /// The ID of what moves while somebody speaks.
    public var effect = "ribbon"
    public var fillers = Cleanup.fillers
    public var collapsesRepeats = true
    public var dictionary: [Cleanup.Entry] = []
    /// Whether the last texts stay on the iPhone, for the app to show them.
    public var keepsHistory = true

    public init() {}

    public var cleanup: Cleanup {
      Cleanup(fillers: fillers, stutters: collapsesRepeats ? Cleanup.stutters : [], dictionary: dictionary)
    }
  }

  private let shared: SharedFolder

  public init(_ shared: SharedFolder) { self.shared = shared }

  /// Nil while iOS does not let this process read them.
  public func read() -> Values? {
    guard let file else { return nil }
    guard FileManager.default.fileExists(atPath: file.path) else { return Values() }
    return (try? Data(contentsOf: file)).map { (try? JSONDecoder().decode(Values.self, from: $0)) ?? Values() }
  }

  /// One of the values. Reading it opens the file.
  public subscript<Value>(dynamicMember path: WritableKeyPath<Values, Value>) -> Value {
    get { (read() ?? Values())[keyPath: path] }
    nonmutating set {
      guard let file, var values = read() else { return }
      values[keyPath: path] = newValue
      try? JSONEncoder().encode(values).write(to: file, options: .atomic)
    }
  }

  private var file: URL? { try? shared.folder("settings").appending(path: "settings.json") }
}

extension Settings.Values: Decodable {
  /// In the file, they have the names of Yat Yat's settings, because both shall become one project. Yat Yat does not have the
  /// first four.
  private enum CodingKeys: String, CodingKey {
    case mayUseMicrophone, model, keepsMicrophoneReady, layout, dictionary
    case showsPreview = "live_transcription"
    case size = "overlay_size", effect = "overlay_effect"
    case fillers = "filler_words", collapsesRepeats = "collapse_repeats", keepsHistory = "keep_history"
  }

  /// A value that is missing or makes no sense gets its standard, and the others stay.
  public init(from decoder: any Decoder) throws {
    self.init()
    let file = try decoder.container(keyedBy: CodingKeys.self)
    func read<Value: Decodable>(_ key: CodingKeys, _ value: inout Value) {
      if let found = try? file.decode(Value.self, forKey: key) { value = found }
    }
    read(.mayUseMicrophone, &mayUseMicrophone)
    read(.model, &model)
    read(.showsPreview, &showsPreview)
    read(.keepsMicrophoneReady, &keepsMicrophoneReady)
    read(.size, &size)
    read(.layout, &layout)
    read(.effect, &effect)
    read(.fillers, &fillers)
    read(.collapsesRepeats, &collapsesRepeats)
    read(.dictionary, &dictionary)
    read(.keepsHistory, &keepsHistory)
  }
}
