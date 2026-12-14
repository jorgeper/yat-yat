import Testing
import UIKit

/// The row of keys, without a dictation behind it.
@MainActor
struct KeyRowTests {
  private let row = KeyRow(hasGlobe: true)

  @Test func cancelTakesThePlaceOfDelete() {
    #expect(shown == ["next keyboard", "hide keyboard", "dictate", "delete", "return"])
    row.isRecording = true
    #expect(shown == ["next keyboard", "hide keyboard", "dictate", "cancel", "return"])
    row.isRecording = false
    #expect(shown == ["next keyboard", "hide keyboard", "dictate", "delete", "return"])
  }

  @Test func withoutAGlobeTheWideKeyIsWider() {
    let other = KeyRow(hasGlobe: false)
    for row in [row, other] { layOut(row) }
    #expect(other.dictate.frame.width == row.dictate.frame.width + 60)
  }

  /// On the narrowest iPhone, too.
  @Test func offersHaveTheirPlace() {
    row.dictate.content = .words(title: "Dictate", detail: "", symbol: "mic.fill")
    row.offer = .undo
    layOut(row)
    #expect(shown == ["next keyboard", "hide keyboard", "dictate", "undo", "delete", "return"])
    #expect(row.dictate.frame.width > 80)
    row.offer = .insert("Good morning, this is a long text that does not fit.")
    layOut(row)
    #expect(shown == ["next keyboard", "hide keyboard", "dictate", "accept", "discard"])
    #expect(row.dictate.frame.width == 60)
    #expect(row.accept.frame.width > 130)
    #expect(row.accept.accessibilityLabel == "Insert. Good morning, this is a long text that does not fit.")
    #expect(labels(in: row.dictate).allSatisfy { $0.isHidden || $0.text?.isEmpty != false }, "half a word beside the symbol")
    row.offer = nil
    layOut(row)
    #expect(shown == ["next keyboard", "hide keyboard", "dictate", "delete", "return"])
    #expect(labels(in: row.dictate).contains { !$0.isHidden && $0.text == "Dictate" })
  }

  /// On the iPhone, somebody tapped twice within 0.2 s, and the dictation was over before it had begun. The second tap of
  /// a quick finger can also hit a key that has just appeared.
  @Test func aQuickSecondTapHitsNothing() async throws {
    layOut(row)
    #expect(hits(row.dictate))
    row.isRecording = true
    layOut(row)
    #expect(!hits(row.dictate) && !hits(row.cancel))
    try await Task.sleep(for: .seconds(0.4))
    #expect(hits(row.dictate) && hits(row.cancel))
    row.isRecording = false
    layOut(row)
    #expect(!hits(row.dictate) && !hits(row.delete))
    try await Task.sleep(for: .seconds(0.4))
    row.offer = .insert("Hello.")
    layOut(row)
    #expect(!hits(row.discard), "the words would be gone for good")
    #expect(hits(row.dictate), "a tap is lost as soon as there is an offer")
  }

  @Test func passesTapsOn() {
    var (taps, accepted) = (0, [KeyRow.Offer]())
    row.onDictate = { taps += 1 }
    row.onAccept = { accepted.append($0) }
    row.dictate.sendActions(for: .touchDown)
    for (offer, key) in [(.undo, row.undo), (.insert("Hello."), row.accept)] as [(KeyRow.Offer, UIButton)] {
      row.offer = offer
      key.sendActions(for: .touchUpInside)
    }
    #expect(taps == 1)
    #expect(accepted == [.undo, .insert("Hello.")])
  }

  @Test func theReturnKeyShowsWhatItDoes() {
    let first = row.newline.configuration?.image
    for (key, symbol) in [(.send, "arrow.up"), (.search, "magnifyingglass"), (.default, "return")] as [(UIReturnKeyType, String)] {
      row.returnKey = key
      #expect(row.newline.configuration?.image == UIImage(systemName: symbol))
    }
    #expect(row.newline.configuration?.image == first)
  }

  @Test func saysWhatItShows() {
    row.dictate.content = .sound(level: 0.5)
    #expect(row.dictate.accessibilityValue == "Listening")
    row.dictate.content = .words(title: "Dictate", detail: "Nothing heard", symbol: "mic.fill")
    #expect(row.dictate.accessibilityValue == "Dictate. Nothing heard")
  }

  /// Nothing else changes on the screen here, and iOS draws only when something does, unless it is asked to go on. Even
  /// then, a simulator draws a window like this one only now and then.
  @Test func theColumnsNeverStandStill() async throws {
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
    window.isHidden = false
    defer { window.isHidden = true }
    let bars = SoundBars(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
    window.addSubview(bars)
    bars.layoutIfNeeded()
    (bars.level, bars.isMoving) = (0.8, true)
    var last: [Float] = [], changes = 0
    for _ in 0..<40 {
      try await Task.sleep(for: .seconds(0.1))
      let heights = (bars.layer.sublayers ?? []).map { Float($0.bounds.height) }
      if heights != last { (last, changes) = (heights, changes + 1) }
    }
    #expect(changes > 4)
  }

  // MARK: Helpers

  private var shown: [String?] {
    let keys = row.dictate.superview?.subviews ?? []
    return keys.filter { !$0.isHidden }.map(\.accessibilityIdentifier)
  }

  private func hits(_ key: UIView) -> Bool { row.hitTest(row.convert(key.bounds.center, from: key), with: nil) === key }

  private func labels(in view: UIView) -> [UILabel] { view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) } }

  private func layOut(_ row: KeyRow) {
    row.frame = CGRect(x: 0, y: 0, width: 402, height: KeyRow.height(isLow: false))
    row.setNeedsLayout()
    row.layoutIfNeeded()
  }
}

private extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }
