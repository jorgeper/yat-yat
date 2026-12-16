import AVFAudio
import Observation
import SwiftUI
import YatCore

/// What the keyboard needs, whether it is there, and which screen of the setup is open.
@MainActor
@Observable
final class Setup {
  private(set) var facts = SetupFacts()
  /// Our keyboard is on the screen and gets the model ready. False after five minutes, because then something is wrong.
  private(set) var isGettingReady = false
  private(set) var modelProblem: String?
  /// iOS shows its question only once. After a "no", only the Settings app helps.
  private(set) var wasRefused = false
  /// Nil while the app shows its pages.
  private(set) var screen: SetupScreen?

  @ObservationIgnored private let folder: SharedFolder
  @ObservationIgnored private let settings: Settings
  @ObservationIgnored private let models: ModelStore
  @ObservationIgnored private let events: Events
  /// What has to stay when iOS ends the app, as it may while the operator is in the Settings app.
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var wasListed: Bool? = true
  @ObservationIgnored private var hasAnswered = false

  init(folder: SharedFolder, settings: Settings, models: ModelStore, events: Events, defaults: UserDefaults = .standard) {
    (self.folder, self.settings, self.models, self.events, self.defaults) = (folder, settings, models, events, defaults)
    refresh()
    screen = SetupScreen(isFinished: isFinished, facts)
    #if DEBUG  // for tests and pictures: -setup tryIt
      if let asked = defaults.string(forKey: "setup").flatMap(SetupScreen.init(rawValue:)) { screen = asked }
    #endif
  }

  // MARK: The facts

  /// All of this can change in the Settings app or in the keyboard, and nobody tells us.
  func refresh() {
    let permission = AVAudioApplication.shared.recordPermission, mayUseMicrophone = permission == .granted
    // A keyboard believes this answer only when the app wrote it after the keyboard started. So the first look of each
    // run dates it too: then opening Yat Yat also helps a keyboard that iOS let run through a new answer in Settings.
    if settings.mayUseMicrophone != mayUseMicrophone || !hasAnswered {
      settings.change { ($0.mayUseMicrophone, $0.microphoneAnsweredAt) = (mayUseMicrophone, .now) }
      hasAnswered = true
    }
    if wasRefused != (permission == .denied) { wasRefused = permission == .denied }

    // Not documented: iOS keeps the keyboards of the Settings app where every app can read them.
    let isListed = defaults.stringArray(forKey: "AppleKeyboards").map { $0.contains { $0.hasPrefix(Bundle.main.keyboard) } }
    if isListed == false, wasListed != false { reportsCountFrom = .now }  // Full Access has to be allowed again, too
    wasListed = isListed

    let report = KeyboardReport.read(from: folder)
    let hasReported = report?.confirmsFullAccess(since: reportsCountFrom) ?? false
    let now = report.flatMap { $0.at.timeIntervalSinceNow > -5 ? $0 : nil }  // until the model is ready, it reports every two seconds
    let isLoading = now?.loadingSince.map { $0.timeIntervalSinceNow > -300 } ?? false
    if isGettingReady != isLoading { isGettingReady = isLoading }
    if modelProblem != now?.modelProblem { modelProblem = now?.modelProblem }
    let new = SetupFacts(
      microphone: mayUseMicrophone, model: models.states[models.chosen] == .ready,
      keyboardOn: hasReported ? true : isListed, fullAccess: hasReported,  // the keyboard knows it better than the list
      modelWorks: report?.readyModel == KeyboardReport.ready(models.chosen))
    guard facts != new else { return }  // or every view would be drawn again
    facts = new
    guard let screen else { return }
    self.screen = screen.after(new)
    events.log("setup.changed", values)
  }

  var values: [String: Events.Value] {
    [
      "microphone": .flag(facts.microphone), "keyboard": facts.keyboardOn.map(Events.Value.flag) ?? "unknown",
      "full_access": .flag(facts.fullAccess), "model": .flag(facts.model), "model_works": .flag(facts.modelWorks),
    ]
  }

  /// What has stopped working since the setup, for the banner on the pages.
  var missing: LocalizedStringKey? {
    switch facts.lost {
    case .microphone: "Microphone is off"
    case .keyboard: "Keyboard is off"
    case .model where facts.model: "Speech model is not ready"
    case .model: "No speech model"
    default: nil
    }
  }

  // MARK: What the operator does

  func askForMicrophone() async {
    let isAllowed = await AVAudioApplication.requestRecordPermission()
    events.log("setup.microphone", ["allowed": .flag(isAllowed)])
    refresh()
  }

  func openSettings() { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }

  func tryIt() { screen = .tryIt }

  /// Also when something is still missing. Then the banner on the pages says so.
  func finish() {
    isFinished = true
    screen = nil
  }

  /// When iOS ends the app in the middle, it begins here again.
  func open() {
    isFinished = false
    screen = .list
  }

  /// "Re-run setup". The keyboard has to show Full Access once more, because nobody tells us when it is taken away.
  func startAgain() {
    reportsCountFrom = .now
    refresh()
    open()
  }

  // MARK: What stays

  private var isFinished: Bool {
    get { defaults.bool(forKey: "setupComplete") }
    set { defaults.set(newValue, forKey: "setupComplete") }
  }

  private var reportsCountFrom: Date {
    get { defaults.object(forKey: "setupReportsFrom") as? Date ?? .distantPast }
    set { defaults.set(newValue, forKey: "setupReportsFrom") }
  }
}

extension Bundle {
  /// The keyboard's bundle identifier: the app's, followed by ".keyboard", as project.yml names it.
  var keyboard: String { "\(bundleIdentifier ?? "").keyboard" }
}
