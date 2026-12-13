import UIKit
import YatCore

/// Brings finished texts into the text field. When the operator has gone somewhere else meanwhile, a text waits in the
/// journal until they say where it belongs.
@MainActor
@Observable
final class Delivery {
  enum Outcome: Equatable {
    case inserted(String)
    case nothingHeard
    case failed(String)
  }

  /// What became of the last dictation. Nil while a new one runs, and after the operator has left.
  private(set) var last: Outcome?
  /// Texts that need a tap, oldest first.
  private(set) var waiting: [Journal.Entry] = []

  /// Where the cursor was when a dictation began.
  private struct Place: Equatable {
    var visit: Int
    /// iOS numbers the text fields, but not in every app.
    var field: UUID?
  }

  @ObservationIgnored private let events: Events
  @ObservationIgnored private let journal: Journal
  @ObservationIgnored private let controller: () -> UIInputViewController?
  @ObservationIgnored private var places: [Int: Place] = [:]
  /// Goes up whenever the operator leaves the keyboard.
  @ObservationIgnored private var visit = 0

  /// `controller` is the keyboard view in use, or nil.
  init(events: Events, journal: Journal, controller: @escaping () -> UIInputViewController?) {
    self.events = events
    self.journal = journal
    self.controller = controller
  }

  func began(_ dictation: Int) {
    places[dictation] = here
    last = nil
  }

  func left() {
    visit += 1
    last = nil  // the next app has nothing to do with this text
  }

  func ended(_ dictation: Int, _ outcome: Writer.Outcome) {
    let place = places.removeValue(forKey: dictation)
    switch outcome {
    case .text(let id, let text):
      let isInserted = place != nil && place == here && journal.claim(id)
      events.log(isInserted ? "text.inserted" : "text.waits", [
        "recording": .number(Double(dictation)), "field_known": .flag(place?.field != nil),
      ])
      if isInserted { return insert(text, of: id) }
    case .nothingHeard:
      if place?.visit == visit { last = .nothingHeard }
    case .dropped:
      break
    case .failed(let error):
      last = .failed("\(error)")
    }
    refresh()
  }

  /// iOS drops a text without an error while it takes the keyboard away. So this one counts as inserted only when the
  /// keyboard is still there a moment later. Otherwise it is offered again.
  private func insert(_ text: String, of id: UUID) {
    insert(text)
    let visit = visit
    Task {
      if controller() != nil, visit == self.visit { journal.finish(id) }
      refresh()
    }
  }

  /// Texts of other processes wait in the same journal, and nobody tells this one.
  func refresh() {
    let texts = journal.waiting()
    if texts != waiting { waiting = texts }
  }

  // MARK: What the operator decides

  /// The oldest text that waits belongs here. If none waits, the last one is wanted once more.
  func insert() {
    guard controller() != nil else { return }
    let offered = waiting.first
    refresh()
    guard waiting.first == offered else { return }  // another keyboard was quicker, and now the operator can see that
    if let text = offered {
      waiting.removeFirst()
      _ = journal.claim(text.id)  // if iOS ends the keyboard now, the text may have arrived already
      insert(text.text, of: text.id)
    } else if case .inserted(let text) = last {
      insert(text)
    }
  }

  /// Nobody needs the oldest text that waits.
  func discard() {
    guard let text = waiting.first else { return }
    journal.finish(text.id)
    refresh()
  }

  // MARK: The text field

  private var here: Place? {
    guard let proxy = controller()?.textDocumentProxy else { return nil }
    // Some apps have no number, and reading it as a Swift property would then end the keyboard.
    return Place(visit: visit, field: (proxy as? NSObject)?.value(forKey: "documentIdentifier") as? UUID)
  }

  private func insert(_ text: String) {
    guard let proxy = controller()?.textDocumentProxy else { return }
    let isSearch = [.search, .go, .google, .yahoo].contains(proxy.returnKeyType ?? .default)
    let isAddress = [.URL, .webSearch, .emailAddress].contains(proxy.keyboardType ?? .default)
    let field = Insertion.Field(
      before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput, isSearchOrAddress: isSearch || isAddress)
    proxy.insertText(Insertion.text(text, into: field))
    last = .inserted(text)
  }
}
