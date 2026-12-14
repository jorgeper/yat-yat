import Accelerate

/// Sound as the speech model wants it: one channel, 16,000 samples a second, values from -1 to 1.
public enum Sound {
  public static let rate = 16_000

  public static func samples(_ seconds: Double) -> Int { Int(seconds * Double(rate)) }
  public static func seconds(_ samples: Int) -> Double { Double(samples) / Double(rate) }

  /// Loudness of consecutive pieces of the sound, as root mean square.
  static func levels(of sound: ArraySlice<Float>, every step: Int) -> [Float] {
    stride(from: sound.startIndex, through: sound.endIndex - step, by: step).map {
      vDSP.rootMeanSquare(sound[$0..<$0 + step])
    }
  }

  /// Parakeet writes "Okay." or "Mm-hmm." for silence and for a piece of a word, so these never reach it.
  ///
  /// The level is for raw sound from an iPhone. Another project measured 0.001 for a quiet room and 0.0019 for a quiet
  /// word. Question Q9 of the design checks it on this phone.
  ///
  /// `room` is how loud the pauses were before. For the noise of a room, Parakeet has written a whole sentence in Spanish.
  static func isSilent(_ sound: ArraySlice<Float>, room: Float = 0) -> Bool {
    sound.count < samples(0.3) || loudestLevel(in: sound) < max(0.0013, room)
  }

  /// Of any 100 ms. A single loud sample, such as a click, counts little.
  static func loudestLevel(in sound: ArraySlice<Float>) -> Float {
    levels(of: sound, every: samples(0.1)).max() ?? 0
  }
}
