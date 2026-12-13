import AVFAudio
import UIKit
import YatCore

/// What all keyboard views of this process share. iOS replaces them all the time, so nothing that matters belongs to one.
@MainActor
final class KeyboardProcess {
  static let shared = KeyboardProcess()

  let center: DictationCenter
  private let microphone: WebMicrophone
  private let events: Events
  private let settings: Settings
  private let views = ViewsOnScreen()
  /// When the newest view appeared. Nil before the first one.
  private var appearedAt: ContinuousClock.Instant?

  private init() {
    let folder = SharedFolder()
    events = Events(process: "keyboard", in: folder)
    settings = Settings(folder)
    microphone = WebMicrophone(events: events) { await KeyboardProcess.shared.obstacle() }
    center = DictationCenter(microphone: microphone, events: events)
    views.onChange = { [microphone] in microphone.move(to: $0.view) }
    views.onLeave = { [events, center] in
      events.log("keyboard.hidden")
      center.hidden()
    }
  }

  func appeared(_ controller: KeyboardViewController) {
    if appearedAt == nil { logStart() }
    if views.current == nil { events.log("keyboard.shown", ["full_access": .flag(controller.hasFullAccess)]) }
    appearedAt = .now
    views.appeared(controller)
  }

  func willDisappear(_ controller: KeyboardViewController) { views.willDisappear(controller) }

  /// The big button.
  func tapped(_ controller: KeyboardViewController) {
    if views.current !== controller { appeared(controller) }  // who can touch it has not left, whatever iOS reported
    center.tap()
  }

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
