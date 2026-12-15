import UIKit

/// Stands in the place of the keys until somebody can dictate. Keys that do nothing would only ask for taps.
final class SetupBar: UIView {
  enum State: Equatable {
    /// iOS gets the speech model ready, once after every install and every update. How much is probably done, from 0 to 1.
    case preparing(Double)
    /// Something is missing, and the app leads to it.
    case unfinished
    /// The app cannot see that Full Access was taken away.
    case noFullAccess
  }

  var state = State.preparing(0) { didSet { if state != oldValue { show() } } }
  var look = Look() { didSet { if look != oldValue { paint() } } }

  private let words = UILabel()
  private let track = UIView()
  private let bar = UIView()

  init() {
    super.init(frame: .zero)
    for view in [words, track] { addSubview(view) }
    track.addSubview(bar)
    (words.textColor, words.textAlignment) = (.label, .center)
    (words.adjustsFontSizeToFitWidth, words.minimumScaleFactor) = (true, 0.7)
    (track.backgroundColor, bar.backgroundColor) = (.quaternaryLabel, .label)
    isAccessibilityElement = true
    (accessibilityIdentifier, accessibilityTraits) = ("setup", .updatesFrequently)
    paint()
    show()
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  private func paint() {
    words.font = .systemFont(ofSize: look.time, weight: .medium)
    setNeedsLayout()
  }

  private func show() {
    words.text = switch state {
    case .preparing(let part): part < 0.93 ? "One-time setup, please wait a minute" : "One-time setup, almost done"
    case .unfinished: "One-time setup, open Yat Yat to finish it"
    case .noFullAccess: "One-time setup, allow Full Access"
    }
    track.isHidden = part == nil
    (accessibilityLabel, accessibilityValue) = (words.text, part.map { "\(Int($0 * 100)) %" })
    setNeedsLayout()
    // The keyboard looks twice a second how far it is, and the bar moves on between two looks.
    if window != nil { UIView.animate(withDuration: 0.5, delay: 0, options: .curveLinear) { self.layoutIfNeeded() } }
  }

  private var part: Double? { if case .preparing(let part) = state { part } else { nil } }

  private static let height: CGFloat = 3, gap: CGFloat = 8, widest: CGFloat = 220

  override func layoutSubviews() {
    super.layoutSubviews()
    let line = words.font.lineHeight.rounded(.up)
    let top = pixel((bounds.height - line - (part == nil ? 0 : Self.gap + Self.height)) / 2)
    words.frame = CGRect(x: 8, y: top, width: max(0, bounds.width - 16), height: line)
    let width = min(Self.widest, max(0, bounds.width - 32))
    track.frame = CGRect(x: (bounds.width - width) / 2, y: top + line + Self.gap, width: width, height: Self.height)
    bar.frame = CGRect(x: 0, y: 0, width: width * (part ?? 0), height: Self.height)
    for view in [track, bar] { view.layer.cornerRadius = Self.height / 2 }
  }
}
