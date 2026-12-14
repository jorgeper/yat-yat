import UIKit
import YatCore

/// Brings dictated words into the text field: guesses while the operator speaks, and the right text at the end.
///
/// When the operator has left before that, the text waits in the journal. Back in the same place it completes itself.
/// Anywhere else, only the operator knows whether it belongs there.
@MainActor
@Observable
final class Delivery {
  enum Note: Equatable {
    case nothingHeard
    case failed(String)
  }

  struct Offer: Equatable {
    var id: UUID
    var text: String
  }

  /// What the operator should know about the last dictation.
  private(set) var note: Note?
  /// The oldest text with words that stand in no field.
  private(set) var offer: Offer?

  private struct Place: Equatable {
    var visit: Int
    /// iOS numbers the text fields, but not in every app.
    var field: UUID?
  }

  private struct Dictation {
    /// Where its newest words went, or where it began.
    var place: Place?
    var typing = Typing()
    var isCancelled = false
  }

  @ObservationIgnored private let events: Events
  @ObservationIgnored private let journal: Journal
  @ObservationIgnored private let controller: () -> UIInputViewController?
  @ObservationIgnored private var dictations: [Int: Dictation] = [:]
  /// Texts that are typed, while nobody knows yet whether they arrive.
  @ObservationIgnored private var arriving: Set<UUID> = []
  static let arrival = Duration.milliseconds(100)
  /// Goes up whenever the operator leaves the keyboard.
  @ObservationIgnored private var visit = 0
  /// iOS is swapping what it knows of the text field, on another thread. Who reads it meanwhile can end the keyboard. So
  /// whatever comes again by itself waits for the next time.
  @ObservationIgnored var isFieldChanging = false

  /// `controller` is the keyboard view in use, or nil.
  init(events: Events, journal: Journal, controller: @escaping () -> UIInputViewController?) {
    self.events = events
    self.journal = journal
    self.controller = controller
  }

  // MARK: One dictation

  func began(_ number: Int) {
    dictations[number] = Dictation(place: here)
    note = nil
  }

  /// The newest guess goes to the cursor, wherever that is now.
  func heard(_ number: Int, _ id: UUID, _ words: String) {
    guard !isFieldChanging, let here, let field, var dictation = dictations[number], !dictation.isCancelled,
      dictation.place?.visit == here.visit
    else { return }
    let before = dictation.typing
    let edit = dictation.typing.guess(words, in: field)
    dictation.place = here
    dictations[number] = dictation
    if dictation.typing != before { journal.note(dictation.typing, of: id) }
    apply(edit)
  }

  /// The operator does not want the words. They leave the field at once, and the whole text can still come back.
  func cancelled(_ number: Int) {
    guard var dictation = dictations[number] else { return }
    if dictation.place == here, let field { apply(dictation.typing.takeBack(from: field)) }
    dictation.isCancelled = true
    dictations[number] = dictation
  }

  func ended(_ number: Int, _ outcome: Writer.Outcome) {
    var dictation = dictations.removeValue(forKey: number)
    let isHere = dictation?.place != nil && dictation?.place == here
    switch outcome {
    case .text(let id, let text):
      note = nil  // perhaps it is the text that could not be read before
      // The journal does not know yet what was sent since the last guess, or was taken back.
      if let dictation, !isHere { journal.note(dictation.typing, of: id) }
      let isInserted = isHere && journal.claim(id)
      events.log(isInserted ? "text.inserted" : "text.waits", [
        "recording": .number(Double(number)), "field_known": .flag(dictation?.place?.field != nil),
      ])
      if isInserted { return complete(id, text, dictation?.typing ?? Typing()) }
    case .nothingHeard:
      if isHere, let field, let edit = dictation?.typing.takeBack(from: field) { apply(edit) }
      if dictation?.place?.visit == visit { note = .nothingHeard }
    case .dropped:
      break
    case .failed(let error):
      note = .failed("\(error)")
    }
    refresh()
  }

  /// Whether the app has sent the words of this dictation. Another field that is empty is only another place.
  func wasSent(_ number: Int) -> Bool {
    guard !isFieldChanging, let field, dictations[number]?.place == here else { return false }
    return dictations[number]?.typing.wasSent(from: field) == true
  }

  func left() {
    visit += 1
    note = nil  // the next app has nothing to do with it
  }

  /// iOS drops an edit without an error while it takes the keyboard away. So the text counts as inserted only when the
  /// keyboard is still there a moment later. Otherwise it is offered.
  private func complete(_ id: UUID, _ text: String, _ typing: Typing) {
    guard let field else { return }
    if offer?.id == id { offer = nil }  // a tap on it would insert the text twice
    var typing = typing
    apply(typing.finish(text, in: field))
    let visit = visit
    arriving.insert(id)
    Task {
      try? await Task.sleep(for: Self.arrival)
      arriving.remove(id)
      if controller() != nil, visit == self.visit { journal.finish(id) }
      refresh()
    }
  }

  // MARK: Texts that wait

  /// Looks into the journal. Other processes leave texts there, too, and nobody tells this one.
  func refresh() {
    let texts = journal.waiting().filter { !arriving.contains($0.id) }
    // Not while somebody speaks: a new message can begin with the same words as the one that waits.
    if !texts.isEmpty, dictations.isEmpty, !isFieldChanging, let field {
      for text in texts {
        guard let typing = text.typing?.reopened(in: field), journal.claim(text.id) else { continue }
        events.log("text.completed")
        return complete(text.id, text.text, typing)
      }
    }
    let offers = texts.lazy.compactMap { text in
      (text.typing ?? Typing()).missing(of: text.text).map { Offer(id: text.id, text: $0) }
    }
    if offer != offers.first { offer = offers.first }
  }

  /// The text on offer belongs here.
  func insert() {
    guard controller() != nil, let offered = offer else { return }
    refresh()
    guard offer == offered else { return }  // another keyboard was quicker, and now the operator can see that
    _ = journal.claim(offered.id)  // if iOS ends the keyboard now, the text may have arrived already
    complete(offered.id, offered.text, Typing())
  }

  /// Nobody needs the text on offer.
  func discard() {
    guard let offer else { return }
    journal.finish(offer.id)
    refresh()
  }

  // MARK: The text field

  private var here: Place? {
    guard let proxy = controller()?.textDocumentProxy else { return nil }
    // Some apps have no number, and reading it as a Swift property would then end the keyboard.
    return Place(visit: visit, field: (proxy as? NSObject)?.value(forKey: "documentIdentifier") as? UUID)
  }

  private var field: Insertion.Field? {
    guard let proxy = controller()?.textDocumentProxy else { return nil }
    let (before, after) = (proxy.documentContextBeforeInput, proxy.documentContextAfterInput)
    // All but these two end the input or go to the next field, as after a name or a search. Those are no sentences.
    let hasOneLine = ![.default, .send].contains(proxy.returnKeyType ?? .default)
    let isAddress = [.URL, .webSearch, .emailAddress].contains(proxy.keyboardType ?? .default)
    let isSilent = before == nil && after == nil && proxy.hasText
    return Insertion.Field(
      before: before, after: after, isOneLine: hasOneLine || isAddress,
      isReadable: !isSilent && (proxy.selectedText ?? "").isEmpty)
  }

  /// iOS passes everything that is done in one go to the app together, so a correction does not flicker.
  private func apply(_ edit: Typing.Edit) {
    guard let proxy = controller()?.textDocumentProxy else { return }
    for _ in 0..<edit.deletions { proxy.deleteBackward() }
    if !edit.insertion.isEmpty { proxy.insertText(edit.insertion) }
  }
}
