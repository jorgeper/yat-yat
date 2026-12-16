import AVFAudio
import UIKit
import WebKit
import YatCore

/// The microphone of the keyboard. iOS refuses a keyboard direct use of it, but Apple's web process can record for a
/// web page that the keyboard shows. So this shows a tiny, nearly invisible page, Microphone.html.
///
/// There is one per process. It moves to the newest keyboard view, because WebKit only records for a page in a window.
@MainActor
final class WebMicrophone: NSObject, Microphone {
  var onEvent: ((Int, MicrophoneEvent) -> Void)?

  private enum Timing {
    static let loading = Duration.seconds(5)
    /// For a page that was loaded earlier. iOS may have frozen or ended it since.
    static let waking = Duration.seconds(1)
    /// Opening can hang without an error, for example when iOS has just woken the keyboard.
    static let firstSound = Duration.seconds(3)
    static let firstSoundOverBluetooth = Duration.seconds(8)
    static let closing = Duration.seconds(2)
    static let signOfLife = Duration.seconds(1)
    /// So many seconds an open microphone waits for a tap. iOS shows its orange dot meanwhile.
    static let readiness = 10
  }

  enum Page { case loading, waking, ready }

  private struct Recording {
    enum Stage {
      /// Is there an `obstacle`?
      case checking
      case waitingForPage
      /// The page was told to open the microphone.
      case asked
      case stopping
    }
    let number: Int
    var stage = Stage.checking
    var isSecondTry = false
    var hasSound = false
  }

  private let events: Events
  private let source: String
  private let obstacle: @MainActor () async -> MicrophoneFailure?
  /// Whether the microphone may be open while nobody dictates. Asked whenever the keyboard appears, and at each tap.
  var mayBeReady: @MainActor () -> Bool = { false }

  private weak var host: UIView?
  private var web: WKWebView?
  /// What `web` is doing. Nil without one.
  private(set) var page: Page? { didSet { if page != .ready { waitingForPageSince = .now } } }
  private var waitingForPageSince = ContinuousClock.now
  private var canRecord = true
  /// Whether the page holds an open microphone that nobody uses.
  private var hasSpare = false
  private var recording: Recording?
  private var deadline: Task<Void, Never>?
  private var signsOfLife: Task<Void, Never>?

  /// `source` is the text of the page. `obstacle` says why recording is impossible before the page is even asked.
  init(
    events: Events, source: String = WebMicrophone.source, obstacle: @escaping @MainActor () async -> MicrophoneFailure?
  ) {
    self.events = events
    self.source = source
    self.obstacle = obstacle
  }

  isolated deinit {
    deadline?.cancel()
    signsOfLife?.cancel()
  }

  static let source: String = {
    let file = Bundle(for: WebMicrophone.self).url(forResource: "Microphone", withExtension: "html")!
    return try! String(contentsOf: file, encoding: .utf8)
  }()

  // MARK: The page

  /// Call this whenever a keyboard view appears.
  func move(to view: UIView) {
    host = view
    guard let web else { return load() }
    if web.superview !== view { view.addSubview(web) }
    guard recording == nil, page == .ready else { return }
    page = .waking
    run("hello()")
    waitForPage()
  }

  private func load() {
    guard let host, host.isOnScreen else { return }  // iOS would end a page that nobody sees
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.userContentController.add(MessageHandler(self), name: "microphone")
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: configuration)
    web.alpha = 0.02
    web.isUserInteractionEnabled = false
    web.accessibilityElementsHidden = true
    web.uiDelegate = self
    web.navigationDelegate = self
    host.addSubview(web)
    // The address never resolves. It has to be a secure one, or the page could not ask for a microphone.
    web.loadHTMLString(source, baseURL: URL(string: "https://keyboard.invalid/"))
    self.web = web
    page = .loading
  }

  private func replacePage(because reason: String) {
    events.log("web.replaced", ["reason": .text(reason)])
    for task in [deadline, signsOfLife] { task?.cancel() }
    hasSpare = false
    web?.configuration.userContentController.removeAllScriptMessageHandlers()
    web?.removeFromSuperview()
    web = nil
    page = nil
    load()
  }

  private func run(_ script: String) { web?.evaluateJavaScript(script + "; null") }

  /// Opening takes up to two seconds. Who has to wait for that after the tap loses words.
  private func prepare() {
    Task { [weak self, weak web, weak host, obstacle] in
      // The keyboard may have gone away or changed pages while iOS gave us access to the settings.
      guard self?.mayWait == true, await obstacle() == nil, let self, self.web === web, self.host === host,
        host?.isOnScreen == true, page == .ready, canRecord, recording == nil else { return }
      run("prepare(\(Timing.readiness))")
      sendSignsOfLife()
    }
  }

  /// Wireless headphones would change their sound whenever the keyboard appears, so with them the microphone is open only
  /// for a dictation.
  private var mayWait: Bool { mayBeReady() && !usesBluetooth }

  /// Call this when the keyboard has gone.
  func rest() {
    host = nil
    signsOfLife?.cancel()
    run("rest()")
  }

  // MARK: Recording

  func start(_ number: Int) {
    recording = Recording(number: number)
    Task {
      let failure = await obstacle()
      guard recording?.number == number else { return }
      if let failure { return finish(.failed(failure)) }
      recording?.stage = .waitingForPage
      openWhenReady()
    }
  }

  func stop(_ number: Int) {
    guard let recording, recording.number == number, recording.stage != .stopping else { return }
    guard recording.stage == .asked else { return finish(.closed(reason: "stopped before opening")) }
    self.recording?.stage = .stopping
    run("stopRecording(\(number))")
    after(Timing.closing) { [weak self] in
      self?.replacePage(because: "did not close")
      self?.finish(.closed(reason: "page replaced"))
    }
  }

  private func openWhenReady() {
    guard let recording, recording.stage == .waitingForPage else { return }
    if page == nil { load() }
    guard page == .ready else { return waitForPage() }
    guard canRecord else { return finish(.failed(.unavailable)) }
    self.recording?.stage = .asked
    // Asked now, because at the end our own recording hides what was playing. An open microphone has passed this already.
    run("startRecording(\(recording.number), \(hasSpare || mayWait ? Timing.readiness : 0))")
    sendSignsOfLife()
    after(usesBluetooth ? Timing.firstSoundOverBluetooth : Timing.firstSound) { [weak self] in
      if self?.recording?.hasSound == false { self?.tryAgain(because: "no sound in time") }
    }
  }

  private func waitForPage() {
    let isWaking = page == .waking
    after(isWaking ? Timing.waking : Timing.loading) { [weak self] in
      // A sleeping page is no failed start, so it does not use up the second try.
      if isWaking {
        self?.replacePage(because: "asleep")
        self?.openWhenReady()
      } else {
        self?.tryAgain(because: "page did not load")
      }
    }
  }

  private func tryAgain(because reason: String) {
    guard let recording else { return }
    replacePage(because: reason)
    guard !recording.isSecondTry else { return finish(.failed(reason == "NotAllowedError" ? .notAllowed : .other(reason))) }
    events.log("mic.retry", ["recording": .number(Double(recording.number)), "reason": .text(reason)])
    self.recording = Recording(number: recording.number, stage: .waitingForPage, isSecondTry: true)
    openWhenReady()
  }

  private func finish(_ event: MicrophoneEvent) {
    guard let recording else { return }
    self.recording = nil
    if page == .ready { deadline?.cancel() }  // otherwise it is the page that must not hang
    if !hasSpare { signsOfLife?.cancel() }
    onEvent?(recording.number, event)
  }

  /// Without them the page closes the microphone. So it never stays open for long when the keyboard is gone, even if
  /// iOS has not told anybody.
  private func sendSignsOfLife() {
    signsOfLife?.cancel()
    signsOfLife = Task { [weak self] in
      while !Task.isCancelled {
        if self?.web?.isOnScreen == true { self?.run("signOfLife()") }
        try? await Task.sleep(for: Timing.signOfLife)
      }
    }
  }

  /// One deadline at a time is enough: for the page, then for the first sound, then for closing.
  private func after(_ time: Duration, _ action: @escaping @MainActor () -> Void) {
    deadline?.cancel()
    deadline = Task {
      try? await Task.sleep(for: time)
      if !Task.isCancelled { action() }
    }
  }

  private var usesBluetooth: Bool {
    AVAudioSession.sharedInstance().currentRoute.outputs.contains {
      [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType)
    }
  }

  // MARK: Messages from the page

  fileprivate func received(_ message: WKScriptMessage) {
    guard message.webView === web, let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
    if type == "ready" {
      guard page != .ready else { return }
      events.log("web.ready", ["ms": .number(((ContinuousClock.now - waitingForPageSince) / .milliseconds(1)).rounded())])
      page = .ready
      canRecord = body["canRecord"] as? Bool ?? false
      deadline?.cancel()
      openWhenReady()
      return prepare()
    }
    if type == "prepared" { return events.log("web.prepared", ["ms": .number(body["ms"] as? Double ?? 0)]) }
    if type == "spare" {
      hasSpare = body["isThere"] as? Bool ?? false
      if !hasSpare, recording == nil { signsOfLife?.cancel() }
      return
    }
    guard let number = recording?.number, body["n"] as? Int == number else { return }
    let reason = body["reason"] as? String ?? ""
    switch type {
    case "opened":
      var values: [String: Events.Value] = ["ms": .number(body["ms"] as? Double ?? 0), "was_prepared": .flag(body["wasPrepared"] as? Bool ?? false)]
      values["trouble"] = (body["trouble"] as? String).map { .text($0) }
      events.log("web.opened", values)
      onEvent?(number, .opened(isWireless: usesBluetooth))
    case "sound":
      guard let rate = body["rate"] as? Double, let samples = Self.decode(body["samples"]) else { return }
      if samples.contains(where: { $0 != 0 }) { recording?.hasSound = true }
      onEvent?(number, .sound(samples, rate: rate))
    case "screen":
      events.log("web.screen", ["stays_on": .flag(body["staysOn"] as? Bool ?? false), "reason": .text(reason)])
    case "closed":
      let counts = ["blocks", "empty", "missing"].compactMap { name in (body[name] as? Double).map { (name, Events.Value.number($0)) } }
      events.log("web.closed", Dictionary(uniqueKeysWithValues: counts))
      finish(.closed(reason: reason))
    case "failed":
      switch reason {
      case _ where recording?.stage == .stopping: finish(.closed(reason: reason))
      case "taken": finish(.failed(.taken))
      default: tryAgain(because: reason)
      }
    default:
      break
    }
  }

  private static func decode(_ samples: Any?) -> [Float]? {
    guard let text = samples as? String, let data = Data(base64Encoded: text) else { return nil }
    return data.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
  }
}

extension WebMicrophone: WKUIDelegate, WKNavigationDelegate {
  /// iOS itself asks only once, in the app. This would be a second question for every page.
  func webView(
    _ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo,
    type: WKMediaCaptureType
  ) async -> WKPermissionDecision {
    type == .microphone ? .grant : .deny
  }

  /// The page is a text in this bundle, and nothing else is ever shown.
  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    webView === web && page == .loading ? .allow : .cancel
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if webView === web { run("hello()") }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    guard webView === web else { return }
    let reason = "web process ended"
    if recording?.hasSound == true || recording?.stage == .stopping {
      replacePage(because: reason)
      finish(.closed(reason: reason))
    } else if recording?.stage == .asked {
      tryAgain(because: reason)
    } else {
      replacePage(because: reason)
      openWhenReady()
    }
  }
}

/// WebKit keeps its message handler alive, so this one must not own the microphone.
private final class MessageHandler: NSObject, WKScriptMessageHandler {
  private weak var microphone: WebMicrophone?

  init(_ microphone: WebMicrophone) { self.microphone = microphone }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    microphone?.received(message)
  }
}
