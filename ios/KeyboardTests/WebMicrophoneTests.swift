import Network
import Testing
import UIKit
import WebKit
import YatCore

/// Runs the real page in the real WebKit. In the simulator, WebKit supplies an artificial tone as the microphone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
final class WebMicrophoneTests {
  private let window: UIWindow
  private var source = WebMicrophone.source
  /// Runs in every page, after the page's own script and `helpers`.
  private var addition = ""
  /// Keeps every stream, so that only the page's own stop can release the microphone, and not WebKit's clean-up.
  private let helpers = """
    const streams = [], open = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices)
    let openingTakes = 0
    navigator.mediaDevices.getUserMedia = async wish => {
      await wait(openingTakes)
      const stream = await open(wish)
      streams.push(stream)
      return stream
    }
    """
  private var obstacle: @MainActor () async -> MicrophoneFailure? = { nil }
  private var received: [MicrophoneEvent] = []

  private lazy var microphone: WebMicrophone = {
    let events = Events(process: "test", in: SharedFolder(url: .temporaryDirectory))
    let microphone = WebMicrophone(events: events, source: source + "<script>\(helpers)\n\(addition)</script>") { [weak self] in
      await self?.obstacle()
    }
    microphone.onEvent = { [weak self] in self?.received.append($1) }
    microphone.move(to: window.rootViewController!.view)
    return microphone
  }()

  init() throws {
    let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    window = UIWindow(windowScene: scene)
    window.rootViewController = UIViewController()
    window.isHidden = false
  }

  deinit {
    MainActor.assumeIsolated { window.isHidden = true }
  }

  @Test func recordsUntilItIsStopped() async throws {
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(page?.microphoneCaptureState == .active)

    let before = received.count
    microphone.stop(1)
    try await until { hasEnded }
    let seconds = received[before...].reduce(0) { seconds, event in
      if case .sound(let samples, let rate) = event { seconds + Double(samples.count) / rate } else { seconds }
    }
    #expect(seconds > 0.1, "the end of the last word is missing")
    #expect(received.last == .closed(reason: "stopped"))
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
  }

  /// When opening takes longer than 100 ms, every stop arrives while the page still waits for the microphone.
  @Test(arguments: [0, 300])
  func releasesTheMicrophoneWhenStoppedRightAfterTheStart(openingTakes extra: Int) async throws {
    addition = "openingTakes = \(extra)"
    try await until { microphone.page == .ready }
    for number in 1...20 {
      received = []
      microphone.start(number)
      try await Task.sleep(for: .milliseconds(100))
      microphone.stop(number)
      try await until { hasEnded }
      let reasons = extra == 0 ? ["stopped", "stopped while opening"] : ["stopped while opening"]
      #expect(reasons.contains { received.last == .closed(reason: $0) }, "recording \(number)")
      #expect(try await page?.evaluateJavaScript("current === null && wanted === 0") as? Bool == true)
    }
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
  }

  /// iOS replaces the keyboard's view while somebody is using it.
  @Test func recordsOnWhenTheKeyboardViewIsReplaced() async throws {
    microphone.start(1)
    try await until { loudest > 0 }
    let first = page
    let other = UIView()
    window.rootViewController!.view.addSubview(other)
    microphone.move(to: other)
    try await Task.sleep(for: .seconds(1))
    received = []
    try await until { loudest > 0 }
    #expect(page === first)
    #expect(page?.superview === other)
    microphone.stop(1)
    try await until { hasEnded }
    #expect(received.last == .closed(reason: "stopped"))
  }

  @Test func aNewRecordingIgnoresTheEndOfTheLastOne() async throws {
    microphone.start(1)
    try await until { loudest > 0 }
    microphone.stop(1)
    microphone.start(2)
    received = []
    try await until { loudest > 0 }
    #expect(!hasEnded)
    microphone.stop(2)
    try await until { hasEnded }
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
  }

  /// iOS allows this only right after a tap, and opening the microphone can take a second.
  @Test(arguments: [true, false]) func keepsTheScreenOnWhileItRecords(opens: Bool) async throws {
    addition = """
      const order = [], original = navigator.mediaDevices.getUserMedia
      navigator.mediaDevices.getUserMedia = wish => {
        order.push('microphone')
        return \(opens) ? original(wish) : Promise.reject(new DOMException('', 'NotAllowedError'))
      }
      const lock = {release: async () => order.push('off')}
      Object.defineProperty(navigator, 'wakeLock', {value: {request: async () => { order.push('on'); return lock }}})
      """
    try await until { microphone.page == .ready }
    let first = page
    microphone.start(1)
    if opens {
      try await until { loudest > 0 }
      #expect(try await first?.evaluateJavaScript("order.join()") as? String == "on,microphone")
      microphone.stop(1)
    }
    try await until { hasEnded }
    #expect(try await first?.evaluateJavaScript("order.join()") as? String == "on,microphone,off")
  }

  /// On the iPhone, iOS ended the page of a hidden keyboard five times in an afternoon. A page that was loaded then was
  /// slower at the next tap than one that is loaded for it.
  @Test func loadsNoPageWhileNobodySeesTheKeyboard() async throws {
    try await until { microphone.page == .ready }
    let first = try #require(page), view = try #require(window.rootViewController?.view)
    view.removeFromSuperview()
    let process = try #require(first.value(forKey: "_webProcessIdentifier") as? pid_t)
    #expect(kill(process, SIGKILL) == 0)
    try await until { microphone.page == nil }
    try await Task.sleep(for: .milliseconds(300))
    #expect(microphone.page == nil)

    window.addSubview(view)
    microphone.move(to: view)
    microphone.start(1)
    try await until { loudest > 0 }
    microphone.stop(1)
    try await until { hasEnded }
  }

  /// Nobody calls `stop` here: iOS can end or forget the keyboard.
  @Test func thePageClosesByItselfWhenTheKeyboardIsGone() async throws {
    microphone.start(1)
    try await until { loudest > 0 }
    window.rootViewController?.view.removeFromSuperview()
    try await until { hasEnded }
    #expect(received.last == .closed(reason: "no sign of life"))
  }

  @Test func givesUpWhenNoSoundEverArrives() async throws {
    addition = "navigator.mediaDevices.getUserMedia = () => new Promise(() => {})"
    microphone.start(1)
    try await until(within: .seconds(25)) { hasEnded }
    #expect(received == [.failed(.other("no sound in time"))])
  }

  @Test func endsWhenThePageDoesNotConfirmTheEnd() async throws {
    addition = "stopRecording = () => {}"
    microphone.start(1)
    try await until { loudest > 0 }
    microphone.stop(1)
    try await until { hasEnded }
    #expect(received.last == .closed(reason: "page replaced"))
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
  }

  @Test func triesOnceMoreWhenOpeningHangs() async throws {
    try await until { microphone.page == .ready }
    let first = page
    try await run("navigator.mediaDevices.getUserMedia = () => new Promise(() => {})")
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(page !== first)
    microphone.stop(1)
    try await until { hasEnded }
  }

  @Test func replacesAPageThatNoLongerAnswers() async throws {
    try await until { microphone.page == .ready }
    let first = page
    try await run("hello = () => {}")
    let other = UIView()
    window.rootViewController!.view.addSubview(other)
    microphone.move(to: other)
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(page !== first)
    #expect(page?.superview === other)
    microphone.stop(1)
    try await until { hasEnded }
  }

  @Test func endsWithTheSoundSoFarWhenTheWebProcessEnds() async throws {
    microphone.start(1)
    try await until { loudest > 0 }
    // This is how iOS ends a process.
    let process = try #require(page?.value(forKey: "_webProcessIdentifier") as? pid_t)
    #expect(kill(process, SIGKILL) == 0)
    try await until { hasEnded }
    #expect(received.last == .closed(reason: "web process ended"))

    received = []
    microphone.start(2)
    try await until { loudest > 0 }
    microphone.stop(2)
    try await until { hasEnded }
  }

  @Test func canBeStoppedBeforeThePageIsLoaded() async throws {
    microphone.start(1)
    microphone.stop(1)
    #expect(received == [.closed(reason: "stopped before opening")])
    try await until { microphone.page == .ready }
    try await Task.sleep(for: .milliseconds(500))
    #expect(page?.microphoneCaptureState == WKMediaCaptureState.none)
    #expect(received.count == 1)
  }

  @Test func saysWhenWebPagesCannotRecord() async throws {
    addition = "navigator.mediaDevices.getUserMedia = undefined"  // as in Lockdown Mode
    microphone.start(1)
    try await until { hasEnded }
    #expect(received == [.failed(.unavailable)])
  }

  @Test func saysWhyItCannotRecord() async throws {
    // The page is ready before the answer, and must not be asked.
    obstacle = { [weak self] in
      try? await self?.until { self?.microphone.page == .ready }
      return .noFullAccess
    }
    microphone.start(1)
    try await until { hasEnded }
    #expect(received == [.failed(.noFullAccess)])
    #expect(microphone.page == .ready)
    #expect(try await page?.evaluateJavaScript("streams.length") as? Int == 0)
  }

  @Test func triesOnceMoreWhenOpeningFails() async throws {
    addition = "navigator.mediaDevices.getUserMedia = async () => { throw new DOMException('', 'NotAllowedError') }"
    try await until { microphone.page == .ready }
    let first = page
    microphone.start(1)
    try await until { hasEnded }
    #expect(received == [.failed(.notAllowed)])
    #expect(page !== first)
  }

  /// iOS then opens it all the same, and mutes it. A second try would not help.
  @Test func saysThatACallHasTheMicrophone() async throws {
    addition = "Object.defineProperty(MediaStreamTrack.prototype, 'muted', {get: () => true})"
    try await until { microphone.page == .ready }
    let first = page
    microphone.start(1)
    try await until { hasEnded }
    #expect(received == [.failed(.taken)])
    #expect(page === first)
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
  }

  /// Without its content policy the page gets through, which shows that the listener works.
  @Test(arguments: [true, false])
  func thePageReachesNobody(hasPolicy: Bool) async throws {
    var contacts = 0
    let listener = try NWListener(using: .tcp)
    listener.newConnectionHandler = { connection in
      connection.cancel()
      MainActor.assumeIsolated { contacts += 1 }
    }
    listener.start(queue: .main)
    defer { listener.cancel() }
    try await until { listener.port ?? 0 != 0 }

    let address = "https://127.0.0.1:\(listener.port!)/"  // nobody answers, but an attempt counts
    addition = "fetch('\(address)', {mode: 'no-cors'}).catch(() => {})"
    if !hasPolicy { source = source.replacing(/<meta http-equiv="Content-Security-Policy".*>/, with: "") }
    try await until { microphone.page == .ready }
    try await Task.sleep(for: .seconds(1))
    #expect((contacts == 0) == hasPolicy)

    contacts = 0
    try await run("location = '\(address)'")
    try await Task.sleep(for: .seconds(1))
    #expect(contacts == 0, "the page went somewhere else")
    #expect(try await page?.evaluateJavaScript("typeof startRecording") as? String == "function")
  }

  // MARK: Helpers

  private var page: WKWebView? {
    func find(in view: UIView) -> WKWebView? {
      view as? WKWebView ?? view.subviews.lazy.compactMap(find).first
    }
    return find(in: window)
  }

  private func run(_ script: String) async throws { _ = try await page?.evaluateJavaScript(script + "; null") }

  private var loudest: Float {
    received.reduce(0) { loudest, event in
      if case .sound(let samples, _) = event { samples.reduce(loudest) { max($0, abs($1)) } } else { loudest }
    }
  }

  private var hasEnded: Bool {
    received.contains {
      switch $0 {
      case .closed, .failed: true
      case .opened, .sound: false
      }
    }
  }

  private func until(
    within limit: Duration = .seconds(10), _ condition: () -> Bool, _ location: SourceLocation = #_sourceLocation
  ) async throws {
    let start = ContinuousClock.now
    while !condition() {
      if ContinuousClock.now - start > limit {
        let messages = received.filter { if case .sound = $0 { false } else { true } }
        Issue.record("still waiting after \(limit), received \(messages)", sourceLocation: location)
        throw CancellationError()
      }
      try await Task.sleep(for: .milliseconds(20))
    }
  }
}
