import Testing
import UIKit
import YatCore

extension AppleKeys.Screen {
  /// How wide the row of keys is there, on an iPhone 18 Pro or on the Duo.
  var room: CGFloat {
    switch self {
    case .upright: 389
    case .side: 716
    case .duo: 452
    case .duoSide: 518
    case .openDuo: 781
    case .openDuoUpright: 633
    }
  }
}

extension Settings.Values {
  /// As somebody has chosen it in the app.
  init(_ layout: Settings.Layout, _ size: Settings.Size = .system) {
    self.init()
    (self.layout, self.size) = (layout, size)
  }
}

/// The row of keys, without a dictation behind it.
@MainActor
struct KeyRowTests {
  private let row = KeyRow()

  nonisolated static let keys: [(Settings.Layout, [[String]])] = [
    (.all, [["emoji", "dictate", "delete", "return"]]),
    (.pages, [["dictate", "more keys"], ["back", "emoji", "settings", "delete", "return"]]),
    (.noEmoji, [["dictate", "delete", "return"]]),
  ]

  /// The keys of each layout fill the row, and nothing else can be seen. Only on the Duo, the globe is one of them.
  @Test(arguments: keys, AppleKeys.Screen.allCases)
  func hasTheKeysOfItsLayout(layout: (Settings.Layout, pages: [[String]]), screen: AppleKeys.Screen) {
    choose(layout.0, on: screen)
    let gap = row.look.apple.gap
    for (page, names) in layout.pages.enumerated() {
      row.turn(to: page)
      layOut()
      #expect(shown == (row.look.apple.isDuo ? ["next keyboard"] : []) + names)
      let frames = row.keys.map(place)
      #expect(abs(frames[0].minX) < 0.01 && abs(frames.last!.maxX - row.bounds.width) < 0.4, "the row has a hole at its end")
      for (key, next) in zip(frames, frames.dropFirst()) { #expect(abs(next.minX - key.maxX - gap) < 0.4, "\(key), \(next)") }
      for key in row.all where !row.keys.contains(key) { #expect(key.isHidden) }
    }
  }

  /// The wide key is exactly in the middle, and the small ones are as wide as those in the last row of Apple's keyboard: on
  /// an iPhone 18 Pro, an Air and an 18 Pro Max, on the side, and on the Duo.
  @Test(arguments: [
    (.upright, 389, 43.3), (.upright, 407, 45.3), (.upright, 427, 48), (.side, 716, 66.3), (.side, 670, 61.7), (.duo, 452, 39.7),
    (.duoSide, 518, 45.7), (.openDuo, 781, 63.7), (.openDuoUpright, 633, 51),
  ] as [(AppleKeys.Screen, CGFloat, CGFloat)])
  func allKeysTogetherAreSymmetric(screen: AppleKeys.Screen, width: CGFloat, small: CGFloat) {
    choose(.all, on: screen)
    layOut(width: width)
    #expect(abs(place(row.dictate).midX - row.bounds.midX) < 0.4)
    #expect(abs(row.delete.frame.width - small) < 0.5 && abs(row.newline.frame.width - small) < 0.5)
    #expect(abs(row.emoji.frame.width - (row.look.apple.isDuo ? small : 2 * row.delete.frame.width + 6)) < 0.5)
    if row.look.apple.isDuo { #expect(abs(row.globe.frame.width - small) < 0.5) }
  }

  /// Whoever has learned where a key is in one layout must not find another one there: a return can send the message.
  @Test(arguments: AppleKeys.Screen.allCases)
  func deleteAndReturnHaveOnePlaceInAllLayouts(screen: AppleKeys.Screen) {
    func places(_ layout: Settings.Layout, page: Int = 0) -> [CGRect] {
      choose(layout, on: screen)
      row.turn(to: page)
      layOut()
      return [row.delete, row.newline].map(place)
    }
    let (all, noEmoji, pages) = (places(.all), places(.noEmoji), places(.pages, page: 1))
    for other in [noEmoji, pages] {
      #expect(abs(other[1].minX - all[1].minX) < 0.4 && abs(other[1].width - all[1].width) < 0.4, "return is elsewhere")
      #expect(other[0].insetBy(dx: -0.4, dy: 0).contains(all[0]), "delete is elsewhere")
    }
  }

  /// On the Duo, the preview in the app is as narrow as the cards above it.
  @Test func thePreviewOfTheDuoHasTheSameSmallKeys() {
    choose(.all, on: .duo)
    layOut(width: 349)
    #expect(abs(row.delete.frame.width - 39.7) < 0.5 && abs(row.globe.frame.width - 39.7) < 0.5)
  }

  // MARK: Pages

  /// A quick second tap would send the message, or open the app. A swipe can begin there nevertheless.
  @Test func anotherPageComesWithATap() async throws {
    choose(.pages)
    layOut()
    let turned = ContinuousClock.now
    row.more.sendActions(for: .touchDown)
    layOut()
    #expect(shown.first == "back" && row.keys.allSatisfy { !hits($0) })
    let touched = row.hitTest(place(row.settings).center, with: nil)
    #expect(touched === row.settings.superview, "nobody can swipe back yet")
    try await Task.sleep(for: .seconds(0.2))
    expect(row.keys.allSatisfy { !hits($0) }, within: KeyPanel.doubleTap, since: turned, "two taps within 0.2 s")
    try await Task.sleep(for: .seconds(0.2))
    #expect(hits(row.back) && hits(row.emoji))
    expect(!hits(row.settings), within: .seconds(1), since: turned)
    try await Task.sleep(for: .seconds(0.2))
    #expect(hits(row.newline) && hits(row.delete))
    expect(!hits(row.settings), within: .seconds(1), since: turned)
    try await Task.sleep(for: .seconds(0.5))
    #expect(hits(row.settings))
    row.back.sendActions(for: .touchDown)
    layOut()
    #expect(shown == ["dictate", "more keys"] && !hits(row.dictate), "somebody begins to speak with a double tap")
  }

  /// Who has sent a message may want to say the next one. A new line is still the same one.
  @Test func theFirstPageComesBackAfterSending() {
    choose(.pages)
    for (key, page) in [(.default, 1), (.send, 0)] as [(UIReturnKeyType, Int)] {
      row.returnKey = key
      row.turn(to: 1)
      row.newline.sendActions(for: .touchUpInside)
      #expect(row.page == page)
    }
  }

  /// Words that wait, or something that is missing, are on the first page.
  @Test func whatIsImportantBringsTheFirstPage() {
    choose(.pages)
    row.turn(to: 1)
    row.offer = "Hello."
    #expect(shown == ["dictate", "accept", "discard"])
    row.offer = nil
    #expect(shown == ["dictate", "more keys"])
    row.turn(to: 1)
    row.missing = .noFullAccess
    #expect(shown == ["setup"])
  }

  /// The end of the first slide hides the keys that it has left, and they can be there again.
  @Test func aQuickWayBackLosesNoKey() async throws {
    let window = try show()
    defer { window.isHidden = true }
    choose(.pages)
    layOut()
    row.turn(to: 1, isCalm: false)
    row.turn(to: 0, isCalm: false)
    try await Task.sleep(for: .seconds(1))
    #expect(shown == ["dictate", "more keys"] && row.all.allSatisfy { $0.isHidden != row.keys.contains($0) })
  }

  @Test(arguments: [true, false])
  func whoWantsLessMovementSeesNoSlide(isCalm: Bool) throws {
    let window = try show(), strip = try #require(row.more.superview)
    defer { window.isHidden = true }
    choose(.pages)
    layOut()
    row.turn(to: 1, isCalm: isCalm)
    let slides = strip.layer.animationKeys()?.contains { $0.hasPrefix("bounds") } == true
    #expect(slides != isCalm && strip.bounds.minX > 300)
  }

  /// UIKit takes the first 10 points off the way before it asks, and a slow finger has not moved further yet.
  @Test func aSlowSwipeIsASwipe() {
    final class Swipe: UIPanGestureRecognizer {
      var speed = CGPoint.zero
      override func translation(in view: UIView?) -> CGPoint { .zero }
      override func velocity(in view: UIView?) -> CGPoint { speed }
    }
    let swipe = Swipe()
    for (speed, isSwipe) in [(CGPoint(x: 120, y: 10), true), (CGPoint(x: -120, y: 10), true), (CGPoint(x: 10, y: 120), false)] {
      swipe.speed = speed
      #expect(row.gestureRecognizerShouldBegin(swipe) == isSwipe)
    }
  }

  // MARK: Quick and inexact fingers

  /// A quick finger that deletes can slip to the key beside it.
  @Test func aSlipFromDeleteSendsNothing() async throws {
    layOut()
    for end in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel] {
      #expect(hits(row.newline))
      let lifted = ContinuousClock.now
      row.delete.sendActions(for: end)
      #expect(!hits(row.newline) && hits(row.delete))
      try await Task.sleep(for: .seconds(0.2))
      expect(!hits(row.newline), within: .seconds(0.3), since: lifted, "it is too short")
      try await Task.sleep(for: .seconds(0.15))
    }
  }

  /// There is no place where a tap does nothing: between two keys, at the edge of the screen, and below the keys.
  @Test(arguments: AppleKeys.Screen.allCases)
  func aFingerBesideAKeyMeansTheNearestOne(screen: AppleKeys.Screen) async throws {
    choose(.all, on: screen)
    layOut()
    try await Task.sleep(for: .seconds(0.4))  // the globe has just come
    let apple = row.look.apple, gap = place(row.delete).maxX, y = row.bounds.midY, first = apple.isDuo ? row.globe : row.emoji
    for (x, key) in [(gap + 2, row.delete), (gap + apple.gap - 2, row.newline), (0.5 - apple.margin, first), (row.bounds.maxX + apple.margin - 0.5, row.newline)]
      as [(CGFloat, UIView)] {
      #expect(row.hitTest(CGPoint(x: x, y: y), with: nil) === key, "\(x)")
    }
    #expect(row.hitTest(CGPoint(x: 10, y: row.bounds.maxY + max(3, apple.below) - 0.5), with: nil) === first)
    #expect(row.hitTest(CGPoint(x: 100, y: -10), with: nil) == nil)
  }

  /// The second tap of a quick finger can hit a key that has just appeared. And many tap the wide key as soon as they see
  /// the keyboard: "Insert" in its place would write old words into a new text.
  @Test func aQuickTapDoesNotHitANewKey() async throws {
    layOut()
    #expect(hits(row.dictate) && hits(row.delete))
    let offered = ContinuousClock.now
    row.offer = "Hello."
    layOut()
    #expect(hits(row.dictate), "a tap is lost as soon as there is an offer")
    try await Task.sleep(for: .seconds(0.8))
    row.offer = "Hello."  // again, as with every change of the dictation
    row.look = Look(.init(.all), on: .side)  // somebody turns the iPhone
    layOut()
    expect(!hits(row.accept) && !hits(row.discard), within: .seconds(1), since: offered, "the words would be elsewhere, or gone for good")
    try await Task.sleep(for: .seconds(0.3))
    #expect(hits(row.accept) && hits(row.discard))
  }

  /// The finger keeps its touch although the key under it has gone.
  @Test func anOfferDoesNotComeUnderAFingerThatDeletes() async throws {
    row.offer = "Hello."
    layOut()
    try await Task.sleep(for: .seconds(1.1))
    #expect(hits(row.accept) && hits(row.discard))
    row.delete.sendActions(for: .touchUpInside)
    #expect(!hits(row.accept) && !hits(row.discard), "who goes on deleting inserts old words")
  }

  /// Whoever throws one text away with a double tap has not read the next one.
  @Test func theNextOfferIsANewOne() async throws {
    row.offer = "Hello."
    layOut()
    try await Task.sleep(for: .seconds(1.1))
    #expect(hits(row.discard))
    row.offer = "Good morning."
    layOut()
    #expect(!hits(row.accept) && !hits(row.discard) && !hits(row.dictate), "the second tap throws away what nobody has read")
  }

  /// "Dictate" comes where "Insert" stood, and "Return" where ✕ stood.
  @Test func aSecondTapOnInsertDoesNothing() async throws {
    row.offer = "Hello."
    layOut()
    let places = [row.accept, row.discard].map { place($0).center }
    row.offer = nil
    layOut()
    #expect(places.allSatisfy { !(row.hitTest($0, with: nil) is UIControl) }, "the microphone opens, or the message is sent")
    try await Task.sleep(for: .seconds(0.4))
    #expect(hits(row.dictate))
  }

  // MARK: An offer, and what is missing

  @Test(arguments: Settings.Layout.allCases, AppleKeys.Screen.allCases)
  func anOfferHasItsPlace(layout: Settings.Layout, screen: AppleKeys.Screen) {
    choose(layout, on: screen)
    row.offer = "Good morning, this is a long text that does not fit."
    layOut()
    #expect(shown == (row.look.apple.isDuo ? ["next keyboard"] : []) + (layout == .all ? ["emoji"] : []) + ["dictate", "accept", "discard"])
    #expect(abs(row.dictate.frame.width - row.discard.frame.width) < 0.4)
    #expect(row.accept.frame.width > 130)
    #expect(row.accept.accessibilityLabel == "Insert. Good morning, this is a long text that does not fit.")
    #expect(labels(in: row.dictate).allSatisfy { $0.isHidden || $0.text?.isEmpty != false }, "half a word beside the symbol")
    row.offer = nil
    layOut()
    #expect(shown.contains("dictate") && !shown.contains("accept"))
    #expect(labels(in: row.dictate).contains { !$0.isHidden && $0.text == "Dictate" })
  }

  /// Nobody should insert what they cannot read, also with the largest letters of iOS.
  @Test(arguments: Settings.Size.allCases, [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
  func theWordsOfAnOfferCanBeRead(size: Settings.Size, letters: UIContentSizeCategory) throws {
    let window = try show()
    defer { window.isHidden = true }
    window.traitOverrides.preferredContentSizeCategory = letters
    for screen in AppleKeys.Screen.allCases {
      (row.look, row.offer) = (Look(.init(.all, size), on: screen), "Good morning, happy people who do not fit here.")
      layOut()
      row.accept.layoutIfNeeded()
      let lines = labels(in: row.accept).filter { !$0.isHidden && $0.text?.isEmpty == false }
      #expect(lines.count == (row.look.hasLowKeys ? 1 : 2))
      for line in lines {
        let frame = line.convert(line.bounds, to: row.accept)
        #expect(frame.minY >= -0.5 && frame.maxY <= row.accept.bounds.height + 0.5, "\(line.text!) on \(screen): \(frame)")
        #expect(line.bounds.height >= line.intrinsicContentSize.height - 1, "\(line.text!) is cut off on \(screen)")
        #expect(line.font.pointSize >= 11)
      }
    }
  }

  /// Nobody can dictate yet, and the globe is the only way to another keyboard on an iPhone Duo.
  @Test(arguments: Settings.Size.allCases, AppleKeys.Screen.allCases)
  func whileSomethingIsMissingThereAreNoKeys(size: Settings.Size, screen: AppleKeys.Screen) throws {
    (row.look, row.offer) = (Look(.init(.all, size), on: screen), "Hello.")
    for (missing, words, part) in [
      (.preparing(0), "One-time setup, please wait a minute", 0), (.preparing(0.95), "One-time setup, almost done", 0.95),
      (.unfinished, "One-time setup, open Yat Yat to finish it", nil),
      (.noFullAccess, "One-time setup, allow Full Access", nil),
    ] as [(SetupBar.State, String, Double?)] {
      row.missing = missing
      layOut()
      #expect(shown == (row.look.apple.isDuo ? ["next keyboard", "setup"] : ["setup"]))
      let setup = try #require(row.keys.last), label = try #require(labels(in: setup).first), bar = setup.subviews[1]
      #expect(setup.accessibilityLabel == words && label.text == words)
      #expect(label.intrinsicContentSize.width <= label.frame.width, "the words get smaller")
      #expect(setup.bounds.contains(label.frame) && bar.isHidden == (part == nil))
      #expect(abs(row.pixel(label.frame.minY) - label.frame.minY) < 0.01, "the words are soft")
      guard let part else {
        #expect(abs(label.frame.midY - setup.bounds.midY) <= 0.5, "there is room for a bar that nobody sees")
        continue
      }
      #expect(setup.bounds.contains(bar.frame) && !label.frame.intersects(bar.frame))
      #expect(abs(bar.subviews[0].frame.width - bar.bounds.width * part) < 0.01)
    }
    row.missing = nil
    #expect(row.keys.last === row.discard, "the offer is gone")
  }

  // MARK: Signs and colors

  /// The face on Apple's own key is a sign that Apple keeps for itself. Without it, another face has to do.
  @Test func theEmojiKeyLooksLikeApples() throws {
    let sign = try #require(row.emoji.configuration?.image), other = UIImage(systemName: "face.smiling")
    #expect(sign != other && "\(sign)".contains("emoji.face.grinning"), "\(sign)")
    #expect(Key("Emoji", "no.such.sign").configuration?.image == other)
  }

  @Test func theEmojiKeyShowsWhatItDoes() {
    let closed = row.emoji.configuration?.image
    row.hasEmoji = true
    #expect(row.emoji.accessibilityLabel == "Close emoji" && row.emoji.configuration?.image != closed)
    row.hasEmoji = false
    #expect(row.emoji.accessibilityLabel == "Emoji" && row.emoji.configuration?.image == closed)
  }

  @Test func theReturnKeyShowsWhatItDoes() {
    let first = row.newline.configuration?.image
    for (key, name, symbol) in [(.send, "Send", "arrow.up"), (.search, "Search", "magnifyingglass"), (.default, "Return", "return")]
      as [(UIReturnKeyType, String, String)] {
      row.returnKey = key
      #expect(row.newline.configuration?.image == UIImage(systemName: symbol))
      #expect(row.newline.accessibilityLabel == name && row.newline.accessibilityIdentifier == "return")
    }
    #expect(row.newline.configuration?.image == first)
  }

  @Test func theWideKeySaysWhatThereIsToKnow() {
    #expect(row.dictate.accessibilityValue == "Dictate")
    row.dictate.content = .init(detail: "Text follows, 3 s")
    #expect(row.dictate.accessibilityValue == "Dictate. Text follows, 3 s")
    row.dictate.content = .init(message: "Nothing heard")
    #expect(row.dictate.accessibilityValue == "Nothing heard")
  }

  /// The colors of Apple's keys for the light and the dark look of iOS, and the same corners, also when iOS has its largest
  /// letters.
  @Test(arguments: [(UIUserInterfaceStyle.light, 255, 255), (.dark, 68, 49)])
  func looksLikeApplesKeys(style: UIUserInterfaceStyle, key: Int, pressed: Int) throws {
    let window = try show()
    defer { window.isHidden = true }
    window.overrideUserInterfaceStyle = style
    window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
    row.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 32 / 255, alpha: 1) : UIColor(red: 226 / 255, green: 227 / 255, blue: 232 / 255, alpha: 1) }
    choose(.all)
    for isPressed in [false, true] {
      for key in row.keys { (key as? UIControl)?.isHighlighted = isPressed }
      layOut()
      let picture = try picture(of: row)
      for part in row.keys {
        // Beside the sign, where nothing but the key is, and in the corner.
        for place in [CGPoint(x: 8, y: part.bounds.midY), CGPoint(x: 5, y: 5)] {
          let shade = try shade(of: picture, at: row.convert(place, from: part))
          if isPressed, style == .light {
            #expect((230...250).contains(shade), "\(part.accessibilityIdentifier ?? "") does not show the touch")
          } else {
            #expect(abs(shade - (isPressed ? pressed : key)) <= 2, "\(part.accessibilityIdentifier ?? "") is \(shade) at \(place)")
          }
        }
      }
    }
  }

  // MARK: Helpers

  private var shown: [String] { row.keys.filter { !$0.isHidden }.map { $0.accessibilityIdentifier ?? "" } }

  private func choose(_ layout: Settings.Layout, on screen: AppleKeys.Screen = .upright) { row.look = Look(.init(layout), on: screen) }

  private func place(_ key: UIView) -> CGRect { row.convert(key.bounds, from: key) }

  private func hits(_ key: UIView) -> Bool { row.hitTest(place(key).center, with: nil) === key }

  private func labels(in view: UIView) -> [UILabel] { view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) } }

  private func layOut(width: CGFloat? = nil) {
    row.frame = CGRect(x: 0, y: 0, width: width ?? row.look.apple.screen.room, height: row.look.height)
    row.setNeedsLayout()
    row.layoutIfNeeded()
  }

  private func show() throws -> UIWindow {
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
    window.isHidden = false
    window.addSubview(row)
    return window
  }

  private func picture(of view: UIView) throws -> CGImage {
    let format = UIGraphicsImageRendererFormat()
    (format.scale, format.preferredRange) = (1, .standard)
    return try #require(UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { view.layer.render(in: $0.cgContext) }.cgImage)
  }

  /// The red of one pixel. All colors here are gray, or nearly.
  private func shade(of picture: CGImage, at place: CGPoint) throws -> Int {
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = try #require(CGContext(
      data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(picture, in: CGRect(x: -place.x.rounded(), y: place.y.rounded() - CGFloat(picture.height) + 1, width: CGFloat(picture.width), height: CGFloat(picture.height)))
    return Int(pixel[0])
  }
}

extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }
