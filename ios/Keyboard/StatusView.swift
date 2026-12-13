import UIKit
import YatCore

/// What the keyboard says, and beside it what it offers.
final class StatusView: UIStackView {
  private let text = LiveText()
  private let offers = UIStackView()
  private let onChoose: (Status.Offer) -> Void
  private var status = Status(text: Transcript.Preview())
  private var changedAt = ContinuousClock.now

  init(onChoose: @escaping (Status.Offer) -> Void) {
    self.onChoose = onChoose
    super.init(frame: .zero)
    text.accessibilityIdentifier = "status"
    offers.isHidden = true
    offers.axis = .vertical
    offers.distribution = .fillEqually
    offers.spacing = 8
    let width = offers.widthAnchor.constraint(equalToConstant: 104)
    width.priority = .init(999)  // a hidden column has no width
    width.isActive = true
    spacing = 8
    addArrangedSubview(text)
    addArrangedSubview(offers)
  }

  required init(coder: NSCoder) { fatalError("not used") }

  func show(_ new: Status) {
    guard new != status else { return }
    status = new
    changedAt = .now
    text.text = Self.styled(new.text)
    offers.isHidden = new.offers.isEmpty
    for button in offers.arrangedSubviews { button.removeFromSuperview() }
    for offer in new.offers { offers.addArrangedSubview(button(offer)) }
  }

  private func button(_ offer: Status.Offer) -> UIButton {
    var configuration = UIButton.Configuration.gray()
    configuration.attributedTitle = AttributedString(offer.rawValue, attributes: .init([.font: UIFont.systemFont(ofSize: 15)]))
    configuration.contentInsets = .zero
    configuration.baseForegroundColor = .label
    let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.chose(offer) })
    button.accessibilityIdentifier = offer.rawValue.lowercased()
    return button
  }

  private func chose(_ offer: Status.Offer) {
    // The second tap of a quick finger would hit what has just taken the place of the first button.
    if ContinuousClock.now - changedAt > .seconds(0.3) { onChoose(offer) }
  }

  private static func styled(_ preview: Transcript.Preview) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for (text, color) in [(preview.settled, UIColor.label), (preview.tentative, .secondaryLabel)] where !text.isEmpty {
      if result.length > 0 { result.append(NSAttributedString(string: " ")) }
      result.append(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 20), .foregroundColor: color]))
    }
    return result
  }
}
