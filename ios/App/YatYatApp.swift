import SwiftUI
import YatCore

@main
struct YatYatApp: App {
  private let setup: Setup

  init() {
    let folder = SharedFolder()
    let events = Events(process: "app", in: folder)
    events.log("process.start", Device.values)
    setup = Setup(settings: Settings(folder), events: events)
  }

  var body: some Scene {
    WindowGroup { SetupView(setup: setup) }
  }
}
