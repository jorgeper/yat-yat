import UIKit
import YatCore

/// Brings finished texts into the text field. When the operator has gone somewhere else meanwhile, a text waits until
/// they say where it belongs.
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
  /// Texts without a place, oldest first.
  private(set) var waiting: [String] = []

  /// Where the cursor was when a dictation began.
  private struct Place: Equatable {
    var visit: Int
    /// iOS numbers the text fields, but not in every app.
    var field: UUID?
  }

  @ObservationIgnored private let events: Events
  @ObservationIgnored private let controller: () -> UIInputViewController?
  @ObservationIgnored private var places: [Int: Place] = [:]
  /// Goes up whenever the operator leaves the keyboard.
  @ObservationIgnored private var visit = 0

  /// `controller` is the keyboard view in use, or nil.
  init(events: Events, controller: @escaping () -> UIInputViewController?) {
    self.events = events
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

  func finished(_ dictation: Int, _ text: Result<String, any Error>) {
    let place = places.removeValue(forKey: dictation)
    switch text {
    case .success(""):
      if place?.visit == visit { last = .nothingHeard }
    case .success(let text):
      let isSamePlace = place != nil && place == here
      events.log(isSamePlace ? "text.inserted" : "text.waits", [
        "recording": .number(Double(dictation)), "field_known": .flag(place?.field != nil),
      ])
      if isSamePlace { insert(text) } else { waiting.append(text) }
    case .failure(let error):
      last = .failed("\(error)")
    }
  }

  /// The operator has decided that the oldest text belongs here.
  func insertWaiting() {
    guard !waiting.isEmpty, controller() != nil else { return }
    insert(waiting.removeFirst())
  }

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
