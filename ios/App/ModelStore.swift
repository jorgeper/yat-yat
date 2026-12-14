import Observation
import UIKit
import YatCore
import YatDownload

/// The speech models on this iPhone, and the download of one at a time. This is all that YatYat needs the internet for.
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

  init(_ models: [SpeechModel], folder: SharedFolder, settings: Settings, events: Events) {
    (self.models, self.folder, self.settings, self.events) = (models, folder, settings, events)
    chosen = settings.model
    removeOthers()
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

  func use(_ model: SpeechModel) {
    settings.model = model.id
    chosen = model.id
    ModelGuard(folder, system: "").forgive()  // what went wrong with another one does not count
  }

  /// The one that the keyboard uses, or another one.
  var chosenModel: SpeechModel { models.first { $0.id == chosen } ?? models[0] }

  func canDelete(_ model: SpeechModel) -> Bool {
    switch states[model.id] {
    case .ready: true
    case .missing(let arrived): arrived > 0
    case .loading, nil: false
    }
  }

  /// Also what a stopped download has left.
  func delete(_ model: SpeechModel) {
    guard canDelete(model), let folder = try? folder.folder("models") else { return }
    for name in [model.id, "\(model.id).download"] { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
    problems[model.id] = nil
    refresh()
    if model.id == chosen, let other = models.first(where: { states[$0.id] == .ready }) { use(other) }
  }

  /// Models that only an earlier version of the app knew, and a download whose model has come in another way.
  private func removeOthers() {
    guard let folder = try? folder.folder("models") else { return }
    let known = models.map { model in
      let isThere = FileManager.default.fileExists(atPath: folder.appending(path: model.id).path)
      return isThere ? model.id : "\(model.id).download"
    }
    for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !known.contains(name) {
      try? FileManager.default.removeItem(at: folder.appending(path: name))
    }
  }

  func load(_ model: SpeechModel) {
    guard download == nil else { return }
    problems[model.id] = lackOfStorage(for: model)
    guard problems[model.id] == nil else { return }
    states[model.id] = .loading(0)
    UIApplication.shared.isIdleTimerDisabled = true  // iOS stops the download soon after the screen goes dark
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
      UIApplication.shared.isIdleTimerDisabled = false
      download = nil
      states[model.id] = nil
      refresh()
    }
  }

  func stop() { download?.cancel() }

  /// With less, the keyboard would not use the model, because iOS has no room to prepare it.
  private func lackOfStorage(for model: SpeechModel) -> String? {
    let arrived = if case .missing(let bytes) = states[model.id] { bytes } else { 0 }
    let needed = Double(model.bytes - arrived) / 1e9 + ModelGuard.neededStorage
    let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    guard let free = values?.volumeAvailableCapacityForImportantUsage.map({ Double($0) / 1e9 }), free < needed else { return nil }
    let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
    return "It needs \(needed.formatted(number)) GB of free storage, and \(free.formatted(number)) GB are free."
  }

  private func isLoading(_ model: SpeechModel) -> Bool { if case .loading = states[model.id] { true } else { false } }

  private func arrived(_ bytes: Int, of model: SpeechModel) {
    if isLoading(model) { states[model.id] = .loading(bytes) }
  }
}
