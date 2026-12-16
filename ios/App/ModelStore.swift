import Observation
import UIKit
import YatCore
import YatDownload

/// The speech models on this iPhone, and the download of one at a time. This is all that Yat Yat needs the internet
/// for.
@MainActor
@Observable
final class ModelStore {
  enum State: Equatable {
    /// Bytes that are there. They stay when the download stops.
    case missing(Int)
    case loading(Int)
    case ready
  }

  let models: [SpeechModel]
  private(set) var states: [SpeechModel.ID: State] = [:]
  /// Why the last download has stopped, by model.
  private(set) var problems: [SpeechModel.ID: String] = [:]
  /// The one that the keyboard uses.
  private(set) var chosen: SpeechModel.ID

  @ObservationIgnored private let folder: SharedFolder
  @ObservationIgnored private let settings: Settings
  @ObservationIgnored private let events: Events
  @ObservationIgnored private var download: Task<Void, Never>?
  @ObservationIgnored private var timeInBackground = UIBackgroundTaskIdentifier.invalid

  init(_ models: [SpeechModel], folder: SharedFolder, settings: Settings, events: Events) {
    (self.models, self.folder, self.settings, self.events) = (models, folder, settings, events)
    chosen = settings.model
    refresh()
  }

  var isLoading: Bool { states.values.contains { if case .loading = $0 { true } else { false } } }

  /// script/device can bring a model as well.
  func refresh() {
    for model in models where !isLoading(model) {
      guard let download = try? ModelDownload(model, into: folder.folder("models")) else { continue }
      let state = download.isFinished ? State.ready : .missing(download.arrived)
      if states[model.id] != state { states[model.id] = state }
    }
  }

  /// The switch of a model. One of them is always on, so to switch off the chosen one means to use another one.
  func use(_ model: SpeechModel, _ isOn: Bool = true) {
    let other = models.first { $0.id != model.id && states[$0.id] == .ready }
    guard let model = isOn ? model : other else { return }
    settings.model = model.id
    chosen = model.id
    ModelGuard(folder, system: "").forgive()  // what went wrong with another one does not count
  }

  /// The one that the keyboard uses, or another one.
  var chosenModel: SpeechModel { models.first { $0.id == chosen } ?? models[0] }

  /// There is something of it on this iPhone, or something to say about it.
  func isHere(_ model: SpeechModel) -> Bool { states[model.id] != .missing(0) || problems[model.id] != nil }

  /// Not the one that the keyboard uses.
  func canDelete(_ model: SpeechModel) -> Bool {
    switch states[model.id] {
    case .ready: model.id != chosen
    case .missing: isHere(model)
    case .loading, nil: false
    }
  }

  /// Also what a stopped download has left.
  func delete(_ model: SpeechModel) {
    guard canDelete(model), let folder = try? folder.folder("models") else { return }
    for name in [model.id, "\(model.id).download"] { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
    problems[model.id] = nil
    refresh()
  }

  func load(_ model: SpeechModel) {
    guard download == nil else { return }
    problems[model.id] = lackOfStorage(for: model)
    guard problems[model.id] == nil else { return }
    states[model.id] = .loading(0)
    download = Task {
      do {
        try await ModelDownload(model, into: folder.folder("models")).run { arrived in
          Task { @MainActor in self.arrived(arrived, of: model) }
        }
        events.log("model.downloaded", ["model": .text(model.id)])
        if states[chosen] != .ready { use(model) }
      } catch where !Task.isCancelled {
        events.log("model.download.failed", ["model": .text(model.id), "reason": .text("\(error)")])
        problems[model.id] = (error as? ModelDownload.Problem)?.description ?? error.localizedDescription
      } catch {}
      download = nil
      states[model.id] = nil
      refresh()
    }
  }

  func stop() { download?.cancel() }

  /// What was cut off when iOS has ended the app, as it may while somebody switches our keyboard on.
  func resume() {
    if case .missing(1...) = states[chosen], problems[chosen] == nil { load(chosenModel) }
  }

  /// iOS gives an app about half a minute after somebody has left it. Mostly, that is enough for a visit to the Settings
  /// app. After that, the download waits until the app is back.
  func goOnInBackground() {
    guard download != nil, timeInBackground == .invalid else { return }
    timeInBackground = UIApplication.shared.beginBackgroundTask { self.endTimeInBackground() }
    Task {
      await download?.value
      endTimeInBackground()
    }
  }

  /// iOS ends an app that does not say this.
  private func endTimeInBackground() {
    UIApplication.shared.endBackgroundTask(timeInBackground)
    timeInBackground = .invalid
  }

  /// With less, the keyboard would not use the model, because iOS has no room to prepare it.
  private func lackOfStorage(for model: SpeechModel) -> String? {
    let arrived = if case .missing(let bytes) = states[model.id] { bytes } else { 0 }
    let needed = Double(model.bytes - arrived) / 1e9 + ModelGuard.neededStorage
    let free = ModelGuard.freeStorage()
    guard free < needed else { return nil }
    let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
    return "Needs \(needed.formatted(number)) GB of free storage. \(free.formatted(number)) GB are free."
  }

  private func isLoading(_ model: SpeechModel) -> Bool { if case .loading = states[model.id] { true } else { false } }

  private func arrived(_ bytes: Int, of model: SpeechModel) {
    if isLoading(model) { states[model.id] = .loading(bytes) }
  }
}
