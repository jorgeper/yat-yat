import UIKit
import YatCore

/// All keys of the keyboard, in one row. The operator chooses how they share it.
final class KeyRow: UIView, UIGestureRecognizerDelegate {
  let globe = Key("Next keyboard", "globe")
  let emoji = Key("Emoji", Key.emoji)
  let dictate = DictateKey()
  private let setup = SetupBar()
  let accept = Key("Accept", nil)
  let discard = Key("Discard", "xmark")
  let delete = Key("Delete", "delete.left")
  let newline = Key("Return", "return")
  let more = Key("More keys", "chevron.right")
  let back = Key("Back", "chevron.left")
  let settings = Key("Settings", "slider.horizontal.3")

  var look = Look() { didSet { if look != oldValue { paint() } } }
  /// Words that were said somewhere else.
  var offer: String? {
    didSet {
      guard offer != oldValue else { return }
      showKeys()
      if oldValue != nil { come() }  // other words are another key, and without any, "Dictate" stands where "Insert" was
    }
  }
  /// The emoji are there, and the same key takes them away.
  var hasEmoji = false {
    didSet { if hasEmoji != oldValue { emoji.show(hasEmoji ? "Close emoji" : "Emoji", hasEmoji ? "chevron.down" : Key.emoji) } }
  }
  /// What is still missing. Until then, there is only the way to another keyboard.
  var missing: SetupBar.State? {
    didSet {
      if let missing { setup.state = missing }
      guard (missing == nil) != (oldValue == nil) else { return }
      guard missing == nil, window != nil else { return showKeys() }
      UIView.transition(with: self, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
        UIView.performWithoutAnimation {  // otherwise the keys would slide into their places
          self.showKeys()
          self.layoutIfNeeded()
        }
      }
    }
  }
  /// What the app does after a return. Apple's keyboard shows it with the same signs.
  var returnKey = UIReturnKeyType.default {
    didSet {
      let (name, symbol) = switch returnKey {
      case .send: ("Send", "arrow.up")
      case .search, .google, .yahoo: ("Search", "magnifyingglass")
      case .next: ("Next", "arrow.right")
      case .go, .route, .join, .continue: ("Go", "arrow.right")
      case .done: ("Done", "checkmark")
      default: ("Return", "return")
      }
      if returnKey != oldValue { newline.show(name, symbol) }
    }
  }
  var onDictate: () -> Void = {}
  var onTurn: () -> Void = {}

  /// Everything but the globe. It slides from one page to the next.
  private let strip = UIView()
  private(set) var page = 0
  /// Keys that have just come, and when.
  private var new: (keys: [UIView], since: ContinuousClock.Instant) = ([], .now)
  /// When a finger has left "Delete".
  private var deleted: ContinuousClock.Instant?

  init() {
    super.init(frame: .zero)
    accept.configuration?.titleLineBreakMode = .byTruncatingTail
    accept.configuration?.subtitleLineBreakMode = .byTruncatingTail
    accept.configuration?.contentInsets.leading = 12
    strip.clipsToBounds = true
    for key in all { strip.addSubview(key) }
    for view in [strip, globe] { addSubview(view) }  // the globe does not slide
    // On touch-down: a dictation should not lose the time a finger needs to lift. Apple's key for the digits does the same.
    dictate.addAction(UIAction { [weak self] _ in self?.onDictate() }, for: .touchDown)
    more.addAction(UIAction { [weak self] _ in self?.turn(to: 1) }, for: .touchDown)
    back.addAction(UIAction { [weak self] _ in self?.turn(to: 0) }, for: .touchDown)
    newline.addAction(UIAction { [weak self] _ in
      if self?.returnKey != .default { self?.turn(to: 0) }  // the message is sent, and the next one begins
    }, for: .touchUpInside)
    delete.addAction(UIAction { [weak self] _ in self?.deleted = .now }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
    let swipe = UIPanGestureRecognizer(target: self, action: #selector(swiped))
    swipe.delegate = self
    strip.addGestureRecognizer(swipe)
    paint()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  var all: [UIView] { [setup, dictate] + smallKeys }
  private var smallKeys: [Key] { [globe, emoji, accept, discard, delete, newline, more, back, settings] }

  /// What stands in the strip, page by page and from left to right.
  private var pages: [[UIView]] {
    if missing != nil { return [[setup]] }
    if offer != nil { return [(look.layout == .all ? [emoji] : []) + [dictate, accept, discard]] }
    return switch look.layout {
    case .all: [[emoji, dictate, delete, newline]]
    case .pages: [[dictate, more], [back, emoji, settings, delete, newline]]
    case .noEmoji: [[dictate, delete, newline]]
    }
  }

  /// The ones that can be seen, from left to right.
  var keys: [UIView] { (look.apple.isDuo ? [globe] : []) + pages[page] }

  private func paint() {
    (dictate.look, setup.look) = (look, look)
    for key in smallKeys { key.look = look }
    // As on "Dictate". Otherwise the words would grow with the text size of iOS, and the key does not.
    func letters(_ points: CGFloat) -> UIConfigurationTextAttributesTransformer {
      .init { var text = $0; text.font = .systemFont(ofSize: points); return text }
    }
    accept.configuration?.titleTextAttributesTransformer = letters(look.title)
    accept.configuration?.subtitleTextAttributesTransformer = letters(look.title * 13 / 17)
    showKeys()
  }

  private func showKeys() {
    let old = all.filter { !$0.isHidden }
    accept.configuration?.title = look.hasLowKeys ? "Insert “\(offer ?? "")”" : "Insert"
    accept.configuration?.subtitle = look.hasLowKeys ? nil : offer
    accept.accessibilityLabel = "Insert. \(offer ?? "")"
    if page >= pages.count { page = 0 }
    for key in all { key.isHidden = !keys.contains(key) }
    let late = keys.filter { !old.contains($0) }
    if !late.isEmpty { new = (late, .now) }
    setNeedsLayout()
  }

  /// All keys are new, also one that stood there before in another width or with another meaning.
  func come() { new = (keys, .now) }

  /// How wide it is. The others share what is left.
  private func width(of key: UIView, on page: Int, small: CGFloat) -> CGFloat? {
    switch key {
    case setup, accept: nil
    case dictate: offer == nil ? nil : small
    // As wide as the two keys at the other side, so that "Dictate" is in the middle.
    case emoji where page == 0 && !look.apple.isDuo: 2 * small + look.apple.gap
    // On the second page, "Return" stays where it is in the other layouts, and no tap that is meant for "Delete" finds it.
    case emoji, delete: page == 1 ? nil : small
    default: small
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let gap = look.apple.gap, hasGlobe = look.apple.isDuo, small = look.apple.width(in: bounds.width)
    globe.frame = CGRect(x: 0, y: 0, width: pixel(small), height: bounds.height)
    // What slides disappears at the edge of the screen, or at the globe.
    let left = hasGlobe ? small + gap : 0, edge = pixel(left - (hasGlobe ? gap / 2 : frame.minX))
    strip.frame = CGRect(x: edge, y: 0, width: pixel(bounds.width + frame.minX) - edge, height: bounds.height)
    for (number, keys) in pages.enumerated() {
      let widths = keys.map { width(of: $0, on: number, small: small) }, room = bounds.width - left - CGFloat(keys.count - 1) * gap
      let rest = (room - widths.reduce(0) { $0 + ($1 ?? 0) }) / CGFloat(widths.count { $0 == nil })
      let start = CGFloat(number) * strip.bounds.width - edge
      var x = left
      for (key, width) in zip(keys, widths) {
        let end = x + (width ?? rest)
        key.frame = CGRect(x: start + pixel(x), y: 0, width: pixel(end) - pixel(x), height: bounds.height)
        x = end + gap
      }
    }
    strip.bounds.origin.x = CGFloat(page) * strip.bounds.width
  }

  /// Slides to another page. Who wants less movement sees one fade into the other.
  func turn(to next: Int, isAnimated: Bool = true, isCalm: Bool = UIAccessibility.isReduceMotionEnabled) {
    guard next != page, pages.indices.contains(next) else { return }
    let old = pages[page]
    page = next
    onTurn()
    showKeys()
    come()  // an offer can have waited for this page, and its keys are there already
    guard isAnimated, window != nil else { return }
    if isCalm {
      UIView.transition(with: strip, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
        UIView.performWithoutAnimation { self.layoutIfNeeded() }  // otherwise they would slide, too
      }
    } else {
      for key in old { key.isHidden = false }
      UIView.animate(springDuration: 0.35, bounce: 0, options: .allowUserInteraction) {
        self.layoutIfNeeded()
      } completion: { [weak self] _ in
        guard let self else { return }
        for key in old where !keys.contains(key) { key.isHidden = true }
      }
    }
    UIAccessibility.post(notification: .layoutChanged, argument: pages[page].first)
  }

  /// The way back to the first page. It begins when a finger has moved by 10 points. From then on the key below it does
  /// nothing any more, so that a slow swipe that began on "Return" sends no message.
  @objc private func swiped(_ swipe: UIPanGestureRecognizer) {
    let end = swipe.translation(in: self).x + swipe.velocity(in: self).x / 10  // where a quick finger was going
    if swipe.state == .ended, end > 20 { turn(to: 0) }
  }

  /// "Delete" begins as soon as a finger touches it, and goes on while it is held.
  func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { page == 1 && touch.view !== delete }

  /// The speed and not the way, because UIKit has taken the first 10 points off the way, and that can be all of it.
  override func gestureRecognizerShouldBegin(_ swipe: UIGestureRecognizer) -> Bool {
    guard let speed = (swipe as? UIPanGestureRecognizer)?.velocity(in: self) else { return true }
    return abs(speed.x) > abs(speed.y)
  }

  /// A finger between two keys or beside them means the nearest one, as on Apple's keyboard.
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { look.apple.area(around: bounds).contains(point) }

  /// The second tap of a quick finger could hit a key that has just come there. And many tap the wide key as soon as they
  /// see the keyboard, where "Insert" stands instead when there is an offer. That would write old words into a new text.
  /// Such a tap lands on the strip, where a swipe can still begin.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard super.hitTest(point, with: event) != nil else { return nil }  // it is hidden, or somebody taps elsewhere
    let place = CGPoint(x: min(max(point.x, 0), bounds.maxX), y: bounds.midY)
    let key = keys.first { convert($0.bounds, from: $0).insetBy(dx: -look.apple.gap / 2 - 0.5, dy: 0).contains(place) }
    let now = ContinuousClock.now
    // Somebody who deletes quickly can slip to the key beside it, and that could send the message.
    if key === newline, let deleted, now - deleted < .seconds(0.3) { return strip }
    guard let key, new.keys.contains(key) else { return key }
    // An offer can come while a finger still holds "Delete", which stood there.
    let since = key === accept || key === discard ? max(new.since, deleted ?? new.since) : new.since
    let wait = switch key {
    case accept, discard, settings: Duration.seconds(1)
    case newline, delete: KeyPanel.longDoubleTap
    default: KeyPanel.doubleTap
    }
    return now - since < wait ? strip : key
  }
}
