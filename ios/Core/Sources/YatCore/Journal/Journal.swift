import Foundation
import Synchronization
import System

/// Every dictation from its first sound until its text is inserted or discarded, as files that app and keyboard share.
///
/// iOS can end a process at any line, or freeze it there and let it go on minutes later, when another one has long done
/// its work. So every decision is one new file, and the first process to create it wins. File locks would be simpler,
/// but iOS ends a frozen process that holds one.
public final class Journal: Sendable {
  public struct Entry: Equatable, Sendable, Identifiable {
    public let id: UUID
    public var text: String
    /// When the dictation started.
    var date: Date
    /// An insertion began and was never confirmed.
    public var isClaimed: Bool
    /// What stands in a text field already.
    public var typing: Typing?
  }

  /// The files of a dictation, named by its ID. `cleanUp` deletes them in this order.
  private enum Kind: String, CaseIterable {
    case sound = "pcm"
    /// What the dictation has typed into a text field so far.
    case typing
    case text = "json"
    /// Somebody is about to insert the text.
    case claim = "claimed"
    /// Inserted or discarded.
    case done
    /// A text that is still being written. It has an ID of its own.
    case draft
  }

  private struct Text: Codable {
    var text: String
    var date: Date
  }

  private let shared: SharedFolder
  /// Nil until iOS grants access to the shared folder. Until then there are no texts, and sound cannot be kept.
  private let opened = Mutex<URL?>(nil)

  public init(_ shared: SharedFolder) { self.shared = shared }

  /// One channel, 16,000 samples a second, values from -1 to 1. They are stored as 16-bit little endian.
  public func append(_ sound: [Float], to id: UUID) throws {
    guard !sound.isEmpty else { return }
    let samples = sound.map { Int16((max(-1, min(1, $0)) * 32_767).rounded()).littleEndian }
    let file = try FileDescriptor.open(
      url(id, .sound).path, .writeOnly, options: [.append, .create], permissions: .ownerReadWrite)
    try file.closeAfter {
      let end = try file.seek(offset: 0, from: .end)
      do {
        _ = try samples.withUnsafeBytes { try file.writeAll($0) }
      } catch {
        try? file.resize(to: end)  // after half a sample, all that follows would be noise
        throw error
      }
    }
  }

  /// At most `count` samples, fewer at the end. Ten minutes at once would take 38 MB from a keyboard that has little.
  public func sound(of id: UUID, from start: Int = 0, count: Int) throws -> [Float] {
    let file = try FileHandle(forReadingFrom: url(id, .sound))
    defer { try? file.close() }
    try file.seek(toOffset: UInt64(start * 2))
    return (try file.read(upToCount: count * 2) ?? Data()).withUnsafeBytes { bytes in
      // An odd byte at the end is half a sample: the process was ended while it wrote.
      (0..<bytes.count / 2).map {
        Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))) / 32_767
      }
    }
  }

  /// The process that owns the sound still lives, although it writes nothing. Call it every second while the sound
  /// waits for the model or is read.
  public func renew(_ id: UUID) {
    if let sound = try? url(id, .sound) { utimes(sound.path, nil) }
  }

  /// If iOS ends this process, the next one can complete what stands in the text field.
  public func note(_ typing: Typing, of id: UUID) {
    guard !exists(id, .done) else { return }  // another process has finished it while iOS had frozen this one
    try? JSONEncoder().encode(typing).write(to: url(id, .typing), options: .atomic)
  }

  // Only the original writer knows how long the recording should have been. Mark the file
  // itself so that even a read-only journal directory cannot make it eligible for recovery.
  private static let incomplete = "com.yatyat.incomplete"

  func setAsideIncompleteSound(_ id: UUID) throws {
    let file = try url(id, .sound)
    guard setxattr(file.path, Self.incomplete, nil, 0, 0, 0) == 0 else { throw Errno(rawValue: errno) }
  }

  private func isIncomplete(_ id: UUID) -> Bool {
    guard let file = try? url(id, .sound) else { return false }
    return getxattr(file.path, Self.incomplete, nil, 0, 0, 0) >= 0
  }

  /// Nobody has read the sound yet, and the operator has not discarded it.
  public func needsText(_ id: UUID) -> Bool { !exists(id, .text) && !exists(id, .done) && !isIncomplete(id) }

  /// False if another process was first. Its text stays, or is finished already.
  @discardableResult
  public func store(_ text: String, for id: UUID) throws -> Bool {
    let (draft, place) = try (url(UUID(), .draft), url(id, .text))
    defer { try? FileManager.default.removeItem(at: draft) }
    try JSONEncoder().encode(Text(text: text, date: dates(id, .sound).created)).write(to: draft)
    // The text must appear in one step: the sound beside it counts as read from then on, and is deleted.
    let isFirst = renamex_np(draft.path, place.path, UInt32(RENAME_EXCL)) == 0
    guard isFirst || errno == EEXIST else { throw Errno(rawValue: errno) }
    let incomplete = isIncomplete(id)
    if !incomplete || exists(id, .done) { remove(id, .sound) }
    guard isFirst else { return false }
    if exists(id, .done) || incomplete {
      remove(id, .text)  // the process woke up after another had finished or detected a truncated file
      return false
    }
    return true
  }

  /// True for one caller only, who may insert the text without asking the operator. Never true once it is finished.
  public func claim(_ id: UUID) -> Bool {
    // First the claim, then the look at the mark. The other way round, the text could be finished in between.
    let isFirst = (try? Data().write(to: url(id, .claim), options: .withoutOverwriting)) != nil
    return isFirst && !exists(id, .done)
  }

  /// Inserted or discarded. The mark stays, because a frozen process can still come back with sound or a text.
  public func finish(_ id: UUID) {
    try? Data().write(to: url(id, .done))
    for kind in [Kind.sound, .typing, .text] { remove(id, kind) }  // the words can be private
  }

  /// Texts that are stored and not finished, oldest first.
  public func waiting() -> [Entry] {
    // First the marks, then the texts. `cleanUp` deletes them the other way round, perhaps at this moment.
    dictations(with: .text).filter { !exists($0, .done) && !isIncomplete($0) }.compactMap { id in
      guard let text: Text = content(id, .text) else { return nil }
      return Entry(id: id, text: text.text, date: text.date, isClaimed: exists(id, .claim), typing: content(id, .typing))
    }
    .sorted { $0.date < $1.date }
  }

  /// Sound without a text that nobody has touched for 10 s, oldest first. Its process was ended or is frozen.
  public func leftOver(now: Date = .now) -> [UUID] {
    dictations(with: .sound)
      .filter { needsText($0) && dates($0, .sound).touched < now - 10 }
      .sorted { dates($0, .sound).created < dates($1, .sound).created }
  }

  /// Deletes what is older than seven days, and all but the newest 50 texts.
  public func cleanUp(now: Date = .now) {
    // Sound can remain beside a text if its process was ended, or was frozen and went on writing.
    let weekAgo = now - 7 * 86_400
    var old: [UUID] = []
    for id in dictations(with: .sound) {
      if exists(id, .done) {
        remove(id, .sound)
      } else if exists(id, .text), !isIncomplete(id) {
        remove(id, .sound)
      } else if isIncomplete(id), dates(id, .sound).created < weekAgo {
        old.append(id)
      }
    }
    // A text can come after its mark, from a process that was frozen. The mark stays and turns away the next one.
    for kind in [Kind.text, .typing, .claim] { for id in dictations(with: kind) where exists(id, .done) { remove(id, kind) } }
    let all = waiting()
    for text in all.dropLast(50) { remove(text.id, .text) }

    // Sound and texts count from the start of the dictation: every attempt to read sound renews its file.
    old += all.filter { $0.date < weekAgo }.map(\.id)
    old += leftOver(now: now).filter { dates($0, .sound).created < weekAgo }
    for kind in Kind.allCases { old += dictations(with: kind).filter { dates($0, kind).touched < weekAgo } }
    // The sound goes first and the mark last, so that nothing finished comes back if this process ends in between.
    for id in old { for kind in Kind.allCases { remove(id, kind) } }
  }

  // MARK: Files

  private func content<Content: Decodable>(_ id: UUID, _ kind: Kind) -> Content? {
    (try? Data(contentsOf: url(id, kind))).flatMap { try? JSONDecoder().decode(Content.self, from: $0) }
  }

  /// The keyboard asks every two seconds, and there can be hundreds of marks.
  private func dictations(with kind: Kind) -> [UUID] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder().path)) ?? []
    return names.compactMap { $0.hasSuffix(".\(kind.rawValue)") ? UUID(uuidString: String($0.prefix(36))) : nil }
  }

  /// A file that is gone counts as new: another process has just dealt with it.
  private func dates(_ id: UUID, _ kind: Kind) -> (created: Date, touched: Date) {
    let values = try? url(id, kind).resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
    return (values?.creationDate ?? .now, values?.contentModificationDate ?? .distantFuture)
  }

  private func folder() throws -> URL {
    try opened.withLock { opened in
      let folder = try opened ?? shared.folder("journal")
      opened = folder
      return folder
    }
  }

  private func url(_ id: UUID, _ kind: Kind) throws -> URL { try folder().appending(path: "\(id.uuidString).\(kind.rawValue)") }
  private func exists(_ id: UUID, _ kind: Kind) -> Bool {
    (try? url(id, kind)).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
  }
  private func remove(_ id: UUID, _ kind: Kind) { try? FileManager.default.removeItem(at: url(id, kind)) }
}
