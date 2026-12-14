import CoreML
import Foundation

/// Parakeet TDT 0.6B in Apple's Core ML format. One read turns up to 15 s of sound into words.
///
/// Not thread safe: one owner reads at a time, see `Recognizer`.
public final class Parakeet: SpeechReader {
  /// The encoder always takes 15 s. The last half second stays silent: that lowers the word errors in 5.4 hours of
  /// recordings from 2.16 to 2.11 %.
  public static let maxSamples = encoderSamples - endSilence

  private static let encoderSamples = 15 * Sound.rate
  private static let endSilence = Sound.samples(0.5)
  private static let samplesPerFrame = 1_280
  private static let hiddenSize = 1_024
  private static let decoderStateShape = [2, 1, 640]
  /// The decoder may write several pieces at one point in time. More than this means it is stuck.
  private static let maxPiecesPerFrame = 10

  private let preprocessor, encoder, decoder, joint: MLModel
  private let pieces: [Int: String]
  /// What the joint model says when nothing more was spoken at this point. It follows the last piece.
  private var blank: Int { pieces.count }

  public init(folder: URL) throws {
    func load(_ name: String, _ units: MLComputeUnits) throws -> MLModel {
      let configuration = MLModelConfiguration()
      configuration.computeUnits = units
      return try MLModel(contentsOf: folder.appending(path: name), configuration: configuration)
    }
    let raw = try JSONDecoder().decode(
      [String: String].self, from: Data(contentsOf: folder.appending(path: ModelFile.vocabulary)))
    pieces = Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in Int(key).map { ($0, value) } })
    // Never the graphics chip, because iOS charges its memory to the keyboard.
    #if targetEnvironment(simulator)
      let units = MLComputeUnits.cpuOnly
    #else
      let units = MLComputeUnits.cpuAndNeuralEngine
    #endif
    preprocessor = try load(ModelFile.preprocessor, .cpuOnly)
    encoder = try load(ModelFile.encoder, units)
    decoder = try load(ModelFile.decoder, units)
    joint = try load(ModelFile.joint, units)
  }

  public func read(_ sound: ArraySlice<Float>) throws -> [Word] {
    precondition(sound.count <= Self.maxSamples)
    guard !sound.isEmpty else { return [] }
    // Core ML leaves temporary objects behind. A prototype without this pool grew by 0.8 MB with every read.
    return try autoreleasepool { Self.spoken(try words(from: decode(encode(sound))), in: sound.count) }
  }

  /// The model sometimes makes up a word for the silence behind the sound. A real one starts at most a frame late.
  /// In 2,829 recordings that were cut inside a sentence, this drops 124 words, of which 110 were made up.
  static func spoken(_ words: [Word], in samples: Int) -> [Word] { words.filter { $0.start < samples + samplesPerFrame } }

  // MARK: - Sound to features

  private struct Features {
    let values: MLMultiArray
    let frames: Int
  }

  private func encode(_ sound: ArraySlice<Float>) throws -> Features {
    let samples = try MLMultiArray(shape: [1, Self.encoderSamples as NSNumber], dataType: .float32)
    samples.withUnsafeMutableBufferPointer(ofType: Float.self) { target, _ in
      let end = target.update(fromContentsOf: sound)
      target[end...].update(repeating: 0)
    }
    let mel = try preprocessor.prediction(from: [
      "audio_signal": samples, "audio_length": MLMultiArray(int: sound.count + Self.endSilence, shape: [1]),
    ])
    let encoded = try encoder.prediction(from: [
      "mel": try mel.array("mel"), "mel_length": try mel.array("mel_length"),
    ])
    return Features(
      values: try encoded.array("encoder"), frames: try encoded.array("encoder_length")[0].intValue)
  }

  // MARK: - Features to pieces

  private struct Piece {
    let id: Int
    let frame: Int
  }

  /// What the decoder remembers of the pieces so far.
  private struct DecoderState {
    var output, h, c: MLMultiArray
  }

  private func decode(_ features: Features) throws -> [Piece] {
    let empty = try MLMultiArray(zeros: Self.decoderStateShape)
    var state = try remember(blank, h: empty, c: empty)
    var written: [Piece] = []
    var frame = 0
    var piecesHere = 0
    let step = try MLMultiArray(zeros: [1, Self.hiddenSize, 1])

    while frame < features.frames {
      features.values.copyFrame(frame, to: step)
      let next = try joint.prediction(from: ["encoder_step": step, "decoder_step": state.output])
      let id = try next.array("token_id")[0].intValue
      var advance = try next.array("duration")[0].intValue
      if id == blank {
        advance = max(advance, 1)
      } else {
        written.append(Piece(id: id, frame: frame))
        state = try remember(id, h: state.h, c: state.c)
        piecesHere += 1
        if advance == 0, piecesHere == Self.maxPiecesPerFrame { advance = 1 }
      }
      if advance > 0 { piecesHere = 0 }
      frame += advance
    }
    return written
  }

  private func remember(_ id: Int, h: MLMultiArray, c: MLMultiArray) throws -> DecoderState {
    let result = try decoder.prediction(from: [
      "targets": MLMultiArray(int: id, shape: [1, 1]), "target_length": MLMultiArray(int: 1, shape: [1]),
      "h_in": h, "c_in": c,
    ])
    return DecoderState(output: try result.array("decoder"), h: try result.array("h_out"), c: try result.array("c_out"))
  }

  // MARK: - Pieces to words

  /// A piece that starts with a space starts a new word. Pieces such as `<unk>` are never text.
  private func words(from written: [Piece]) -> [Word] {
    var words: [Word] = []
    for piece in written {
      guard let text = pieces[piece.id], !text.hasPrefix("<") else { continue }
      let time = piece.frame * Self.samplesPerFrame
      if let last = words.indices.last, !text.hasPrefix(" ") {
        words[last].text += text
        words[last].end = time
      } else {
        words.append(Word(text: String(text.drop { $0 == " " }), start: time, end: time))
      }
    }
    return words.filter { !$0.text.isEmpty }
  }
}

/// The files of an installed model. Every model has the same names, whatever its download calls them.
public enum ModelFile {
  public static let preprocessor = "Preprocessor.mlmodelc"
  public static let encoder = "Encoder.mlmodelc"
  public static let decoder = "Decoder.mlmodelc"
  public static let joint = "Joint.mlmodelc"
  public static let vocabulary = "vocabulary.json"
}

// MARK: - Core ML helpers

extension MLModel {
  fileprivate func prediction(from inputs: [String: MLMultiArray]) throws -> MLFeatureProvider {
    try prediction(from: MLDictionaryFeatureProvider(dictionary: inputs))
  }
}

extension MLFeatureProvider {
  fileprivate func array(_ name: String) throws -> MLMultiArray {
    guard let value = featureValue(for: name)?.multiArrayValue else { throw ParakeetError.missingOutput(name) }
    return value
  }
}

public enum ParakeetError: Error, Equatable {
  /// The files are not a Parakeet model that this code knows.
  case missingOutput(String)
}

extension MLMultiArray {
  fileprivate convenience init(zeros shape: [Int]) throws {
    try self.init(shape: shape as [NSNumber], dataType: .float32)
    withUnsafeMutableBufferPointer(ofType: Float.self) { values, _ in values.update(repeating: 0) }
  }

  fileprivate convenience init(int value: Int, shape: [Int]) throws {
    try self.init(shape: shape as [NSNumber], dataType: .int32)
    self[0] = value as NSNumber
  }

  /// Copies one column of a `[1, hidden, frames]` array. Core ML may pad both axes, so strides matter.
  fileprivate func copyFrame(_ frame: Int, to target: MLMultiArray) {
    let stride = strides.map(\.intValue)
    withUnsafeBufferPointer(ofType: Float.self) { source in
      target.withUnsafeMutableBufferPointer(ofType: Float.self) { values, targetStride in
        for i in 0..<target.shape[1].intValue {
          values[i * targetStride[1]] = source[i * stride[1] + frame * stride[2]]
        }
      }
    }
  }
}
