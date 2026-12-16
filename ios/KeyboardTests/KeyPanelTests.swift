import Testing
import UIKit
import YatCore

/// The keys, and what takes their place while somebody speaks.
@MainActor
struct KeyPanelTests {
  private let panel = KeyPanel()

  @Test func growsOnlyForThePreview() async throws {
    let keys = panel.height
    panel.recording.words = LiveWords()
    let words = keys + panel.recording.height - panel.look.height
    panel.recording.words = nil
    var heights = [panel.height]
    panel.onResize = { heights.append(panel.height) }
    panel.recording.words = LiveWords()
    panel.state = .starting
    panel.state = .listening(since: .now)
    #expect(words > keys + 40 && heights == [keys, words], "it is too low for the words, or changes twice")
    panel.state = nil
    try await until { panel.recording.isHidden }
    #expect(heights == [keys, words, keys])

    panel.recording.words = nil
    panel.state = .starting
    #expect(panel.height == keys, "without a preview the height stays")
  }

  /// Measured in pictures of Apple's keyboard, for each height of a row that iOS knows, and for the view that iOS gives a
  /// keyboard there. On an iPhone 18 Pro, an Air, and on the Duo.
  @Test(arguments: [
    (.upright, 54, 402, 43, 0, 6.67), (.upright, 56, 420, 45, 7, 6.67), (.side, 40, 724, 32, 2, 4), (.duo, 56, 452, 45, 7, 0),
    (.duoSide, 42.3, 528, 33, 4, 5), (.openDuo, 51.7, 801, 39, 4, 10), (.openDuoUpright, 59.7, 655, 46, 3, 11),
  ] as [(AppleKeys.Screen, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)])
  func standsWhereApplesLastRowStands(screen: AppleKeys.Screen, row: CGFloat, width: CGFloat, high: CGFloat, below: CGFloat, left: CGFloat) {
    panel.look = Look(on: screen, row: row)
    layOut(width: width)
    let keys = panel.row.keys.map { panel.convert($0.bounds, from: $0) }
    for key in keys {
      #expect(key.height == high && panel.height - key.maxY == below)
      #expect(key.minY == 8, "the round corners of iOS's panel cut into the keys, or there is too much room")
    }
    #expect(abs(keys[0].minX - left) < 0.4 && abs(width - keys.last!.maxX - left) < 0.4)
  }

  /// iOS itself says how high the rows are on this iPhone.
  @Test func iOSKnowsHowHighARowIs() throws {
    let width = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene).screen.bounds.width
    let rows: [(AppleKeys.Screen, CGFloat)] = Device.isDuo ? [(.duo, 56), (.duoSide, 42.3)] : [(.upright, width < 410 ? 54 : 56), (.side, 40)]
    for (screen, row) in rows { #expect(abs(try #require(AppleKeys.row(on: screen)) - row) < 0.4, "\(screen)") }
  }

  /// What it said for an iPhone 18 Pro, an Air and the open Duo, without and with an open keyboard, and what cannot be true.
  @Test func understandsTheAnswerOfIOS() {
    for (height, screen, row) in [
      (216, .upright, 54), (233, .upright, 54), (224, .upright, 56), (241, .upright, 56), (160, .side, 40), (177, .side, 40), (216, .side, nil),
      (224, .openDuo, 51.75), (256, .openDuoUpright, 59.75), (256, .openDuo, nil), (0, .upright, nil),
    ] as [(CGFloat, AppleKeys.Screen, CGFloat?)] { #expect(AppleKeys.row(in: height, on: screen) == row, "\(height) on \(screen)") }
  }

  @Test func knowsHowTheIPhoneIsHeld() {
    for (width, height, isLow, isDuo, screen) in [
      (402, 874, false, false, .upright), (874, 402, true, false, .side), (466, 678, false, true, .duo), (678, 466, true, true, .duoSide),
      (951, 669, false, true, .openDuo), (669, 951, false, true, .openDuoUpright), (0, 0, false, true, .duo),
    ] as [(CGFloat, CGFloat, Bool, Bool, AppleKeys.Screen)] {
      #expect(AppleKeys.Screen(size: CGSize(width: width, height: height), isLow: isLow, isDuo: isDuo) == screen)
    }
  }

  /// No size stands for itself: one is a little smaller than Apple's keys, and one a little larger.
  @Test(arguments: AppleKeys.Screen.allCases)
  func everySizeFollowsApplesKeys(screen: AppleKeys.Screen) {
    let sizes = Settings.Size.allCases.map { Look(.init(.all, $0), on: screen) }
    #expect(sizes.map(\.size) == [.smaller, .system, .larger] && abs(sizes[1].height - sizes[1].apple.height) <= 0.5)
    for parts in [\.height, \.radius, \.symbol, \.title, \.time, \.dot, \.effectHeight] as [KeyPath<Look, CGFloat>] {
      let (smaller, system, larger) = (sizes[0][keyPath: parts], sizes[1][keyPath: parts], sizes[2][keyPath: parts])
      #expect((0.85...0.91).contains(smaller / system) && (1.17...1.23).contains(larger / system), "\(parts)")
    }
  }

  /// The words are text to read, so they follow the text size of iOS. The keys do not, as Apple's do not.
  @Test func theWordsFollowTheTextSizeOfIOS() {
    let looks = [UIContentSizeCategory.extraSmall, .large, .extraExtraExtraLarge, .accessibilityExtraExtraExtraLarge].map {
      Look(.init(), on: .upright, for: UITraitCollection(preferredContentSizeCategory: $0))
    }
    #expect(looks.map(\.text) == [14, 17, 23, 26], "they do not fit, or do not follow")
    #expect(Set(looks.map(\.height)).count == 1 && Set(looks.map(\.symbol)).count == 1)
    #expect(Look(on: .side, letters: 14).notice == 14 && Look(on: .side, letters: 17).notice == 17, "nobody can read a single line")
  }

  /// Nothing may jump or blink under the finger. A key at the edge only gets another sign.
  @Test(arguments: Settings.Layout.allCases, AppleKeys.Screen.allCases)
  func theOuterKeysStayWhereTheyAre(layout: Settings.Layout, screen: AppleKeys.Screen) throws {
    for (offer, words) in [("Good morning.", nil), (nil, LiveWords()), (nil, nil)] as [(String?, LiveWords?)] {
      let panel = KeyPanel()
      (panel.look, panel.row.offer, panel.recording.words) = (Look(.init(layout), on: screen), offer, words)
      let window = try show(panel)
      defer { window.isHidden = true }
      panel.frame = CGRect(x: 0, y: 0, width: screen.room + 2 * panel.look.apple.margin, height: panel.height)
      panel.layoutIfNeeded()
      func isSamePlace(_ key: UIView, _ other: UIView) -> Bool {
        let (key, other) = (panel.convert(key.bounds, from: key), panel.convert(other.bounds, from: other))
        return abs(key.minX - other.minX) < 0.1 && abs(key.maxX - other.maxX) < 0.1 && abs(key.minY - other.minY) < 0.1
      }
      let (cancel, stop) = (panel.recording.cancel, panel.recording.stop)
      #expect(isSamePlace(try #require(panel.row.keys.last), stop) && abs(cancel.frame.width - stop.frame.width) < 0.4)
      if panel.look.apple.isDuo { #expect(isSamePlace(panel.row.globe, cancel)) }
      panel.state = .starting
      #expect(stop.layer.animation(forKey: "opacity") == nil, "the last key blinks")
    }
  }

  /// It would take the place of keys that somebody is using, and there is no "Delete" beside it for a wrong emoji.
  @Test func anOfferWaits() {
    panel.look = Look(.init(.pages))
    panel.row.turn(to: 1)
    panel.offer = "Good morning."
    #expect(panel.row.offer == nil && panel.row.page == 1)
    panel.above = UIView()
    panel.row.turn(to: 0)
    #expect(panel.row.offer == "Good morning.")

    panel.look = Look(.init(.all))
    panel.above = UIView()
    #expect(panel.row.offer == nil)
    panel.above = nil
    #expect(panel.row.offer == "Good morning.")
    panel.offer = nil
    #expect(panel.row.offer == nil)
  }

  /// "Send" and ‹ lead to the first page. There, ✕ and "Dictate" stand where the finger still is.
  @Test func anOfferThatHasWaitedIsNewToo() async throws {
    panel.look = Look(.init(.pages))
    layOut()
    panel.row.turn(to: 1)
    panel.offer = "Good morning."
    panel.row.turn(to: 0)
    layOut()
    let keys = [panel.row.accept, panel.row.discard, panel.row.dictate]
    #expect(keys.allSatisfy { !hits($0) }, "a quick second tap throws the words away, or begins to listen")
    try await Task.sleep(for: .seconds(1.1))
    #expect(keys.allSatisfy(hits))
  }

  /// A finger that taps the same place again wants to stop. What is cancelled is gone. iOS makes a new view when somebody
  /// goes to another text field while they speak.
  @Test func knowsWhenTheSameFingerFindsTheCross() throws {
    let window = try show(panel), other = KeyPanel()
    defer { (window.isHidden, DictateKey.touched) = (true, nil) }
    window.addSubview(other)
    other.frame = panel.frame
    other.layoutIfNeeded()
    let cancel = panel.recording.cancel.frame.maxX + panel.recording.frame.minX
    for (place, isNear) in [(nil, false), (42, true), (cancel + 30, true), (cancel + 40, false), (200, false)] as [(CGFloat?, Bool)] {
      DictateKey.touched = place
      #expect(panel.beganAtCancel == isNear && other.beganAtCancel == isNear, "\(place ?? -1)")
    }
  }

  /// A thumb rests on the emoji key while another finger begins to dictate. When it lifts, nobody wants an emoji.
  @Test func theEmojiDoNotComeWhileSomebodySpeaks() {
    for (state, isOpen) in [(.starting, false), (nil, true), (nil, false)] as [(RecordingView.State?, Bool)] {
      panel.state = state
      panel.toggle { UIView() }
      #expect((panel.above != nil) == isOpen)
    }
  }

  /// The key that takes the emoji away is on that page only.
  @Test func anotherPageTakesTheEmojiAway() {
    panel.look = Look(.init(.pages))
    panel.row.turn(to: 1)
    panel.above = UIView()
    #expect(panel.row.hasEmoji)
    panel.row.turn(to: 0)
    #expect(panel.above == nil && !panel.row.hasEmoji)
  }

  /// The row of keys stays under the finger, and the same key takes the emoji away.
  @Test(arguments: Settings.Size.allCases, AppleKeys.Screen.allCases)
  func theEmojiStandAboveTheKeys(size: Settings.Size, screen: AppleKeys.Screen) throws {
    panel.look = Look(.init(.all, size), on: screen)
    layOut()
    let (height, key) = (panel.height, panel.row.emoji), distance = panel.bounds.maxY - panel.convert(key.bounds, from: key).minY
    let emoji = UIView()
    panel.above = emoji
    layOut()
    #expect(panel.height == height + panel.look.emojiHeight + panel.look.apple.gap)
    #expect(panel.bounds.maxY - panel.convert(key.bounds, from: key).minY == distance, "the key moves away from the finger")
    #expect(panel.bounds.contains(emoji.frame) && emoji.frame.maxY + panel.look.apple.gap == panel.row.frame.minY)
    panel.row.turn(to: 0)  // as "Send" does
    #expect(panel.row.hasEmoji && panel.above === emoji)
    panel.above = nil
    #expect(panel.height == height && emoji.superview == nil && !panel.row.hasEmoji)
  }

  @Test func whoSpeaksNeedsNoEmoji() {
    var heights: [CGFloat] = []
    let height = panel.height
    panel.above = UIView()
    panel.onResize = { [panel] in heights.append(panel.height) }
    panel.state = .starting
    #expect(panel.above == nil && !panel.row.hasEmoji)
    #expect(Set(heights) == [height], "the keyboard jumps more than once")
  }

  /// On the iPhone, somebody tapped twice within 0.2 s, and the dictation was over before it had begun.
  @Test func aQuickSecondTapHitsNothing() async throws {
    layOut()
    #expect(hits(panel.row.dictate))
    let begun = ContinuousClock.now
    panel.state = .listening(since: .now)
    layOut()
    #expect(!hits(panel.recording.stop) && !hits(panel.recording.cancel) && !hits(panel.row.dictate))
    try await Task.sleep(for: .seconds(0.2))
    expect(!hits(panel.recording.stop) && !hits(panel.recording.cancel), within: KeyPanel.doubleTap, since: begun, "two taps within 0.2 s")
    try await Task.sleep(for: .seconds(0.2))
    #expect(hits(panel.recording.stop) && hits(panel.recording.cancel))
    let ended = ContinuousClock.now
    panel.state = nil
    layOut()
    #expect(!hits(panel.row.dictate) && !hits(panel.row.newline))
    try await Task.sleep(for: .seconds(0.4))
    #expect(hits(panel.row.dictate))
    expect(!hits(panel.row.newline) && !hits(panel.row.delete), within: KeyPanel.longDoubleTap, since: ended, "what is sent or deleted is gone")
    try await Task.sleep(for: .seconds(0.15))
    #expect(hits(panel.row.newline) && hits(panel.row.delete))
  }

  /// iOS makes a new view when the operator comes back, and a dictation can still be running.
  @Test func aNewViewCanBeginWhileSomebodySpeaks() {
    panel.recording.words = LiveWords()
    panel.state = .listening(since: .now)
    layOut()
    #expect(!panel.recording.isHidden && panel.recording.content.alpha == 1 && panel.row.isHidden)
    let top = panel.height - panel.look.apple.below - panel.recording.height
    #expect(panel.recording.frame == CGRect(x: panel.row.frame.minX, y: top, width: panel.row.frame.width, height: panel.recording.height))
    #expect(panel.recording.bounds.origin == .zero, "everything stands too far to the right")
  }

  /// A new keyboard reads the settings a moment after the first tap, if iOS did not let it before.
  @Test func noKeyStaysInvisibleWhenTheLayoutChanges() async throws {
    let window = try show(panel)
    defer { window.isHidden = true }
    layOut()
    panel.state = .starting
    panel.look = Look(.init(.pages))
    panel.state = nil
    try await Task.sleep(for: .seconds(0.6))
    #expect(panel.row.all.allSatisfy { $0.alpha == 1 }, "somebody sends a message with a key that nobody sees")
  }

  /// Both directions end in the right place, however quickly they follow each other.
  @Test(arguments: [AppleKeys.Screen.upright, .duo])
  func nothingStaysHalfVisible(screen: AppleKeys.Screen) async throws {
    panel.look = Look(on: screen)
    let window = try show(panel), parts = panel.row.keys + [panel.recording.cancel, panel.recording.stop, panel.recording.content]
    defer { window.isHidden = true }
    for state in [.starting, nil, .listening(since: .now), nil, .starting, .listening(since: .now)] as [RecordingView.State?] {
      panel.state = state
      try await Task.sleep(for: .milliseconds(90))
    }
    try await until { panel.row.isHidden }
    #expect(!panel.recording.isHidden && parts.allSatisfy { $0.alpha == 1 }, "it begins, and something is missing")
    panel.state = nil
    try await until { panel.recording.isHidden }
    #expect(!panel.row.isHidden && parts.allSatisfy { $0.alpha == 1 }, "it ends, and something is missing")
    #expect(panel.recording.state == nil, "the clock and the effect go on behind the keys")
  }

  // MARK: Helpers

  private func show(_ view: UIView) throws -> UIWindow {
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
    window.isHidden = false
    window.addSubview(view)
    layOut()
    return window
  }

  private func layOut(width: CGFloat = 402) {
    panel.frame = CGRect(x: 0, y: 0, width: width, height: panel.height)
    panel.setNeedsLayout()
    panel.layoutIfNeeded()
  }

  private func hits(_ key: UIView) -> Bool { panel.hitTest(panel.convert(key.bounds.center, from: key), with: nil) === key }

  private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition())
  }
}
