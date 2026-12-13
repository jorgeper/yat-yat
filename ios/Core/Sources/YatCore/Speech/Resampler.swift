import AVFAudio

/// Turns recorded sound into the 16,000 samples a second that the speech model wants. It works piece by piece, and the
/// pieces of one recording fit together. It keeps the last 2 ms or less, which nobody misses.
final class Resampler {
  private let converter: AVAudioConverter

  init(from rate: Double) {
    func mono(_ rate: Double) -> AVAudioFormat { AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)! }
    converter = AVAudioConverter(from: mono(rate), to: mono(Double(Sound.rate)))!
  }

  func convert(_ samples: [Float]) -> [Float] {
    guard !samples.isEmpty else { return [] }
    let input = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: AVAudioFrameCount(samples.count))!
    input.frameLength = input.frameCapacity
    input.floatChannelData![0].update(from: samples, count: samples.count)
    nonisolated(unsafe) var next: AVAudioPCMBuffer? = input

    let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 4_096)!
    var result: [Float] = []
    while true {
      let state = converter.convert(to: output, error: nil) { _, status in
        defer { next = nil }
        status.pointee = next == nil ? .noDataNow : .haveData
        return next
      }
      result += UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))
      if state != .haveData { return result }
    }
  }
}
