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
  private var mayBeReady = false
  private var received: [MicrophoneEvent] = []

  private lazy var microphone: WebMicrophone = {
    let events = Events(process: "test", in: SharedFolder(url: .temporaryDirectory))
    let microphone = WebMicrophone(events: events, source: source + "<script>\(helpers)\n\(addition)</script>") { [weak self] in
      await self?.obstacle()
    }
    microphone.onEvent = { [weak self] in self?.received.append($1) }
    microphone.mayBeReady = { [weak self] in self?.mayBeReady == true }
    microphone.move(to: window.rootViewController!.view)
    return microphone
  }()

  init() throws {
    let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    window = UIWindow(windowScene: scene)
    window.rootViewController = UIViewController()
    window.isHidden = false
  }

  isolated deinit { window.isHidden = true }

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

  // MARK: Open before the tap

  /// Nothing that was said before the tap may leave the page.
  @Test func hearsAtOnceWhenItWasReady() async throws {
    (mayBeReady, addition) = (true, "openingTakes = 600")
    try await until { microphone.page == .ready && page?.microphoneCaptureState == .active }
    try await Task.sleep(for: .milliseconds(300))
    #expect(received.isEmpty)
    let start = ContinuousClock.now
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(ContinuousClock.now - start < .milliseconds(400))
    microphone.stop(1)
    try await until { hasEnded }
    #expect(received.last == .closed(reason: "stopped"))

    received = []
    microphone.start(2)  // it has stayed open
    try await until { loudest > 0 }
    #expect(try await page?.evaluateJavaScript("streams.length") as? Int == 1)
    microphone.stop(2)
    try await until { hasEnded }
    microphone.rest()
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
  }

  @Test func aTapWaitsForAMicrophoneThatIsAlreadyOpening() async throws {
    (mayBeReady, addition) = (true, "openingTakes = 800")
    try await until { microphone.page == .ready }
    try await Task.sleep(for: .milliseconds(200))
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(try await page?.evaluateJavaScript("streams.length") as? Int == 1)
    microphone.stop(1)
    try await until { hasEnded }
  }

  /// A view can still have a window after iOS says its app is in the background.
  @Test func leavingWhileCheckingPermissionCancelsPreparation() async throws {
    var resume: CheckedContinuation<Void, Never>?
    var checked = false
    mayBeReady = true
    obstacle = {
      await withCheckedContinuation { resume = $0 }
      checked = true
      return nil
    }
    try await until { microphone.page == .ready && resume != nil }
    microphone.rest()
    resume?.resume()
    try await until { checked }
    #expect(try await page?.evaluateJavaScript("spare === null && streams.length === 0") as? Bool == true)
  }

  /// A stalled page never reports that its spare has closed.
  @Test func leavingStopsSignsOfLifeEvenWhenPreparationHangs() async throws {
    mayBeReady = true
    addition = "let beats = 0; signOfLife = () => beats++; prepare = () => {}"
    try await until { microphone.page == .ready }
    let page = try #require(page)
    for _ in 0..<100 {
      if try await page.evaluateJavaScript("beats") as? Int ?? 0 > 0 { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    let before = try #require(try await page.evaluateJavaScript("beats") as? Int)
    try #require(before > 0)
    microphone.rest()
    try await Task.sleep(for: .milliseconds(1_200))
    #expect(try await page.evaluateJavaScript("beats") as? Int == before)
  }

  /// If the spare fails after a stop, there is no one left to open another microphone for.
  @Test func stoppingWhileASpareOpensDoesNotRetry() async throws {
    try await until { microphone.page == .ready }
    let attempts = try await page?.callAsyncJavaScript(
      """
      let attempts = 0
      navigator.mediaDevices.getUserMedia = async () => { attempts++; throw Error() }
      prepare(10)
      const started = startRecording(1, 0)
      stopRecording(1)
      await started
      return attempts
      """, in: nil, contentWorld: .page)
    #expect(attempts as? Int == 1)
  }

  /// Failure can come after WebKit has opened the microphone. Keep the page to check that the stream was closed.
  @Test func disconnectsTheMicrophoneIfAudioSetupFails() async throws {
    try await until { microphone.page == .ready }
    let released = try await page?.callAsyncJavaScript(
      """
      AudioContext.prototype.createScriptProcessor = () => { throw Error() }
      await startRecording(1, 0)
      return streams.length === 1 && streams[0].getAudioTracks()[0].readyState === 'ended'
      """, in: nil, contentWorld: .page)
    #expect(released as? Bool == true)
    #expect(try await page?.evaluateJavaScript("opening === null") as? Bool == true)
  }

  @Test func leavingDuringAudioSetupReleasesTheScreenAndTheMicrophone() async throws {
    addition = """
      let releases = 0
      const lock = {release: async () => releases++}
      Object.defineProperty(navigator, 'wakeLock', {value: {request: async () => lock}})
      AudioContext.prototype.resume = () => new Promise(() => {})
      """
    microphone.start(1)
    try await until { page?.microphoneCaptureState == .active }
    let page = try #require(page)
    microphone.stop(1)
    microphone.rest()
    try await Task.sleep(for: .milliseconds(200))
    #expect(try await page.evaluateJavaScript("releases === 1 && opening === null") as? Bool == true)
    #expect(try await page.evaluateJavaScript("streams[0].getAudioTracks()[0].readyState") as? String == "ended")
  }

  @Test func doesNotStayReadyForLong() async throws {
    mayBeReady = true
    addition = "const early = prepare, begin = startRecording; prepare = () => early(1); startRecording = n => begin(n, 1)"
    try await until { microphone.page == .ready && page?.microphoneCaptureState == .active }
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
    microphone.start(1)
    try await until { loudest > 0 }
    microphone.stop(1)
    try await until { hasEnded }
    try await until { page?.microphoneCaptureState == WKMediaCaptureState.none }
    #expect(received.last == .closed(reason: "stopped"))
  }

  /// The keyboard has been open for a while. Music, for example, has begun or ended since.
  @Test(arguments: [true, false]) func whatCountsIsWhetherItMayStayOpenAtTheTap(mayStay: Bool) async throws {
    mayBeReady = !mayStay
    addition = "prepare = () => {}"
    try await until { microphone.page == .ready }
    try await Task.sleep(for: .seconds(3.5))  // by then, the page thinks that the keyboard has gone
    mayBeReady = mayStay
    microphone.start(1)
    try await until { loudest > 0 }
    microphone.stop(1)
    try await until { hasEnded }
    #expect(try await page?.evaluateJavaScript("spare !== null") as? Bool == mayStay)
    if !mayStay { try await until { page?.microphoneCaptureState == WKMediaCaptureState.none } }
  }

  /// On an iPhone Duo, the ready microphone was of no use once, and the dictation began a second late.
  @Test func wakesAReadyMicrophone() async throws {
    mayBeReady = true
    try await until { microphone.page == .ready && page?.microphoneCaptureState == .active }
    try await Task.sleep(for: .milliseconds(500))
    try await run("spare.parts.context.suspend()")
    try await Task.sleep(for: .seconds(1))
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(try await page?.evaluateJavaScript("streams.length") as? Int == 1)
    microphone.stop(1)
    try await until { hasEnded }
  }

  /// Nobody calls `rest` here, and it would stay ready for a minute.
  @Test func closesWhenAReadyKeyboardIsGone() async throws {
    (mayBeReady, addition) = (true, "const early = prepare; prepare = () => early(60)")
    try await until { microphone.page == .ready && page?.microphoneCaptureState == .active }
    let first = try #require(page)
    window.rootViewController?.view.removeFromSuperview()
    try await untilItHasClosed(first)
  }

  /// iOS can end the keyboard without a word to the page. A page that nobody sees would close its microphone by itself, so
  /// this one stays visible.
  @Test func closesAReadyMicrophoneWithoutASignOfLife() async throws {
    (mayBeReady, addition) = (true, "const early = prepare; prepare = () => early(60)")
    try await until { microphone.page == .ready && page?.microphoneCaptureState == .active }
    try await run("signOfLife = () => {}")
    try await untilItHasClosed(try #require(page))
  }

  enum Opening: CaseIterable { case early, afterATap }

  /// In a page that nobody sees any more, the sound never begins. The microphone is open already then.
  @Test(arguments: Opening.allCases)
  func closesWhenTheKeyboardGoesInTheMiddleOfOpening(opening: Opening) async throws {
    (mayBeReady, addition) = (opening == .early, "AudioContext.prototype.resume = () => new Promise(() => {})")
    try await until { microphone.page == .ready }
    if opening == .afterATap { microphone.start(1) }
    try await until { page?.microphoneCaptureState == .active }
    let page = try #require(page)
    if opening == .early { microphone.rest() } else { page.removeFromSuperview() }  // nobody says anything to the page
    try await untilItHasClosed(page)
  }

  /// Asks the page itself. For one that nobody sees, WebKit can say for ever that its microphone is muted.
  private func untilItHasClosed(_ page: WKWebView, _ location: SourceLocation = #_sourceLocation) async throws {
    let question = "streams.length > 0 && streams.every(stream => stream.getTracks().every(track => track.readyState === 'ended'))"
    for _ in 0..<100 {
      if try await page.evaluateJavaScript(question) as? Bool == true { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    Issue.record("the microphone is still open", sourceLocation: location)
  }

  /// Three blocks of 40 ms. The third one comes twice as late as it should.
  @Test func countsWhatItHears() async throws {
    try await until { microphone.page == .ready }
    let heard = try await page?.evaluateJavaScript(
      """
      const heard = {blocks: 0, empty: 0, missing: 0, loudest: 0, quiet: 0}
      for (const [time, level] of [[1, 0.5], [1.04, 0], [1.12, 0.01]]) count(heard, new Float32Array(2048).fill(level), 0.04, time)
      const counts = [heard.blocks, heard.empty, Math.round(heard.missing * 1000), heard.quiet]
      counts
      """) as? [Int]
    #expect(heard == [3, 1, 40, 2])
  }

  /// A call takes the microphone, or iOS does not give it. Nobody has tapped yet, so nobody needs to know.
  @Test(arguments: ["streams[0].getTracks()[0].stop()", "refusals = 1"])
  func aTapOpensAnotherOneWhenTheReadyOneIsDead(trouble: String) async throws {
    mayBeReady = true
    addition = """
      let refusals = 0
      const original = navigator.mediaDevices.getUserMedia
      navigator.mediaDevices.getUserMedia = async wish => {
        if (refusals-- > 0) throw new DOMException('', 'NotAllowedError')
        return original(wish)
      }
      """ + (trouble.hasPrefix("refusals") ? ";" + trouble : "")
    try await until { microphone.page == .ready }
    try await Task.sleep(for: .seconds(1))
    if !trouble.hasPrefix("refusals") { try await run(trouble) }
    #expect(received.isEmpty)
    let first = page
    microphone.start(1)
    try await until { loudest > 0 }
    #expect(page === first)
    microphone.stop(1)
    try await until { hasEnded }
  }

  /// Most people tap after a pause. Then there is nothing to wait for.
  @Test(arguments: [true, false]) func waitsForTheLastSyllableOnlyIfSomebodySpeaks(isQuiet: Bool) async throws {
    addition = "isQuiet = () => \(isQuiet)"
    microphone.start(1)
    try await until { received.count > 8 }
    let start = ContinuousClock.now
    microphone.stop(1)
    try await until { hasEnded }
    #expect((ContinuousClock.now - start < .milliseconds(150)) == isQuiet)
  }

  // MARK: The screen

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

  /// Who has tapped and changed their mind still wants to dictate later.
  @Test func replacesASleepingPageAlthoughNobodyWaits() async throws {
    try await until { microphone.page == .ready }
    let first = page
    try await run("hello = () => {}")
    microphone.move(to: window.rootViewController!.view)
    microphone.start(1)
    microphone.stop(1)
    try await until { hasEnded }
    try await until { page != nil && page !== first && microphone.page == .ready }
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
      return .notAllowed
    }
    microphone.start(1)
    try await until { hasEnded }
    #expect(received == [.failed(.notAllowed)])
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
    #expect(try await page?.evaluateJavaScript("wanted") as? Int == 0, "the keyboard could never get ready again")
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
