import AVFAudio
import Observation
import YatCore

/// What only the app can do for the keyboard.
@MainActor
@Observable
final class Setup {
  private(set) var mayUseMicrophone = false

  @ObservationIgnored private let settings: Settings
  @ObservationIgnored private let events: Events

  init(settings: Settings, events: Events) {
    self.settings = settings
    self.events = events
    refresh()
  }

  func refresh() {
    mayUseMicrophone = AVAudioApplication.shared.recordPermission == .granted
    if settings.mayUseMicrophone != mayUseMicrophone { settings.mayUseMicrophone = mayUseMicrophone }
  }

  /// iOS shows its question only once. After a "no", only the Settings app helps.
  func askForMicrophone() async {
    let isAllowed = await AVAudioApplication.requestRecordPermission()
    events.log("setup.microphone", ["allowed": .flag(isAllowed)])
    refresh()
  }
}
