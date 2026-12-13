import UIKit
import YatCore

/// The big button. While listening it is red, and a lighter bar grows with the loudness, so that the operator sees
/// that the phone hears.
final class MicrophoneButton: UIControl {
  private let icon = UIImageView()
  private let title = UILabel()
  private let loudness = UIView()
  private var level = 0.0

  init() {
    super.init(frame: .zero)
    layer.cornerRadius = 26
    layer.cornerCurve = .continuous
    clipsToBounds = true

    loudness.backgroundColor = .white.withAlphaComponent(0.25)
    loudness.isUserInteractionEnabled = false
    addSubview(loudness)

    icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 36, weight: .semibold)
    icon.contentMode = .center
    icon.tintColor = .white
    title.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
    title.textColor = .white
    title.textAlignment = .center
    let stack = UIStackView(arrangedSubviews: [icon, title])
    stack.axis = .vertical
    stack.spacing = 4
    stack.isUserInteractionEnabled = false
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])

    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityIdentifier = "microphone"
    accessibilityLabel = "Dictate"
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func show(_ phase: DictationCenter.Phase, level: Double, since: Date?) {
    let look = Look(phase)
    backgroundColor = look.color
    icon.image = UIImage(systemName: look.symbol)
    title.text = since.map { "\(look.title)  \(Self.time(since: $0))" } ?? look.title
    accessibilityValue = look.title
    self.level = level
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let height = bounds.height * level
    loudness.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
  }

  private static func time(since start: Date) -> String {
    Duration.seconds(Date.now.timeIntervalSince(start)).formatted(.time(pattern: .minuteSecond))
  }

  private struct Look {
    var title: String
    var symbol: String
    var color: UIColor

    init(_ phase: DictationCenter.Phase) {
      switch phase {
      case .ready: self.init("Dictate", "mic.fill", .systemBlue)
      case .starting: self.init("Starting", "mic", .systemGray)
      case .listening: self.init("Listening", "stop.fill", .systemRed)
      case .interrupted: self.init("Interrupted", "pause.fill", .systemOrange)
      case .stopping: self.init("Stopping", "ellipsis", .systemGray)
      case .refused: self.init("Not possible", "mic.slash.fill", .systemGray)
      }
    }

    private init(_ title: String, _ symbol: String, _ color: UIColor) {
      (self.title, self.symbol, self.color) = (title, symbol, color)
    }
  }
}
