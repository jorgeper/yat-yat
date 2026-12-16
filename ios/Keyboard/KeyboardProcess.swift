import AVFAudio
import CallKit
import UIKit
import YatCore
import YatEffects

/// What all keyboard views of this process share. iOS replaces them all the time, so nothing that matters belongs to one.
@MainActor
final class KeyboardProcess {
  static let shared = KeyboardProcess()

  let center: DictationCenter
  let writer: Writer
  let delivery: Delivery
  private let microphone: WebMicrophone
  private let folder = SharedFolder()
  private let events: Events
  private let settings: Settings
  /// What the operator has chosen. A copy, because iOS can deny the folder for a while.
  var choices: Settings.Values { writer.choices }
  private let journal: Journal
  private let modelGuard: ModelGuard
  private let views = ViewsOnScreen()
  private var loudness = Loudness()
  private lazy var calls = CXCallObserver()
  /// iOS's answers to this process are from then, see `mayUseMicrophone`.
  private let startedAt = Date.now
  /// When the newest view appeared. Nil before the first one.
  private var appearedAt: ContinuousClock.Instant?
  private var lookingAround: Task<Void, Never>?
  /// The model that this process uses, or has tried to.
  private var model: String?
  /// What this keyboard or an earlier one has told the app.
  private var report = KeyboardReport()
  /// Whether the app knows that the keyboard has appeared once more.
  private var hasReported = false
  private var modelWait = ModelWait()
  /// Every load waits for this, or it could delete what iOS is preparing.
  private let cleaningUp = Task.detached { PreparedModels.cleanUp() }
  /// When somebody changes it in the Settings app, iOS ends the keyboard.
  private var hasFullAccess = false
  /// Without Full Access, iOS lets no keyboard read them.
  private var hasReadSettings = false

  private init() {
    events = Events(process: "keyboard", in: folder)
    settings = Settings(folder)
    journal = Journal(folder)
    modelGuard = ModelGuard(folder, system: "\(Device.system), \(Device.build)")
    writer = Writer(events: events, journal: journal, history: History(folder), modelGuard: modelGuard)
    microphone = WebMicrophone(events: events, source: WebMicrophone.page(in: folder)) { await KeyboardProcess.shared.obstacle() }
    center = DictationCenter(microphone: microphone, writer: writer, events: events)
    delivery = Delivery(events: events, journal: journal) { [views] in views.current }
    microphone.mayBeReady = { [weak self] in self?.mayOpenMicrophoneEarly == true }
    writer.onGuess = { [weak self] in self?.heard($0, $1, $2) }
    writer.onEnd = { [delivery] in delivery.ended($0, $1) }
    center.onStop = { [delivery] in delivery.stopped($0) }
    center.onSound = { [weak self] in self?.show($0, rate: $1) }
    views.onChange = { [microphone] in microphone.move(to: $0.view) }
    views.onLeave = { [weak self] in self?.left() }
    views.onReturn = { [weak self] in if let view = $0 as? KeyboardViewController { self?.returned(view) } }
    readSettings()
    report = KeyboardReport.read(from: folder) ?? report
  }

  func readSettings() {
    guard let values = settings.read() else { return }
    hasReadSettings = true
    guard values != choices else { return }
    writer.choices = values
    (views.current as? KeyboardViewController)?.lookMayHaveChanged()
  }

  /// Before anything is drawn.
  func willAppear(_ controller: KeyboardViewController) {
    delivery.fieldWillChange(of: controller)  // `textDidChange` follows
    hasFullAccess = controller.hasFullAccess
    readSettings()
  }

  func appeared(_ controller: KeyboardViewController) {
    if appearedAt == nil { logStart() }
    appearedAt = .now
    let isNew = views.current !== controller
    views.appeared(controller)
    if isNew {
      events.log("keyboard.shown", [
        "full_access": .flag(hasFullAccess), "used_mb": usedMemory,
        "views": .number(Double(KeyboardViewController.withKeys)), "controllers": .number(Double(KeyboardViewController.count)),
      ])
      modelGuard.returned()
      hasReported = false
      lookingAround?.cancel()
      lookingAround = Task { await lookAround() }
    }
    loadModel()
  }

  func willDisappear(_ controller: KeyboardViewController) { views.willDisappear(controller) }

  private func returned(_ controller: KeyboardViewController) {
    willAppear(controller)  // iOS may be giving the field back at this moment, and does not say so
    appeared(controller)
  }

  /// With a decimal: what grows by 0.1 MB a day would show only after ten days.
  private var usedMemory: Events.Value { .number((Memory.now().used * 10).rounded() / 10) }

  private func left() {
    events.log("keyboard.hidden", ["used_mb": usedMemory])
    lookingAround?.cancel()
    center.hidden()
    microphone.rest()
    delivery.left()
    modelGuard.left()
  }

  /// Tells the app what only the keyboard knows: that it has Full Access, and how far it is with the model. As long as
  /// the model is not ready, the app believes only a report that is younger than five seconds.
  private func tellTheApp() {
    guard hasFullAccess else { return }  // a simulator would let it write without that
    let last = report
    (report.loadingSince, report.modelProblem) = (nil, nil)
    switch writer.model {
    case .unknown: break
    case .loading(let start): report.loadingSince = start
    case .ready: report.readyModel = KeyboardReport.ready(writer.name)
    case .failed(let reason): report.modelProblem = reason
    }
    guard !hasReported || report != last || writer.model != .ready else { return }
    report.at = .now
    hasReported = (try? report.write(to: folder)) != nil
  }

  /// Finds what has changed in the app, and what other keyboard processes have left behind. Every app can have one, and
  /// iOS ends them without a word.
  private func lookAround() async {
    while !Task.isCancelled {
      if writer.model == .unknown { loadModel() }
      if !center.isRecording {  // all of this can wait, and the pictures of the effect come from the same thread
        readSettings()
        tellTheApp()
        writer.readLeftOver()
        delivery.refresh()
      }
      try? await Task.sleep(for: .seconds(2))
    }
  }

  // MARK: What the operator taps

  /// Who can touch a key has not left, whatever iOS reported.
  private func touched(_ controller: KeyboardViewController) { if views.current !== controller { appeared(controller) } }

  func insertOffer(_ controller: KeyboardViewController) {
    touched(controller)
    delivery.insert()
  }

  /// The wide key.
  func tapped(_ controller: KeyboardViewController) {
    touched(controller)
    if case .failed = writer.model, !center.isRecording {
      modelGuard.forgive()
    } else {
      let last = center.recording
      readSettings()
      center.tap()
      if center.recording != last {
        delivery.began(center.recording, showsPreview: choices.showsPreview)
      }
    }
    loadModel()
  }

  func cancel() {
    delivery.cancelled(center.recording)
    center.cancel()
  }

  /// iOS reports what the app does to the field, but not that typed words have arrived. Without a second look, a short
  /// message that is sent before the next guess seems never to have been there.
  private func heard(_ number: Int, _ id: UUID, _ words: String) {
    guard number == center.recording, center.phase == .listening || center.phase == .interrupted else { return }
    delivery.heard(number, id, words)
    guard delivery.preview == nil else { return }
    Task {
      try? await Task.sleep(for: Delivery.arrival)
      if number == center.recording { textChanged() }
    }
  }

  /// Which effect it was and how smoothly it moved, for `script/events`.
  func effectHasEnded(_ pace: EffectView.Pace) {
    events.log("effect.ended", [
      "recording": .number(Double(center.recording)), "preview": .flag(choices.showsPreview), "size": .text(choices.size.rawValue),
      "effect": .text(choices.effect), "longest_gap_ms": .number((pace.longestGap * 1_000).rounded()),
      "pictures": .number(Double(pace.pictures)), "late": .number(Double(pace.late)),
      // Both make iOS slow everything down.
      "heat": .number(Double(ProcessInfo.processInfo.thermalState.rawValue)), "low_power": .flag(ProcessInfo.processInfo.isLowPowerModeEnabled),
    ])
  }

  /// Straight to the effect. If it were something that the keyboard observes, all of it would be updated 30 times a second.
  private func show(_ sound: [Float], rate: Double) {
    (views.current as? KeyboardViewController)?.hear(loudness.levels(of: sound, rate: rate))
  }

  func fieldDidChange(of controller: KeyboardViewController) {
    delivery.fieldDidChange(of: controller)
    textChanged()
  }

  /// Who sends a message has said everything. The microphone must not go on and write into the next one.
  private func textChanged() {
    guard center.phase == .listening, delivery.wasSent(center.recording) else { return }
    center.stop(because: "sent")
  }

  // MARK: The speech model

  /// Loads the one that was chosen in the app. Until it has been downloaded, `lookAround` asks again and again.
  private func loadModel() {
    Task {
      await cleaningUp.value
      for _ in 0..<20 {
        if let models = try? folder.folder("models") {
          readSettings()
          let name = choices.model, files = models.appending(path: name)
          guard FileManager.default.fileExists(atPath: files.path) else { return }
          if let model, model != name { modelGuard.forgive() }  // what went wrong with another one does not count
          model = name
          report = KeyboardReport.read(from: folder) ?? report
          if isPrepared { modelGuard.expectsPreparedModel() }
          return writer.load(name) { try Parakeet(folder: files) }
        }
        try? await Task.sleep(for: .seconds(0.25))
      }
    }
  }

  /// What nobody can dictate without, or nil when everything is there.
  func missing() -> SetupBar.State? {
    guard hasFullAccess else { return .noFullAccess }
    // Nil: iOS does not let this process read yet.
    guard hasReadSettings, let hasModel = writer.model == .ready ? true : hasModel else { return nil }
    guard hasModel else { return .unfinished }
    let part = preparation()
    return mayUseMicrophone ? part.map(SetupBar.State.preparing) : .unfinished
  }

  /// How much of the preparation is probably done, or nil when there is nothing to wait for. After every install and
  /// every update, iOS has to get the model ready for the keyboard.
  private func preparation() -> Double? {
    let isExpected = !isPrepared
    let isWorking = if case .loading = writer.model { true } else { writer.model == .unknown && isExpected }
    guard isWorking else {
      if isExpected, writer.model == .ready {
        if modelWait.seconds > 5 { report.readyAfter = modelWait.seconds.rounded() }
        tellTheApp()  // it has been waiting for this, with a field that nobody should dictate into
      }
      modelWait = ModelWait()
      return nil
    }
    modelWait.goOn()
    return isExpected || modelWait.seconds > 3 ? modelWait.part(usual: report.readyAfter) : nil
  }

  private var isPrepared: Bool { report.readyModel == KeyboardReport.ready(choices.model) }
  private var hasModel: Bool? {
    (try? folder.folder("models")).map { FileManager.default.fileExists(atPath: $0.appending(path: choices.model).path) }
  }

  func lowMemory() {
    events.log("memory.warning", ["used_mb": usedMemory])
  }

  // MARK: The microphone

  /// An open microphone pauses what plays, and it could end a call or a recording. After a tap that is what somebody
  /// wants, but not because a keyboard has opened. And until the model has worked once, the keyboard may only be open to
  /// get it ready.
  private var mayOpenMicrophoneEarly: Bool {
    let sound = AVAudioSession.sharedInstance()
    return choices.keepsMicrophoneReady && !sound.isOtherAudioPlaying && !sound.secondaryAudioShouldBeSilencedHint
      && !calls.calls.contains { !$0.hasEnded } && isPrepared
  }

  /// Why the web page need not even be asked for the microphone.
  private func obstacle() async -> MicrophoneFailure? {
    while !hasReadSettings, let appearedAt, ContinuousClock.now - appearedAt < .seconds(5) {
      try? await Task.sleep(for: .seconds(0.25))
      readSettings()
    }
    return mayUseMicrophone ? nil : .notAllowed
  }

  /// The newer of two answers: the one that iOS gave this process, and the one that the app wrote down.
  private var mayUseMicrophone: Bool {
    choices.mayUseMicrophone(granted: AVAudioApplication.shared.recordPermission == .granted, since: startedAt)
  }

  /// One line that says which phone this is and how much memory iOS gives this process.
  private func logStart() {
    let memory = Memory.now()
    var values = Device.values
    values["used_mb"] = .number(memory.used.rounded())
    if let limit = memory.limit { values["limit_mb"] = .number(limit.rounded()) }
    values["process"] = .number(Double(getpid()))
    values["endings"] = .number(Double(modelGuard.endings))
    events.log("process.start", values)
    Task.detached(priority: .background) { [journal] in
      journal.cleanUp()
      // Without this, iOS keeps the phone from vibrating while anybody records. It can take a moment.
      try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
    }
  }
}
