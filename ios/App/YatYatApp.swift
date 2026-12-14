import SwiftUI
import YatCore
import YatDownload

@main
struct YatYatApp: App {
  private let setup: Setup
  private let models: ModelStore
  private let settings: Settings

  init() {
    let folder = SharedFolder(), events = Events(process: "app", in: folder)
    settings = Settings(folder)
    setup = Setup(folder: folder, settings: settings, events: events)
    models = ModelStore(Self.models(), folder: folder, settings: settings, events: events)
    events.log("process.start", Device.values.merging(setup.values) { $1 })
    Task.detached(priority: .background) {
      Journal(folder).cleanUp()  // the keyboard may not be in use any more
    }
  }

  var body: some Scene {
    WindowGroup { RootView(setup: setup, models: models, settings: settings) }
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
