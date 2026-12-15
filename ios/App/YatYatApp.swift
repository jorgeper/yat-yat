import SwiftUI
import YatCore
import YatDownload

@main
struct YatYatApp: App {
  private let setup: Setup
  private let models: ModelStore
  private let choices: Choices
  private let history: History

  init() {
    let folder = SharedFolder(), events = Events(process: "app", in: folder), settings = Settings(folder)
    choices = Choices(settings)
    history = History(folder)
    // A keyboard that was frozen until now could still have written something.
    if settings.read()?.keepsHistory == false { history.clear() }
    models = ModelStore(Self.models(), folder: folder, settings: settings, events: events)
    setup = Setup(folder: folder, settings: settings, models: models, events: events)
    events.log("process.start", Device.values.merging(setup.values) { $1 })
    Task { [models, setup, choices] in
      while true {  // all of this can change in the Settings app or in the keyboard, and nobody tells us
        models.refresh()
        setup.refresh()
        choices.refresh()
        try? await Task.sleep(for: .seconds(1))
      }
    }
    Task.detached(priority: .background) {
      Journal(folder).cleanUp()  // the keyboard may not be in use any more
    }
  }

  var body: some Scene {
    WindowGroup { RootView(setup: setup, models: models, choices: choices, history: history).tint(.accent) }
  }

  private static func models() -> [SpeechModel] {
    // The list is in the app itself, so this cannot fail.
    let models = try! SpeechModel.all(in: Bundle.main.url(forResource: "models", withExtension: "json")!)
    #if DEBUG && targetEnvironment(simulator)
      // script/test brings the files from this Mac: -mirror http://127.0.0.1:8000
      if let mirror = UserDefaults.standard.url(forKey: "mirror") { return models.map { $0.mirrored(at: mirror) } }
    #endif
    return models
  }
}
