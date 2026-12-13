import AVFAudio

/// Turns recorded sound into the 16,000 samples a second that the speech model wants. It works piece by piece, and the
/// pieces of one recording fit together. It keeps the last 2 ms or less, which nobody misses.
final class Resampler {
  /// Of a longer piece, the converter would keep up to a quarter of a second until the next one comes.
  private static let longestPiece = 2_048

  private let converter: AVAudioConverter

  init(from rate: Double) {
    func mono(_ rate: Double) -> AVAudioFormat { AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)! }
    converter = AVAudioConverter(from: mono(rate), to: mono(Double(Sound.rate)))!
  }

  func convert(_ samples: [Float]) -> [Float] {
    stride(from: 0, to: samples.count, by: Self.longestPiece).flatMap { convert(samples[$0...].prefix(Self.longestPiece)) }
  }

  private func convert(_ piece: ArraySlice<Float>) -> [Float] {
    let input = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: AVAudioFrameCount(piece.count))!
    input.frameLength = input.frameCapacity
    piece.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
    nonisolated(unsafe) var next: AVAudioPCMBuffer? = input

    let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 8_192)!
    converter.convert(to: output, error: nil) { _, status in
      defer { next = nil }  // it asks again, and then there is nothing more for now
      status.pointee = next == nil ? .noDataNow : .haveData
      return next
    }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
  }
}
