import Testing

@testable import YatCore

struct WindowTests {
  /// Sound of this length that is never equally loud for long, with pauses.
  private func sound(_ seconds: Double, pauses: [(at: Double, seconds: Double)] = []) -> [Float] {
    var sound = (0..<Sound.samples(seconds)).map { Float($0 / Sound.samples(0.02) % 2 + 1) * ($0.isMultiple(of: 2) ? 0.1 : -0.1) }
    for pause in pauses {
      for i in Sound.samples(pause.at)..<Sound.samples(pause.at + pause.seconds) { sound[i] *= 0.01 }
    }
    return sound
  }

  private func end(_ sound: [Float]) throws -> Double { Sound.seconds(try #require(Window.cut(in: sound[...])).end) }

  @Test func soundThatFitsIntoOneReadStaysWhole() {
    #expect(Window.cut(in: sound(14.5)[...]) == nil)
  }

  @Test func endsInTheMiddleOfTheLongestPause() throws {
    let end = try end(sound(20, pauses: [(9, 0.4), (11, 0.8), (13, 0.5)]))
    #expect(abs(end - 11.4) < 0.05)
  }

  /// The pauses here reach 0.002, and the voice begins at 0.1.
  @Test func theRoomLiesBetweenThePausesAndTheVoice() throws {
    let room = try #require(Window.cut(in: sound(20, pauses: [(9, 2)])[...])).room
    #expect((0.002..<0.1).contains(room))
  }

  /// A window that ends early makes more reads, and the model knows less of what was said before.
  @Test func doesNotEndBeforeEightSeconds() throws {
    let end = try end(sound(20, pauses: [(3, 2), (10, 0.3)]))
    #expect(abs(end - 10.15) < 0.05)
  }

  /// A short gap is part of a word, such as the one before a "t".
  @Test func endsAtTheQuietestPlaceWhenNobodyPauses() throws {
    var sound = sound(20, pauses: [(9, 0.1), (12, 0.1)])
    for i in Sound.samples(10.4)..<Sound.samples(10.5) { sound[i] *= 0.001 }
    #expect(abs(try end(sound) - 10.45) < 0.05)
  }

  @Test func neverEndsLaterThanOneReadCanTake() throws {
    #expect(try end(sound(40, pauses: [(14.6, 3)])) <= 14.5)
    #expect(try end(sound(40)) <= 14.5)
  }
}
