import AVFAudio
import UIKit
import YatCore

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
  /// What this keyboard or an earlier one has told the app.
  private var report = KeyboardReport()
  /// Whether the app knows that the keyboard has appeared once more.
  private var hasReported = false
  private let journal: Journal
  private let modelGuard: ModelGuard
  private let views = ViewsOnScreen()
  /// When the newest view appeared. Nil before the first one.
  private var appearedAt: ContinuousClock.Instant?
  private var lookingAround: Task<Void, Never>?
  /// The model that this process uses, or has tried to.
  private var model: String?

  private init() {
    events = Events(process: "keyboard", in: folder)
    settings = Settings(folder)
    journal = Journal(folder)
    modelGuard = ModelGuard(folder, system: "\(Device.system), \(Device.build)")
    writer = Writer(events: events, journal: journal, history: History(folder), modelGuard: modelGuard)
    microphone = WebMicrophone(events: events, source: WebMicrophone.page(in: folder)) { await KeyboardProcess.shared.obstacle() }
    center = DictationCenter(microphone: microphone, writer: writer, events: events)
    delivery = Delivery(events: events, journal: journal) { [views] in views.current }
    writer.onGuess = { [weak self] in self?.heard($0, $1, $2) }
    writer.onEnd = { [delivery] in delivery.ended($0, $1) }
    views.onChange = { [microphone] in microphone.move(to: $0.view) }
    views.onLeave = { [weak self] in self?.left() }
    report = KeyboardReport.read(from: folder) ?? report
  }

  func willAppear(_ controller: KeyboardViewController) {
    readSettings()
    controller.dress(choices)
  }

  private func readSettings() {
    if let values = settings.read() { writer.choices = values }
  }

  func appeared(_ controller: KeyboardViewController) {
    if appearedAt == nil { logStart() }
    appearedAt = .now
    let wasHidden = views.current == nil
    views.appeared(controller)
    if wasHidden {
      events.log("keyboard.shown", [
        "full_access": .flag(controller.hasFullAccess), "views": .number(Double(KeyboardViewController.withKeys)),
        "used_mb": .number(Memory.now().used.rounded()),
      ])
      modelGuard.returned()
      hasReported = false
      lookingAround?.cancel()
      lookingAround = Task { await lookAround() }
    }
    loadModel()
  }

  func willDisappear(_ controller: KeyboardViewController) { views.willDisappear(controller) }

  private func left() {
    events.log("keyboard.hidden")
    lookingAround?.cancel()
    center.hidden()
    delivery.left()
    modelGuard.left()
  }

  /// Tells the app what only the keyboard knows: that it has Full Access, and how far it is with the model. As long as
  /// the model is not ready, the app believes only a report that is younger than five seconds.
  private func tellTheApp() {
    guard views.current?.hasFullAccess == true else { return }  // a simulator would let it write without that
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
      if !center.isRecording { readSettings() }
      if writer.model == .unknown { loadModel() }
      (views.current as? KeyboardViewController)?.dress(choices)
      tellTheApp()
      writer.readLeftOver()
      delivery.refresh()
      try? await Task.sleep(for: .seconds(2))
    }
  }

  // MARK: What the operator taps

  /// The wide key.
  func tapped(_ controller: KeyboardViewController) {
    if views.current !== controller { appeared(controller) }  // who can touch it has not left, whatever iOS reported
    if case .failed = writer.model, !center.isRecording {
      modelGuard.forgive()
    } else {
      let last = center.recording
      readSettings()
      center.tap()
      if center.recording != last { delivery.began(center.recording) }
    }
    loadModel()
  }

  func cancel() {
    delivery.cancelled(center.recording)
    center.cancel()
  }

  func accept(_ offer: KeyRow.Offer) {
    switch offer {
    case .insert: delivery.insert()
    }
  }

  func hide() { leave(because: "hide") { [views] in views.current?.dismissKeyboard() } }

  /// How long the keyboard stays for the last words. A simulator reads ten times slower than an iPhone.
  #if targetEnvironment(simulator)
    private static let patience = Duration.seconds(10)
  #else
    private static let patience = Duration.seconds(2)
  #endif

  /// Who is still speaking gets the text first, unless that takes too long.
  func leave(because reason: String, _ go: @escaping () -> Void) {
    center.stop(because: reason)
    Task {
      let end = ContinuousClock.now + (writer.model == .ready ? Self.patience : .zero)
      while center.isRecording || writer.isFinishing, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
      try? await Task.sleep(for: Delivery.arrival * 2)  // iOS drops an edit while it takes the keyboard away
      go()
    }
  }

  /// iOS reports what the app does to the field, but not that typed words have arrived. Without a second look, a short
  /// message that is sent before the next guess seems never to have been there.
  private func heard(_ number: Int, _ id: UUID, _ words: String) {
    delivery.heard(number, id, words)
    Task {
      try? await Task.sleep(for: Delivery.arrival)
      textChanged()
    }
  }

  /// Who sends a message has said everything. The microphone must not go on and write into the next one.
  func textChanged() {
    guard center.phase == .listening, delivery.wasSent(center.recording) else { return }
    center.stop(because: "sent")
  }

  // MARK: The speech model

  /// Loads the one that was chosen in the app.
  private func loadModel() {
    Task {
      for _ in 0..<20 {
        if let models = try? folder.folder("models") {
          readSettings()
          let name = choices.model
          if let model, model != name { modelGuard.forgive() }  // what went wrong with another one does not count
          model = name
          return writer.load(name) { try Self.load(models.appending(path: name)) }
        }
        try? await Task.sleep(for: .seconds(0.25))  // in the first moments, iOS can deny Full Access that is on
      }
    }
  }

  nonisolated private static func load(_ model: URL) throws -> Parakeet {
    guard FileManager.default.fileExists(atPath: model.path) else { throw NoModel() }
    return try Parakeet(folder: model)
  }

  func lowMemory() {
    events.log("memory.warning", ["used_mb": .number(Memory.now().used.rounded())])
  }

  // MARK: The microphone

  /// Why the web page need not even be asked for the microphone.
  private func obstacle() async -> MicrophoneFailure? {
    // In the first moments, iOS can deny Full Access that is on.
    while views.current?.hasFullAccess == false, let appearedAt, ContinuousClock.now - appearedAt < .seconds(5) {
      try? await Task.sleep(for: .seconds(0.25))
    }
    guard views.current?.hasFullAccess == true else { return .noFullAccess }
    // A running keyboard keeps its old answer, so the one that the app wrote down counts as well.
    let isAllowed = AVAudioApplication.shared.recordPermission == .granted || choices.mayUseMicrophone
    return isAllowed ? nil : .notAllowed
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
    Task.detached(priority: .background) { [journal] in journal.cleanUp() }
  }
}
