import Testing
import YatCore

/// The bar that stands in the place of the keys while iOS gets the model ready.
struct ModelWaitTests {
  @Test func growsWithTheTimeAndIsNeverFull() {
    var wait = ModelWait()
    let start = ContinuousClock.now
    var parts: [Double] = []
    for half in 0...300 {
      wait.goOn(now: start + .seconds(0.5) * half)
      parts.append(wait.part(usual: nil))
    }
    #expect(parts.first == 0)
    #expect(abs(parts[55] - 0.5) < 0.001, "half of the usual time is half of the bar")
    #expect((0.87...0.95).contains(parts[110]), "after the usual time it is nearly done")
    #expect(zip(parts, parts.dropFirst()).allSatisfy { $0 < $1 }, "it stands still")
    #expect(parts.last! < 1, "it looks done and is not")
  }

  @Test func theLastTimeCounts() {
    var wait = ModelWait()
    let start = ContinuousClock.now
    for second in 0...20 { wait.goOn(now: start + .seconds(second)) }
    #expect(wait.seconds == 20)
    #expect(wait.part(usual: 40) == 0.5)
  }

  /// As when the operator goes to another app, where Apple's keyboard is open.
  @Test func aFrozenKeyboardMakesNoProgress() {
    var wait = ModelWait()
    let start = ContinuousClock.now
    wait.goOn(now: start)
    wait.goOn(now: start + .seconds(1))
    wait.goOn(now: start + .seconds(600))
    #expect(wait.seconds == 2)
  }
}
