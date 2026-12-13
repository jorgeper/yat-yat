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
  private let views = ViewsOnScreen()
  /// When the newest view appeared. Nil before the first one.
  private var appearedAt: ContinuousClock.Instant?

  private init() {
    events = Events(process: "keyboard", in: folder)
    settings = Settings(folder)
    writer = Writer(events: events)
    microphone = WebMicrophone(events: events, source: WebMicrophone.page(in: folder)) { await KeyboardProcess.shared.obstacle() }
    center = DictationCenter(microphone: microphone, writer: writer, events: events)
    delivery = Delivery(events: events) { [views] in views.current }
    writer.onText = { [delivery] in delivery.finished($0, $1) }
    views.onChange = { [microphone] in microphone.move(to: $0.view) }
    views.onLeave = { [events, center, delivery] in
      events.log("keyboard.hidden")
      center.hidden()
      delivery.left()
    }
  }

  func appeared(_ controller: KeyboardViewController) {
    if appearedAt == nil { logStart() }
    appearedAt = .now
    let wasHidden = views.current == nil
    views.appeared(controller)
    if wasHidden { events.log("keyboard.shown", ["full_access": .flag(controller.hasFullAccess)]) }
    loadModel()
  }

  func willDisappear(_ controller: KeyboardViewController) { views.willDisappear(controller) }

  /// The big button.
  func tapped(_ controller: KeyboardViewController) {
    if views.current !== controller { appeared(controller) }  // who can touch it has not left, whatever iOS reported
    center.tap()
    if center.phase == .starting { delivery.began(center.recording) }
    loadModel()
  }

  /// In the first moments, iOS can deny Full Access that is on, and with it the folder of the model.
  private func loadModel() {
    Task {
      for _ in 0..<20 {
        if let models = try? folder.folder("models") { return writer.load { try Self.load(models.appending(path: "v3")) } }
        try? await Task.sleep(for: .seconds(0.25))
      }
    }
  }

  nonisolated private static func load(_ model: URL) throws -> Parakeet {
    guard FileManager.default.fileExists(atPath: model.path) else {
      throw Problem(description: "it is missing. script/device puts it on the iPhone.")
    }
    // iOS ends a keyboard that takes too much, in the middle of a sentence. See F4 and F5 in the design.
    if let limit = Memory.now().limit, limit < 131 {
      throw Problem(description: "this iPhone gives a keyboard \(Int(limit)) MB of memory, and it needs 131.")
    }
    return try Parakeet(folder: model)
  }

  private struct Problem: Error, CustomStringConvertible { var description: String }

  func lowMemory() {
    events.log("memory.warning", ["used_mb": .number(Memory.now().used.rounded())])
  }

  /// Why the web page need not even be asked for the microphone.
  private func obstacle() async -> MicrophoneFailure? {
    // In the first moments, iOS can deny Full Access that is on.
    while views.current?.hasFullAccess == false, let appearedAt, ContinuousClock.now - appearedAt < .seconds(5) {
      try? await Task.sleep(for: .seconds(0.25))
    }
    guard views.current?.hasFullAccess == true else { return .noFullAccess }
    // A running keyboard keeps its old answer, so the one that the app wrote down counts as well.
    let isAllowed = AVAudioApplication.shared.recordPermission == .granted || settings.mayUseMicrophone
    return isAllowed ? nil : .notAllowed
  }

  /// One line that says which phone this is and how much memory iOS gives this process.
  private func logStart() {
    let memory = Memory.now()
    var values = Device.values
    values["used_mb"] = .number(memory.used.rounded())
    if let limit = memory.limit { values["limit_mb"] = .number(limit.rounded()) }
    events.log("process.start", values)
  }
}
