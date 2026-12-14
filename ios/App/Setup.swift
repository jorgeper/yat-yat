import AVFAudio
import Observation
import UIKit
import YatCore

/// What has to be allowed once, and whether it is.
@MainActor
@Observable
final class Setup {
  private(set) var mayUseMicrophone = false
  /// iOS shows its question only once. After a "no", only the Settings app helps.
  private(set) var wasRefused = false
  private(set) var isKeyboardOn = false
  /// iOS does not say it. But only a keyboard with Full Access can write into the shared folder.
  private(set) var hadFullAccess = false

  @ObservationIgnored private let folder: SharedFolder
  @ObservationIgnored private let settings: Settings
  @ObservationIgnored private let events: Events

  init(folder: SharedFolder, settings: Settings, events: Events) {
    (self.folder, self.settings, self.events) = (folder, settings, events)
    refresh()
  }

  var isComplete: Bool { mayUseMicrophone && isKeyboardOn && hadFullAccess }
  var values: [String: Events.Value] {
    ["microphone": .flag(mayUseMicrophone), "keyboard": .flag(isKeyboardOn), "full_access": .flag(hadFullAccess)]
  }

  func refresh() {
    let mayUseMicrophone = AVAudioApplication.shared.recordPermission == .granted
    if settings.mayUseMicrophone != mayUseMicrophone { settings.mayUseMicrophone = mayUseMicrophone }
    // Not documented: iOS keeps the keyboards of the Settings app where every app can read them.
    let keyboards = UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []
    let isKeyboardOn = keyboards.contains { $0.hasPrefix("\(Bundle.main.bundleIdentifier ?? "").keyboard") }
    let hadFullAccess = (try? folder.folder("events").appending(path: "keyboard.jsonl").checkResourceIsReachable()) ?? false
    // Only changes, or every view would be drawn again.
    if self.mayUseMicrophone != mayUseMicrophone { self.mayUseMicrophone = mayUseMicrophone }
    let wasRefused = AVAudioApplication.shared.recordPermission == .denied
    if self.wasRefused != wasRefused { self.wasRefused = wasRefused }
    if self.isKeyboardOn != isKeyboardOn { self.isKeyboardOn = isKeyboardOn }
    if self.hadFullAccess != hadFullAccess { self.hadFullAccess = hadFullAccess }
  }

  func askForMicrophone() async {
    guard !wasRefused else { return openSettings() }
    let isAllowed = await AVAudioApplication.requestRecordPermission()
    events.log("setup.microphone", ["allowed": .flag(isAllowed)])
    refresh()
  }

  func openSettings() { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
}
