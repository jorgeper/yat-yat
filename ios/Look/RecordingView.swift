import UIKit
import YatCore

/// What takes the place of the keys while somebody speaks: a red dot, Yat Yat's effect and the time, between two keys. The
/// words stand above them, if the operator wants to see them there. All of it stands on the panel of iOS itself, because a
/// box on a panel would be a frame within a frame.
///
/// On the Mac, the round button throws the dictation away, and a hotkey ends it. An iPhone has no hotkey, so here a second
/// key ends it. A tap on the effect or the time does that, too, because nobody should have to aim. The one for throwing it
/// away is at the other side. Where a dictation can begin there, the keyboard asks first.
final class RecordingView: UIView {
  enum State: Equatable {
    /// The microphone was asked for. Words spoken now would be lost.
    case starting
    case listening(since: Date)
    /// iOS has taken the microphone away for a while.
    case paused
  }

  var look = Look() { didSet { if look != oldValue { paint() } } }
  /// Nil when the words go straight into the text field. Then there is only one line.
  var words: LiveWords? { didSet { if words != oldValue { showWords() } } }
  /// Takes the place of the words. In one line it takes the place of the effect, which is less important.
  var notice: String? { didSet { if notice != oldValue { showWords() } } }
  /// Nil while nobody speaks.
  var state: State? { didSet { if state != oldValue { show() } } }
  let cancel = Key("Cancel", "xmark")
  let stop = Key("Stop", "stop.fill", color: .systemRed)
  /// All that stands between the two keys and above them.
  let content = UIView()

  private let text = LiveText()
  private let dot = UIView()
  let effect = EffectView()
  private let timer = UILabel()
  private(set) var clock: Task<Void, Never>?

  init() {
    super.init(frame: .zero)
    content.isUserInteractionEnabled = false
    for view in [text, dot, effect, timer] { content.addSubview(view) }
    for view in [content, cancel, stop] { addSubview(view) }
    dot.backgroundColor = .systemRed
    timer.textColor = .secondaryLabel
    timer.accessibilityIdentifier = "timer"
    paint()
    show()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// How loud it was, 30 times a second.
  func hear(_ levels: [Double]) { if case .listening = state { effect.hear(levels) } }

  // MARK: What it shows

  private func paint() {
    (effect.kind, cancel.look, stop.look) = (look.effect, look, look)
    timer.font = .monospacedDigitSystemFont(ofSize: look.time, weight: .regular)
    showWords()
  }

  private func show() {
    clock?.cancel()
    (effect.isOn, effect.isWaiting) = (state != nil, state == .starting)
    if case .listening(let start) = state {
      showTime(since: start)
      clock = Task { [weak self] in  // it ends with this view, which iOS can take away while somebody speaks
        while !Task.isCancelled, self?.showTime(since: start) != nil { try? await Task.sleep(for: .seconds(0.25)) }
      }
    } else if state == .starting {
      timer.text = "0:00"
    }
    pulse()
    showWords()
  }

  private func showTime(since start: Date) {
    let seconds = max(0, Int(Date.now.timeIntervalSince(start)))
    let time = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    if timer.text?.count != time.count { setNeedsLayout() }  // all digits are equally wide
    if timer.text != time { timer.text = time }
  }

  private func showWords() {
    text.size = words == nil ? look.notice : look.text
    if let notice {
      text.content = .hint(notice, isFaint: true)
    } else if let words, !words.isEmpty {
      text.content = .words(words)
    } else if case .listening = state {
      text.content = .hint("Listening…", isFaint: false)
    } else {  // nobody listens
      text.content = .hint("", isFaint: false)
    }
    effect.isHidden = words == nil && notice != nil
    text.isHidden = words == nil && notice == nil
    setNeedsLayout()
  }

  private func pulse() {
    dot.layer.removeAllAnimations()
    guard case .listening = state else { return dot.alpha = 0.35 }
    dot.alpha = 1
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let pulse = CABasicAnimation(keyPath: "opacity")
    (pulse.fromValue, pulse.toValue, pulse.duration) = (1, 0.35, 0.8)
    (pulse.autoreverses, pulse.repeatCount) = (true, .infinity)
    pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    dot.layer.add(pulse, forKey: "pulse")
  }

  /// iOS ends all animations of a view that leaves its window.
  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { pulse() }
  }

  // MARK: Where it stands

  private static let gap: CGFloat = 12
  /// Above the words, and between them and the line with the effect.
  private static let above: CGFloat = 4, between: CGFloat = 6
  /// On the wide screen of the iPhone Duo, a wider effect would only cost more.
  private static let widest: CGFloat = 400

  /// An iPhone on its side has room for the words only beside the effect.
  private var hasWordsAbove: Bool { words != nil && !look.isLow }
  var height: CGFloat { look.height + (hasWordsAbove ? Self.above + LiveText.height(look.text) + Self.between : 0) }

  override func layoutSubviews() {
    super.layoutSubviews()
    let line = CGRect(x: 0, y: bounds.height - look.height, width: bounds.width, height: look.height)
    let small = look.apple.width(in: bounds.width), last = pixel(bounds.width - small)  // as in the row of keys
    // Not its frame, because it can be a little smaller while it comes.
    (content.bounds, content.center) = (bounds, CGPoint(x: bounds.midX, y: bounds.midY))
    cancel.frame = CGRect(x: 0, y: line.minY, width: pixel(small), height: line.height)
    stop.frame = CGRect(x: last, y: line.minY, width: pixel(bounds.width) - last, height: line.height)

    func place(_ view: UIView, x: CGFloat, _ size: CGSize) {
      view.bounds.size = size
      view.center = CGPoint(x: pixel(x) + size.width / 2, y: pixel(line.midY - size.height / 2) + size.height / 2)
    }
    place(dot, x: cancel.frame.maxX + Self.gap, CGSize(width: look.dot, height: look.dot))
    dot.layer.cornerRadius = look.dot / 2
    let time = timer.sizeThatFits(bounds.size), width = time.width.rounded(.up)
    place(timer, x: stop.frame.minX - Self.gap - width, CGSize(width: width, height: time.height))

    var room = CGRect(x: dot.frame.maxX + Self.gap, y: line.minY, width: 0, height: line.height)
    room.size.width = max(0, timer.frame.minX - Self.gap - room.minX)
    let words = LiveText.height(text.size)
    if hasWordsAbove {
      text.frame = CGRect(x: 6, y: Self.above, width: max(0, bounds.width - 12), height: words)
    } else if self.words != nil {  // side by side
      let part = min(120, room.width / 3)
      text.frame = CGRect(x: room.minX + part + Self.gap, y: pixel(line.midY - words / 2), width: room.width - part - Self.gap, height: words)
      room.size.width = part
    } else {
      text.frame = CGRect(x: room.minX, y: pixel(line.midY - words / 4), width: room.width, height: words / 2)
    }
    let part = min(Self.widest, room.width)
    place(effect, x: room.midX - part / 2, CGSize(width: part, height: look.effectHeight))
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { look.apple.area(around: bounds).contains(point) }

  /// A finger beside a key means that key, as in the row of keys. One on the effect or the time ends the dictation, too, but
  /// not before the first sound, because the finger that has tapped "Dictate" can still be there.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let key = super.hitTest(point, with: event)
    guard key === self, look.apple.area(around: cancel.frame.union(stop.frame)).contains(point) else { return key }
    if point.x < cancel.frame.maxX { return cancel }
    let end = state == .starting ? stop.frame.minX : cancel.frame.maxX + Self.gap
    return point.x > end ? stop : key
  }
}
