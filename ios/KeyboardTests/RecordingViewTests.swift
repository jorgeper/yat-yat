import Testing
import UIKit
import YatCore
import YatEffects

/// What is there while somebody speaks, and where.
@MainActor
struct RecordingViewTests {
  private let view = RecordingView()

  @Test func showsWhatHappens() {
    let start = Date.now - 65, words = guesses("Can we", "Can we move")
    for (state, words, notice, text, time) in [
      (.starting, LiveWords(), nil, "", "0:00"),
      (.starting, LiveWords(), "Starting…", "Starting…", "0:00"),
      (.listening(since: start), LiveWords(), nil, "Listening…", "1:05"),
      (.listening(since: start), words, nil, "Can we", "1:05"),
      (.paused, words, "Paused.", "Paused.", "1:05"),
    ] as [(RecordingView.State, LiveWords, String?, String, String)] {
      (view.state, view.words, view.notice) = (state, words, notice)
      #expect(shown("preview") == text)
      #expect(shown("timer") == time, "\(state)")
    }
  }

  /// The first guess is shown only when the second one agrees with it.
  @Test func listensUntilThereAreWords() {
    view.state = .listening(since: .now)
    view.words = guesses("Hello there.")
    #expect(shown("preview") == "Listening…")
    view.words = guesses("Hello there.", "Hello there, how are")
    #expect(shown("preview") == "Hello there,")
  }

  /// Without a preview, there is one line. What the operator must know takes the place of the effect.
  @Test(arguments: ["Starting…", nil])
  func withoutAPreview(notice: String?) throws {
    (view.state, view.notice) = (.listening(since: .now), notice)
    #expect(shown("preview") == notice)
    #expect(try #require(find(EffectView.self)).isHidden == (notice != nil))
  }

  /// In one line, beside a long time, also with the largest letters of iOS, on the side and upright.
  @Test(arguments: ["Starting…", "Getting ready, 59 s", "Paused. Microphone in use", "Tap ✕ again to discard"], Settings.Size.allCases)
  func everyNoticeFits(notice: String, size: Settings.Size) throws {
    for (screen, letters) in [(.upright, 17), (.upright, 53), (.side, 17), (.side, 53), (.duo, 53)] as [(AppleKeys.Screen, CGFloat)] {
      view.look = Look(.init(.all, size), on: screen, letters: letters)
      (view.state, view.notice) = (.listening(since: .now - 754), notice)
      layOut(width: screen.room)
      let label = try #require(visible("preview") as? UILabel), frame = view.convert(label.bounds, from: label)
      #expect(shown("timer") == "12:34")
      #expect(label.intrinsicContentSize.width * label.minimumScaleFactor <= label.frame.width, "\(label.frame) on \(screen), \(letters)")
      #expect(label.font.pointSize >= 14.5 && label.font.pointSize * label.minimumScaleFactor >= 10, "nobody can read it")
      #expect(label.numberOfLines == 1 && view.bounds.contains(frame) && abs(frame.midY - view.stop.center.y) < 1, "\(frame) on \(screen)")
      #expect(abs(view.pixel(frame.minY) - frame.minY) < 0.01, "its letters are soft")
    }
  }

  nonisolated static let looks = Settings.Size.allCases.flatMap { size in
    [true, false].flatMap { hasPreview in (AppleKeys.Screen.allCases.map { ($0, $0.room) } + [(.upright, 427)]).map { (size, hasPreview, $0) } }
  }

  /// In every size, on every iPhone, in every way to hold it.
  @Test(arguments: looks)
  func everythingHasItsPlace(size: Settings.Size, hasPreview: Bool, iPhone: (screen: AppleKeys.Screen, width: CGFloat)) throws {
    view.look = Look(.init(.all, size), on: iPhone.screen)
    view.words = hasPreview ? guesses("Can we", "Can we move") : nil
    view.state = .listening(since: .now)
    layOut(width: iPhone.width)
    let effect = try #require(find(EffectView.self)), text = try #require(find(LiveText.self)), timer = try #require(visible("timer"))
    for key in [view.stop, view.cancel] {
      #expect(key.frame.width >= 38 && key.frame.height == view.look.height, "too small for a finger: \(key.frame)")
    }
    #expect([effect, timer, view.stop].allSatisfy { hit($0.center) === view.stop }, "somebody has to aim")
    #expect(hit(view.cancel.center) === view.cancel)
    let parts = [view.cancel, effect, timer, view.stop] + (hasPreview ? [text] : [])
    for (i, part) in parts.enumerated() {
      #expect(view.bounds.insetBy(dx: -0.01, dy: -0.01).contains(part.frame), "\(type(of: part)) is cut off: \(part.frame)")
      for other in parts.dropFirst(i + 1) {
        #expect(!part.frame.intersects(other.frame), "\(type(of: part)) \(part.frame), \(type(of: other)) \(other.frame)")
      }
    }
    #expect(effect.frame.width > 100)
    #expect(text.isHidden == !hasPreview)
    for edge in [timer.frame.minY, text.frame.minY] { #expect(abs(view.pixel(edge) - edge) < 0.01, "its lower edges are soft") }
  }

  /// A thumb at the edge of the screen hits "Return", so it has to hit what stands there while somebody speaks.
  @Test(arguments: AppleKeys.Screen.allCases)
  func aFingerBesideAKeyMeansThatKey(screen: AppleKeys.Screen) {
    view.look = Look(on: screen)
    layOut(width: screen.room)
    let margin = view.look.apple.margin, below = max(3, view.look.apple.below)
    for state in [.starting, .listening(since: .now)] as [RecordingView.State] {
      view.state = state
      for (x, y, key) in [(view.bounds.maxX + margin - 0.5, view.stop.center.y, view.stop), (0.5 - margin, view.stop.center.y, view.cancel),
        (view.stop.center.x, view.bounds.maxY + below - 0.5, view.stop), (10, view.bounds.maxY + below - 0.5, view.cancel)] as [(CGFloat, CGFloat, UIView)] {
        #expect(hit(CGPoint(x: x, y: y)) === key, "\(x), \(y), \(state)")
      }
    }
    let between = CGPoint(x: view.cancel.frame.maxX + 5, y: view.cancel.center.y)
    #expect(hit(between) === view, "a finger that is not sure throws the words away, or ends the dictation")
  }

  /// Before the first sound, the finger that has tapped "Dictate" can still lie on the effect.
  @Test func theEffectStopsOnlyWhatHasBegun() {
    layOut(width: 386)
    let middle = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    for (state, isStop) in [(.starting, false), (.listening(since: .now), true), (.paused, true)] as [(RecordingView.State, Bool)] {
      view.state = state
      #expect((hit(middle) === view.stop) == isStop, "\(state)")
    }
  }

  /// The newest words stay in sight, however long somebody speaks, and drawing them must not take time.
  @Test func showsTheEndOfALongText() throws {
    let words = (0..<3_000).map { "word\($0)" }
    var long = LiveWords()
    long.guess(words.joined(separator: " "))
    long.guess(words.joined(separator: " "))
    (view.state, view.words) = (.listening(since: .now), long)
    let clock = ContinuousClock(), time = clock.measure { layOut(width: 386) }
    #expect(time < .milliseconds(50), "\(time)")
    let text = try #require(find(LiveText.self)), shown = try #require(shown("preview"))
    #expect(shown.hasSuffix("word2998 word2999"))
    #expect(shown.hasPrefix("word"), "half a word")
    #expect(text.layer.mask != nil, "the line at the top is cut off hard")
    #expect(try #require(visible("preview")).frame == text.bounds, "it draws lines that nobody sees, and they take megabytes")
    view.words = guesses("Short text", "Short text")
    layOut(width: 386)
    #expect(text.layer.mask == nil)
  }

  /// The lines break anew with each guess, and the last one stands at the bottom, like the single line of a short text.
  @Test(arguments: [1, 2, 3, 40]) func theLastLineStandsAtTheBottom(lines: Int) throws {
    let words = Array(repeating: "mmmmmmmm", count: lines * 3 - 1).joined(separator: " ")  // three of them fill a line
    (view.state, view.words) = (.listening(since: .now), guesses(words, words))
    layOut(width: 386)
    let text = try #require(find(LiveText.self))
    let picture = UIGraphicsImageRenderer(bounds: text.bounds).image { text.layer.render(in: $0.cgContext) }
    let rows = try inkedRows(of: picture), line = text.bounds.height / 2
    #expect(rows.upperBound > text.bounds.height - line / 2 && rows.upperBound <= text.bounds.height, "\(rows)")
    #expect((rows.lowerBound < line) == (lines > 1), "\(rows)")
  }

  /// From where to where something is drawn, in points.
  private func inkedRows(of picture: UIImage) throws -> Range<CGFloat> {
    let image = try #require(picture.cgImage), width = image.width, height = image.height
    var alpha = [UInt8](repeating: 0, count: width * height)
    let context = try #require(CGContext(
      data: &alpha, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let rows = (0..<height).filter { row in alpha[(row * width)..<((row + 1) * width)].contains { $0 > 60 } }
    let (first, last) = try (#require(rows.first), #require(rows.last))
    return CGFloat(first) / picture.scale..<CGFloat(last + 1) / picture.scale
  }

  /// iOS can take the view away while somebody speaks. Its clock would go on for ever, and one more with each such view.
  @Test func theClockEndsWithTheView() async throws {
    var view: RecordingView? = RecordingView()
    view?.state = .listening(since: .now)
    let clock = try #require(view?.clock), isGone = Weak(view: view)
    view = nil
    #expect(isGone.view == nil)
    let late = Task {
      try await Task.sleep(for: .seconds(3))
      clock.cancel()
      Issue.record("it still goes on")
    }
    await clock.value
    late.cancel()
  }

  private struct Weak { weak var view: UIView? }

  /// Nothing else changes on the screen here, and iOS draws only when something does, unless it is asked to go on.
  @Test func theEffectNeverStandsStill() async throws {
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
    window.isHidden = false
    defer { window.isHidden = true }
    window.addSubview(view)
    layOut(width: 386)
    view.state = .starting
    try await Task.sleep(for: .seconds(0.3))
    #expect(view.effect.pace.pictures == 0, "it moves, but nobody listens yet")
    view.state = .listening(since: .now)
    try await Task.sleep(for: .seconds(1.5))
    view.backgroundColor = .clear  // something does change, so a gap would end and count
    try await Task.sleep(for: .seconds(0.2))
    #expect(view.effect.pace.pictures > 5 && view.effect.pace.longestGap < 0.8, "\(view.effect.pace)")
  }

  /// Louder words reach higher than silence. Without this, the effect would only move by itself.
  @Test func theEffectFollowsTheVoice() async throws {
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
    window.isHidden = false
    defer { window.isHidden = true }
    window.addSubview(view)
    layOut(width: 386)
    view.state = .listening(since: .now)
    let effect = view.effect
    func height(at level: Double) async throws -> CGFloat {
      for _ in 0..<30 {  // a second, as often as the microphone tells
        view.hear([level])
        try await Task.sleep(for: .seconds(1.0 / 30))
      }
      let picture = UIGraphicsImageRenderer(bounds: effect.bounds).image { effect.layer.render(in: $0.cgContext) }
      let rows = try inkedRows(of: picture)
      return rows.upperBound - rows.lowerBound
    }
    let quiet = try await height(at: 0), loud = try await height(at: 1)
    #expect(loud > quiet * 1.5, "quiet \(quiet) points, loud \(loud)")
  }

  /// With "Reduce Motion", iOS is asked for 30 pictures a second. Not all of them are late then.
  @Test(arguments: [60.0, 30])
  func onlyALatePictureCountsAsLate(rate: Double) {
    var pace = EffectView.Pace(rate: rate)
    for gap in [1, 1.1, 2, 1] { pace.count(gap / rate) }
    #expect(pace == EffectView.Pace(rate: rate, pictures: 4, late: 1, longestGap: 2 / rate))
  }

  // MARK: Helpers

  private func guesses(_ guesses: String...) -> LiveWords { guesses.reduce(into: LiveWords()) { $0.guess($1) } }

  private func layOut(width: CGFloat) {
    view.frame = CGRect(x: 0, y: 0, width: width, height: view.height)
    view.setNeedsLayout()
    view.layoutIfNeeded()
  }

  private func shown(_ name: String) -> String? { visible(name).map { ($0 as? UILabel)?.text ?? $0.accessibilityLabel ?? "" } }

  private func visible(_ name: String) -> UIView? {
    all(in: view).first { $0.accessibilityIdentifier == name && !$0.isHidden && $0.superview?.isHidden == false }
  }

  private func hit(_ point: CGPoint) -> UIView? { view.hitTest(point, with: nil) }
  private func find<Part: UIView>(_: Part.Type) -> Part? { all(in: view).lazy.compactMap { $0 as? Part }.first }
  private func all(in parent: UIView) -> [UIView] { parent.subviews.flatMap { [$0] + all(in: $0) } }
}
