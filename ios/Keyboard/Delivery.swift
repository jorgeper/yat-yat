import UIKit
import YatCore

/// Brings dictated words into the text field: the right text at the end, and until then guesses. Those go into the
/// field, too, or into a preview in the keyboard.
///
/// When the operator has left before that, the text waits in the journal. Back in the same place it completes itself.
/// Anywhere else, only the operator knows whether it belongs there.
@MainActor
@Observable
final class Delivery {
  enum Note: Equatable {
    case nothingHeard
    case unsaved
    case failed(String)
  }

  struct Offer: Equatable {
    var id: UUID
    var text: String
  }

  /// What the operator should know about the last dictation.
  private(set) var note: Note?
  /// The words of the newest dictation. Nil when they go straight into the field.
  private(set) var preview: LiveWords?
  /// The oldest text with words that stand in no field.
  private(set) var offer: Offer?

  private struct Place: Equatable {
    var visit: Int
    /// iOS numbers the text fields, but not in every app.
    var field: UUID?
  }

  private struct Dictation {
    enum Mode { case direct, preview, stopped, cancelled }
    /// Where its newest words went, or where it began.
    var place: Place?
    var typing = Typing()
    var mode: Mode
    /// Compare selections without retaining the host's selected text or putting it in the journal.
    var selectionAtStop: Int?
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
  /// The keyboard views whose text field iOS is swapping at this moment, and since when.
  @ObservationIgnored private var changing: [ObjectIdentifier: ContinuousClock.Instant] = [:]
  /// What has to read the field, and waits for the end of that.
  @ObservationIgnored private var late: [() -> Void] = []
  /// How often iOS has swapped it since the last text, and how long that took at most.
  @ObservationIgnored private var swaps = (count: 0, longest: Duration.zero)

  /// `controller` is the keyboard view in use, or nil.
  init(events: Events, journal: Journal, controller: @escaping () -> UIInputViewController?) {
    self.events = events
    self.journal = journal
    self.controller = controller
  }

  // MARK: When the field can be read

  /// iOS swaps all that it knows of the text field, on another thread. Who reads it meanwhile can end the keyboard: on an
  /// iPhone Duo, that happened twice within six minutes.
  var isFieldChanging: Bool { !changing.isEmpty }

  func fieldWillChange(of controller: UIInputViewController) {
    let id = ObjectIdentifier(controller), start = ContinuousClock.now
    guard changing[id] == nil else { return }
    changing[id] = start
    Task {  // iOS promises an end, but a dictation must not wait for it for good
      try? await Task.sleep(for: .seconds(1))
      if changing[id] == start { fieldDidChange(of: id) }
    }
  }

  func fieldDidChange(of controller: UIInputViewController) { fieldDidChange(of: ObjectIdentifier(controller)) }

  private func fieldDidChange(of id: ObjectIdentifier) {
    guard let start = changing.removeValue(forKey: id) else { return }
    swaps = (swaps.count + 1, max(swaps.longest, ContinuousClock.now - start))
    guard !isFieldChanging else { return }
    let actions = late
    late = []
    for action in actions { action() }
  }

  /// Now, or as soon as iOS is done with the field. All of it stays in its order.
  func whenReadable(_ action: @escaping () -> Void) { if isFieldChanging { late.append(action) } else { action() } }

  // MARK: One dictation

  func began(_ number: Int, showsPreview: Bool) {
    dictations[number] = Dictation(mode: showsPreview ? .preview : .direct)
    preview = showsPreview ? LiveWords() : nil
    note = nil
    whenReadable { [self, visit] in
      guard visit == self.visit else { return }
      dictations[number]?.place = here
    }
  }

  /// The newest guess goes to the cursor, wherever that is now.
  func heard(_ number: Int, _ id: UUID, _ words: String) {
    guard var dictation = dictations[number] else { return }
    switch dictation.mode {
    case .preview:
      if number == dictations.keys.max() { preview?.guess(words) }
      return
    case .stopped, .cancelled: return
    case .direct: break
    }
    guard !isFieldChanging, let here, let field, dictation.place?.visit == here.visit else { return }
    let before = dictation.typing
    let edit = dictation.typing.guess(words, in: field, document: here.field)
    dictation.place = here
    dictations[number] = dictation
    if dictation.typing != before { journal.note(dictation.typing, of: id) }
    apply(edit)
  }

  /// Freeze the destination. The preview stays out of the field even if a late guess arrives before the final text.
  func stopped(_ number: Int) {
    guard var dictation = dictations[number], dictation.mode != .cancelled else { return }
    if !isFieldChanging, dictation.place?.visit == visit {
      if dictation.mode == .preview { dictation.place = here }
      if dictation.place == here { dictation.selectionAtStop = selection }
    }
    dictation.mode = .stopped
    dictations[number] = dictation
    if number == dictations.keys.max() { preview = nil }
  }

  /// The operator does not want the words. They leave the field at once.
  func cancelled(_ number: Int) {
    dictations[number]?.mode = .cancelled
    if number == dictations.keys.max() { preview = nil }
    whenReadable { [self] in
      guard var dictation = dictations[number], dictation.place == here, let field else { return }
      let edit = dictation.typing.takeBack(from: field)
      dictations[number] = dictation
      apply(edit)
    }
  }

  func ended(_ number: Int, _ outcome: Writer.Outcome) {
    if number == dictations.keys.max() { preview = nil }
    whenReadable { [self] in end(number, outcome) }
  }

  private func end(_ number: Int, _ outcome: Writer.Outcome) {
    var dictation = dictations.removeValue(forKey: number)
    // After a preview, no field has any of the words yet. So they belong where the cursor is now.
    let isHere = here != nil && (dictation?.mode == .preview ? dictation?.place?.visit == visit : dictation?.place == here)
      && (dictation?.mode != .stopped || dictation?.selectionAtStop == selection)
    switch outcome {
    case .text(let id, _) where dictation?.mode == .cancelled:
      journal.finish(id)  // ✕ came a moment after the dictation had ended by itself
    case .text(let id, let text):
      note = nil  // perhaps it is the text that could not be read before
      // The journal does not know yet what was sent since the last guess, or was taken back.
      if let dictation, !isHere { journal.note(dictation.typing, of: id) }
      let isInserted = isHere && journal.claim(id)
      events.log(isInserted ? "text.inserted" : "text.waits", [
        "recording": .number(Double(number)), "field_known": .flag(dictation?.place?.field != nil),
        "field_swaps": .number(Double(swaps.count)), "longest_swap_ms": .number((swaps.longest / .milliseconds(1)).rounded()),
      ])
      swaps = (0, .zero)
      if isInserted { return complete(id, text, dictation?.typing ?? Typing()) }
    case .nothingHeard:
      if isHere, let field, let edit = dictation?.typing.takeBack(from: field) { apply(edit) }
      if dictation?.place?.visit == visit { showNothingHeard() }
    case .dropped:
      break
    case .unsaved:
      note = .unsaved
    case .failed(let error):
      note = .failed("\(error)")
    }
    refresh()
  }

  /// As long as on the Mac.
  private func showNothingHeard() {
    note = .nothingHeard
    Task {
      try? await Task.sleep(for: .seconds(1.2))
      if note == .nothingHeard { note = nil }
    }
  }

  /// Whether the app has sent the words of this dictation. Another field that is empty is only another place.
  func wasSent(_ number: Int) -> Bool {
    guard dictations[number]?.mode == .direct, !isFieldChanging, let field, dictations[number]?.place == here else { return false }
    return dictations[number]?.typing.wasSent(from: field) == true
  }

  func left() {
    visit += 1
    (note, preview) = (nil, nil)  // the next app has nothing to do with it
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
    var destination: Insertion.Field?
    if !texts.isEmpty, dictations.isEmpty, !isFieldChanging, let here, let field {
      destination = field
      for text in texts {
        guard let typing = text.typing?.reopened(in: field, document: here.field), journal.claim(text.id) else { continue }
        events.log("text.completed")
        return complete(text.id, text.text, typing)
      }
    }
    let offers = texts.lazy.compactMap { text in
      (text.typing ?? Typing()).missing(of: text.text, in: destination).map { Offer(id: text.id, text: $0) }
    }
    if offer != offers.first { offer = offers.first }
  }

  /// The text on offer belongs here.
  func insert() { whenReadable { [self] in insertOffer() } }

  private func insertOffer() {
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

  private var selection: Int? {
    guard let proxy = controller()?.textDocumentProxy, let text = proxy.selectedText, !text.isEmpty else { return nil }
    // The same word can be selected twice in different parts of the same field.
    var location = Hasher()
    location.combine(proxy.documentContextBeforeInput)
    location.combine(text)
    location.combine(proxy.documentContextAfterInput)
    return location.finalize()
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
