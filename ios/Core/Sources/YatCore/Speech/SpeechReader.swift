/// A word and where it was said, in samples from the start of the sound that was read.
public struct Word: Equatable, Sendable {
  public var text: String
  public var start: Int
  public var end: Int

  public init(text: String, start: Int, end: Int) {
    self.text = text
    self.start = start
    self.end = end
  }

  /// Without signs and capital letters.
  var plain: String { Typing.plain(text) }
}

/// Anything that turns at most `Parakeet.maxSamples` of sound into words.
public protocol SpeechReader: AnyObject {
  func read(_ sound: ArraySlice<Float>) throws -> [Word]
}
