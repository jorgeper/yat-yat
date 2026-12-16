import SwiftUI
import YatCore

/// What the keyboard shows while somebody speaks and before that, drawn by the keyboard's own views. Nobody speaks here,
/// so the voice is made up, as in Yat Yat.
struct Stage: UIViewRepresentable {
  let choices: Settings.Values
  // SwiftUI updates the view when one of these changes, but only if they are named here.
  @Environment(\.verticalSizeClass) private var height
  @Environment(\.dynamicTypeSize) private var letters

  func makeUIView(context: Context) -> StageView { StageView() }
  func updateUIView(_ view: StageView, context: Context) { view.show(choices) }
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: StageView, context: Context) -> CGSize? {
    uiView.show(choices)  // nothing in the environment changes when somebody turns an open Duo
    return CGSize(width: proposal.width ?? 0, height: uiView.height)
  }
}

final class StageView: UIView {
  /// What Yat Yat says in its own pictures. The last words are paler, because they can still change.
  private static let words = {
    let start = "Ship the release notes on Wednesday, then", all = "\(start) call the dentist"
    var words = LiveWords()
    for guess in [start, start, all, all] { words.guess(guess) }
    return words
  }()

  private let recording = RecordingView()
  private let row = KeyRow()
  /// Each stands on a panel like the one that iOS puts behind a keyboard: round at the top only, with some room below the
  /// keys, and with iOS's own globe there, except on the Duo and on the side.
  private lazy var panels = [recording, row].map { view in
    let panel = UIView()
    panel.backgroundColor = UIColor {
      $0.userInterfaceStyle == .dark ? UIColor(white: 32 / 255, alpha: 1) : UIColor(red: 226 / 255, green: 227 / 255, blue: 232 / 255, alpha: 1)
    }
    panel.cornerConfiguration = .uniformEdges(topRadius: .fixed(30), bottomRadius: .fixed(0))
    panel.addSubview(view)
    guard !Device.isDuo else { return panel }
    let globe = UIImageView(image: UIImage(systemName: "globe", withConfiguration: UIImage.SymbolConfiguration(pointSize: 27)))
    globe.tintColor = .label
    globe.center = CGPoint(x: 127 / 3, y: 0)
    panel.addSubview(globe)
    return panel
  }
  private var voice: Task<Void, Never>?

  init() {
    super.init(frame: .zero)
    isAccessibilityElement = true
    accessibilityLabel = "Preview of the keyboard"
    for panel in panels { addSubview(panel) }
    NotificationCenter.default.addObserver(self, selector: #selector(speak), name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// Only the keys that turn the page do something here.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let key = super.hitTest(point, with: event)
    return key === row.more || key === row.back ? key : nil
  }

  func show(_ choices: Settings.Values) {
    let size = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.size ?? .zero
    let look = Look(choices, on: .init(size: size, traits: traitCollection), for: traitCollection)
    (row.look, recording.look) = (look, look)
    recording.words = choices.showsPreview ? Self.words : nil
    setNeedsLayout()
  }

  /// What is free around the keys.
  private var room: UIEdgeInsets {
    let left = pixel(6.5)
    return UIEdgeInsets(top: 12, left: left, bottom: row.look.isLow ? 22 : Device.isDuo ? 34 : 64, right: 13 - left)
  }
  private let gap: CGFloat = 12
  var height: CGFloat { recording.height + row.look.height + 2 * (room.top + room.bottom) + gap }

  override func layoutSubviews() {
    super.layoutSubviews()
    var y: CGFloat = 0
    for (panel, (view, height)) in zip(panels, [(recording, recording.height), (row, row.look.height)] as [(UIView, CGFloat)]) {
      panel.frame = CGRect(x: 0, y: y, width: bounds.width, height: height + room.top + room.bottom)
      view.frame = panel.bounds.inset(by: room)
      if let globe = panel.subviews.last(where: { $0 is UIImageView }) {
        (globe.center.y, globe.isHidden) = (view.frame.maxY + 40, row.look.isLow)
      }
      y = panel.frame.maxY + gap
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    speak()
  }

  /// As if somebody had begun a moment ago. After a visit to another app, the time would be that of the visit.
  @objc private func speak() {
    voice?.cancel()
    recording.state = window == nil ? nil : .listening(since: .now - 7)
    guard window != nil else { return }
    voice = Task { [recording] in
      while !Task.isCancelled {
        let talk = max(0, sin(ProcessInfo.processInfo.systemUptime * 2.1)) * 0.7 + .random(in: 0..<0.25)
        recording.hear([talk])
        try? await Task.sleep(for: .milliseconds(40))
      }
    }
  }
}
