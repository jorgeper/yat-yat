import UIKit

/// The row of keys, and what takes its place while somebody speaks.
///
/// As little as possible moves, because the app behind the keyboard is what somebody looks at. A key at the edge that has
/// the same place in both only gets another sign. Everything else fades away, and the other comes.
class KeyPanel: UIView {
  let row = KeyRow()
  let recording = RecordingView()

  var look = Look() {
    didSet {
      guard look != oldValue else { return }
      (row.look, recording.look) = (look, look)
      setNeedsLayout()
      onResize()
    }
  }
  /// Nil while nobody speaks.
  var state: RecordingView.State? { didSet { if state != oldValue { show(oldValue) } } }
  /// Stands above the keys for a while: the emoji.
  var above: UIView? {
    didSet {
      guard above !== oldValue else { return }
      oldValue?.removeFromSuperview()
      if let above { addSubview(above) }
      row.hasEmoji = above != nil
      showOffer()
      setNeedsLayout()
      onResize()
    }
  }
  /// While one finger is still on the key for it, another one can have tapped "Dictate".
  func toggle(_ view: () -> UIView) { if state == nil { above = above == nil ? view() : nil } }
  /// Words that were said somewhere else. They take the place of other keys, so they wait while somebody uses those.
  var offer: String? { didSet { showOffer() } }
  private func showOffer() { row.offer = above == nil && row.page == 0 ? offer : nil }
  /// `height` has changed.
  var onResize: () -> Void = {}

  /// Taps that follow within this time come from the same quick finger, as in iOS.
  static let doubleTap = Duration.seconds(0.35)
  /// For what cannot be undone: a return can send the message, and what was deleted is gone.
  static let longDoubleTap = Duration.seconds(0.5)
  /// Above the keys. iOS leaves 5 or 12 points more there on the Duo, where Apple's own keys have 13. On the other iPhones
  /// it leaves 17, as much as above Apple's keys, or nothing in an app that has just started. A keyboard cannot tell, and
  /// with less than this the round corners of iOS's panel would cut into the keys.
  private static let top: CGFloat = 8

  /// When somebody began to speak, or has ended.
  private var turned: ContinuousClock.Instant?

  init() {
    super.init(frame: .zero)
    backgroundColor = .black.withAlphaComponent(0.001)  // iOS drops touches that land on nothing drawn
    recording.isHidden = true
    for view in [row, recording] { addSubview(view) }
    row.onTurn = { [weak self] in
      self?.above = nil  // the key that takes the emoji away is on one page only
      self?.showOffer()
    }
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// iOS gives a keyboard another height in one jump, and the app behind it jumps, too. So it changes only for the words
  /// and the emoji.
  var height: CGFloat {
    Self.top + look.apple.below
      + (state != nil ? recording.height : look.height + (above == nil ? 0 : look.emojiHeight + look.apple.gap))
  }
  static func height(_ look: Look) -> CGFloat { top + look.height + look.apple.below }

  /// Both stand at the bottom, so that they never move when the keyboard grows above them.
  override func layoutSubviews() {
    super.layoutSubviews()
    // With less than no width, as before iOS gives this view its size, UIKit would move the contents aside for good.
    let width = max(0, safeAreaLayoutGuide.layoutFrame.width - 2 * look.apple.margin)
    let left = pixel(safeAreaInsets.left + look.apple.margin), bottom = bounds.height - look.apple.below
    for (view, height) in [(row, look.height), (recording, recording.height)] as [(UIView, CGFloat)] {
      view.bounds.size = CGSize(width: width, height: height)
      view.center = CGPoint(x: left + width / 2, y: bottom - height / 2)
    }
    let top = bottom - look.height - look.apple.gap - look.emojiHeight
    above?.frame = CGRect(x: left, y: top, width: width, height: look.emojiHeight)
  }

  /// Whether the dictation began so near to ✕ that the same finger finds it there when it wants to stop.
  var beganAtCancel: Bool {
    let cancel = recording.cancel
    return DictateKey.touched.map { $0 < cancel.convert(cancel.bounds, to: nil).maxX + 36 } ?? false
  }

  private func show(_ old: RecordingView.State?) {
    if let state { (recording.state, above) = (state, nil) }
    guard (state == nil) != (old == nil) else { return }
    let now = ContinuousClock.now
    turned = now
    if state == nil { row.come() }
    onResize()
    let begins = state != nil, isCalm = UIAccessibility.isReduceMotionEnabled, content = recording.content
    var keys = row.keys, others: [UIView] = [content]
    UIView.performWithoutAnimation {
      setNeedsLayout()
      layoutIfNeeded()
      // Quick fingers can turn it around before the last change is over. Then it goes back from where it is.
      if begins, recording.isHidden { (content.alpha, content.transform) = (0, isCalm ? .identity : .init(scaleX: 0.9, y: 0.9)) }
      for key in [recording.cancel, recording.stop] {
        if let twin = keys.firstIndex(where: { isSamePlace($0, key) }) {
          (key.alpha, keys.remove(at: twin).alpha) = begins ? (1, 0) : (0, 1)
        } else {
          others.append(key)
          if begins, recording.isHidden { key.alpha = 0 }
        }
      }
      if !begins, row.isHidden { for key in keys { key.alpha = 0 } }
      for view in [row, recording] { view.isHidden = false }
    }
    guard window != nil else { return hasChanged() }
    func fade(_ views: [UIView], to alpha: CGFloat) {
      // What comes waits a little, so that both can never be read at once.
      UIView.animate(withDuration: alpha == 0 ? 0.1 : 0.18, delay: alpha == 0 ? 0 : 0.07, options: .allowUserInteraction) {
        for view in views { view.alpha = alpha }
      } completion: { _ in
        if alpha == 1, self.turned == now { self.hasChanged() }
      }
    }
    fade(keys, to: begins ? 0 : 1)
    fade(others, to: begins ? 1 : 0)
    UIView.animate(springDuration: 0.4, options: .allowUserInteraction) { content.transform = .identity }
  }

  /// The last digits can differ, because the two stand in different views.
  private func isSamePlace(_ key: UIView, _ other: UIView) -> Bool {
    let (key, other) = (key.convert(key.bounds, to: self), other.convert(other.bounds, to: self))
    return abs(key.minX - other.minX) < 0.5 && abs(key.maxX - other.maxX) < 0.5
  }

  /// What nobody sees any more draws nothing.
  private func hasChanged() {
    (row.isHidden, recording.isHidden) = (state != nil, state == nil)
    for view in row.all + [recording.cancel, recording.stop, recording.content] { view.alpha = 1 }  // the layout can have changed
    recording.content.transform = .identity
    if state == nil { recording.state = nil }
  }

  /// The second tap of a quick finger would end at once what the first one has begun.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if let turned, ContinuousClock.now - turned < Self.doubleTap { return nil }
    return super.hitTest(point, with: event)
  }
}
