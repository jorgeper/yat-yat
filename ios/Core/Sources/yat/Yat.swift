import AVFAudio
import Foundation
import YatCore

/// Command-line tool for the Mac. It reads recordings with the same code as the keyboard.
@main struct Yat {
  private static let usage = """
    usage: yat read <model folder> <recording>...
           yat score <model folder> <list> <highest word errors in percent> [only every n-th recording]
           yat replay <model folder> <list> [only every n-th recording]
    A list has one line per recording: its file or files, separated by commas, then a tab and the words in it.
    """

  static func main() async throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    switch (arguments.first, arguments.count) {
    case ("read", 3...):
      try read(arguments[2...], with: Parakeet(folder: URL(filePath: arguments[1])))
    case ("score", 4...5):
      let recordings = try Recording.list(arguments[2], every: arguments.dropFirst(4).first)
      try Score(limit: Double(arguments[3])!).run(recordings, with: Parakeet(folder: URL(filePath: arguments[1])))
    case ("replay", 3...4):
      let recordings = try Recording.list(arguments[2], every: arguments.dropFirst(3).first)
      try await Replay().run(recordings, model: URL(filePath: arguments[1]))
    default:
      print(usage)
      exit(64)
    }
  }

  /// Prints a result, and ends with an error when it is above a limit. Without any recording, no comparison is true.
  static func report(_ result: String, passes: Bool) {
    print(passes ? result : "error: " + result)
    if !passes { exit(1) }
  }

  private static func read(_ files: ArraySlice<String>, with reader: Parakeet) throws {
    for file in files {
      let sound = try Recording.load(URL(filePath: file))
      var transcript = Transcript()
      transcript.append(sound)
      let start = ContinuousClock.now
      let text = try transcript.finish(with: reader)
      let time = (ContinuousClock.now - start) / .milliseconds(1)
      print("\(file), \(Int(Sound.seconds(sound.count))) s, read in \(Int(time)) ms\n\(text)")
    }
  }
}

/// A recording whose words are known.
struct Recording {
  var files: [URL]
  var text: String

  func sound() throws -> [Float] { try files.flatMap(Self.load) }

  static func list(_ path: String, every step: String?) throws -> [Recording] {
    let list = URL(filePath: path)
    let lines = try String(contentsOf: list, encoding: .utf8).split(separator: "\n")
    return stride(from: 0, to: lines.count, by: step.map { Int($0)! } ?? 1).map {
      let parts = lines[$0].split(separator: "\t")
      let files = parts[0].split(separator: ",").map { list.deletingLastPathComponent().appending(path: String($0)) }
      return Recording(files: files, text: String(parts[1]))
    }
  }

  /// Any file that macOS can play, converted to what the model wants.
  static func load(_ file: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: file)
    let wanted = AVAudioFormat(standardFormatWithSampleRate: Double(Sound.rate), channels: 1)!
    let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: input)
    let seconds = Double(file.length) / file.processingFormat.sampleRate
    let output = AVAudioPCMBuffer(pcmFormat: wanted, frameCapacity: AVAudioFrameCount(Sound.samples(seconds) + 1_024))!  // rounding
    var given = false
    var problem: NSError?
    AVAudioConverter(from: file.processingFormat, to: wanted)!.convert(to: output, error: &problem) { _, status in
      status.pointee = given ? .endOfStream : .haveData
      defer { given = true }
      return given ? nil : input
    }
    if let problem { throw problem }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
  }
}
