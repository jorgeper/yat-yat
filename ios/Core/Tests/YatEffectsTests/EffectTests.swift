import CoreGraphics
import Foundation
import Testing

@testable import YatEffects

@Test func diceRollTheNumbersOfTheOriginal() {
  var dice = Dice(seed: 0x57A2D)
  // From `mulberry` in Yat Yat's src/overlay/effects/types.ts, run with node.
  #expect((0..<3).map { _ in dice.roll() } == [0.06720736576244235, 0.1694784031715244, 0.14962027710862458])
}

@Test func silenceSettlesAlikeAtEveryRate() {
  func smooth(rate: Int) -> Double {
    var ribbon = Ribbon(size: .init(width: 100, height: 30))
    for _ in 0..<rate {
      ribbon.advance(Frame(level: 1, step: 1 / Double(rate), colors: .dark, size: .init(width: 100, height: 30)))
    }
    return Mirror(reflecting: ribbon).descendant("smooth") as! Double
  }
  #expect(abs(smooth(rate: 60) - smooth(rate: 30)) < 1e-9)
}

/// The two cases of `engine-framecap.test.ts` in Yat Yat. After a second without sound, the level is 0.92 to the 60th of
/// what it was, however many pictures were drawn.
@Test(arguments: [30, 60, 120])
func theLevelFallsAlikeAtEveryRate(rate: Int) {
  var engine = EffectEngine(.trace, colors: .dark, size: .init(width: 100, height: 30))
  var level: Double { Mirror(reflecting: engine).descendant("level") as! Double }
  engine.hear(1)
  _ = engine.advance(to: 0)
  #expect(level == 1, "nothing is known yet about the time before")
  for picture in 1...rate { _ = engine.advance(to: Double(picture) / Double(rate)) }
  #expect(abs(level - pow(0.92, 60)) < 1e-9)
}

@Test func atMostSixtyFramesASecond() {
  for (isCalm, frames) in [(false, 60...61), (true, 30...31)] {
    var engine = EffectEngine(.trace, colors: .dark, size: .init(width: 100, height: 30), isCalm: isCalm)
    let drawn = (0...120).filter { engine.advance(to: Double($0) / 120) }.count
    #expect(frames.contains(drawn))
  }
}

/// If the waves went to where they should be, a late picture would be a jump.
@Test func aLatePictureIsAShortHold() {
  var engine = EffectEngine(.ribbon, colors: .dark, size: .init(width: 100, height: 30))
  for time in [5, 5 + 1.0 / 60, 5.2] {
    let isDrawn = engine.advance(to: time)
    #expect(isDrawn)
  }
  let time = Mirror(reflecting: engine).descendant("frame", "time") as! Double
  #expect(abs(time - (1.0 / 60 + 1.0 / 40)) < 1e-9)
}

/// Blocks of 2,048 samples bring one or two levels, 23 times a second, and now and then the main thread is busy.
@Test func aLatePictureDoesNotHoldUpTheVoice() {
  var queue = LevelQueue(), ages: [Double] = [], steps: [Int] = [], made = 0, blocks = 0, time = 0.0
  for picture in 1...1_500 {
    time += picture.isMultiple(of: 50) ? 0.067 : 1.0 / 60
    while Double(blocks + 1) * 2_048 / 48_000 < time {
      blocks += 1
      let count = blocks * 2_048 / 1_600 - made
      queue.add((1...count).map { Double(made + $0) / 30 })  // when it was heard
      made += count
    }
    let taken = queue.take(at: time)
    ages += taken.map { time - $0 }
    if !taken.isEmpty { steps.append(taken.count) }
  }
  #expect(made - ages.count < 3, "levels are lost")
  #expect(ages.sorted()[ages.count / 2] < 0.06)
  #expect(steps.filter { $0 > 1 }.count < steps.count / 10, "the pace is uneven")
}

/// A voice at half of the range, 30 levels a second whatever the blocks are, and the bend of `audio.rs` in Yat Yat.
@Test(arguments: [480, 512, 1_600, 48_000])
func loudnessIsLikeInTheOriginal(block: Int) {
  func levels(_ amplitude: Float) -> [Double] {
    var loudness = Loudness()
    let sound = (0..<48_000).map { $0.isMultiple(of: 2) ? amplitude : -amplitude }
    return stride(from: 0, to: sound.count, by: block).flatMap {
      loudness.levels(of: Array(sound[$0..<min($0 + block, sound.count)]), rate: 48_000)
    }
  }
  for (decibels, level) in [(-100, 0), (-55, 0), (-31.5, 0.6156), (-8, 1), (0, 1)] {
    let found = levels(Float(pow(10, decibels / 20)))
    #expect(found.count == 30)
    #expect(found.allSatisfy { abs($0 - level) < 0.001 }, "\(decibels) dB: \(found[0])")
  }
}
