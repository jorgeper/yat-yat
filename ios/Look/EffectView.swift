import UIKit
import YatEffects

/// Moves with the voice while somebody speaks.
final class EffectView: UIView {
  var kind = EffectKind.ribbon { didSet { if kind != oldValue { begin() } } }
  var isOn = false { didSet { if isOn != oldValue { begin() } } }
  /// Before the first sound, it shows its first picture.
  var isWaiting = false { didSet { if isWaiting != oldValue { run() } } }

  /// How evenly the pictures came.
  struct Pace: Equatable {
    var rate = 60.0
    var pictures = 0
    var late = 0
    var longestGap = 0.0

    mutating func count(_ gap: Double) {
      pictures += 1
      if gap > 1.2 / rate { late += 1 }
      longestGap = max(longestGap, gap)
    }
  }
  private(set) var pace = Pace()

  private var engine: EffectEngine?
  /// The size that it was made for.
  private var size = CGSize.zero
  private var levels = LevelQueue()
  private var lastPicture: Double?
  /// iOS calls it only while the view is in a window. Left to itself, it only watches: after one picture that looks like
  /// the last, everything would stand still until something else on the screen changes.
  private lazy var link = {
    let link = UIUpdateLink(view: self) { [weak self] _, info in self?.advance(to: info.modelTime) }
    link.requiresContinuousUpdates = true
    return link
  }()

  override init(frame: CGRect) {
    super.init(frame: frame)
    (isOpaque, isUserInteractionEnabled, contentMode) = (false, false, .redraw)
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in view.begin() }
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func hear(_ new: [Double]) { levels.add(new) }

  private func begin() {
    size = bounds.size
    guard size.width > 0, size.height > 0 else { return }  // it begins when it has a place
    let isCalm = UIAccessibility.isReduceMotionEnabled
    let rate = isCalm ? 30.0 : 60
    if isOn {
      let colors = traitCollection.userInterfaceStyle == .dark ? EffectColors.dark : .light
      engine = EffectEngine(kind, colors: colors, size: size, isCalm: isCalm)
      pace.rate = rate
    } else {
      (engine, pace) = (nil, Pace())
      layer.contents = nil  // up to half a megabyte
    }
    link.preferredFrameRateRange = .init(minimum: Float(rate), maximum: Float(rate), preferred: Float(rate))
    run()
    if isOn { setNeedsDisplay() }
  }

  private func run() {
    lastPicture = nil
    link.isEnabled = isOn && !isWaiting
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if bounds.size != size { begin() }
  }

  private func advance(to time: TimeInterval) {
    if let lastPicture { pace.count(time - lastPicture) }
    lastPicture = time
    for level in levels.take(at: time) { engine?.hear(level) }
    if engine?.advance(to: time) == true { setNeedsDisplay() }
  }

  override func draw(_ rect: CGRect) {
    if let context = UIGraphicsGetCurrentContext() { engine?.draw(in: context) }
  }
}
