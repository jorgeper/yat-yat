import Foundation
import Testing
@testable import YatCore

struct JournalTests {
  private let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
  /// Two processes that see the same files.
  private let keyboard: Journal
  private let app: Journal
  private let day = 86_400.0

  init() {
    keyboard = Journal(SharedFolder(url: url))
    app = Journal(SharedFolder(url: url))
  }

  // MARK: Sound

  @Test func anotherProcessHearsWhatWasSpoken() throws {
    let id = UUID()
    try keyboard.append([0, 0.25], to: id)
    try keyboard.append([1, -1, 1.5, -1.5], to: id)
    #expect(try app.sound(of: id, count: 100) == [0, 8_192 / 32_767, 1, -1, 1, -1])
    #expect(try app.sound(of: id, from: 1, count: 2) == [8_192 / 32_767, 1])
    #expect(try app.sound(of: id, from: 5, count: 2) == [-1])
    #expect(try app.sound(of: id, from: 6, count: 2).isEmpty)
    let littleEndian: [UInt8] = [0, 0, 0, 0x20, 0xFF, 0x7F, 0x01, 0x80, 0xFF, 0x7F, 0x01, 0x80]
    #expect(try Data(contentsOf: file(id, "pcm")) == Data(littleEndian))
  }

  @Test func withoutSoundThereIsNoFile() throws {
    try keyboard.append([], to: UUID())
    #expect(app.leftOver(now: .now + 60).isEmpty)
  }

  @Test func soundThatEndsInTheMiddleOfASampleIsReadable() throws {
    let id = try dictate()
    let whole = try app.sound(of: id, count: 100)
    try (Data(contentsOf: file(id, "pcm")) + [7]).write(to: file(id, "pcm"))
    #expect(try app.sound(of: id, count: 100) == whole)
  }

  @Test func soundIsLeftOverWhenNobodyHasTouchedItForTenSeconds() throws {
    let id = try dictate()
    let touched = Date.now - 60
    try setDate(.modificationDate, of: file(id, "pcm"), to: touched)
    #expect(app.leftOver(now: touched + 9.9).isEmpty)
    #expect(app.leftOver(now: touched + 10.1) == [id])
    keyboard.renew(id)
    #expect(app.leftOver().isEmpty, "its process waits for the model")
  }

  @Test func leftOverSoundComesInTheOrderInWhichItWasSpoken() throws {
    // The last write says nothing: here, what was spoken first is written last.
    let ids = try (0..<9).map { try dictate(startedAt: .now - Double($0) * 60) }
    #expect(app.leftOver(now: .now + 11) == ids.reversed())
  }

  // MARK: Text

  @Test func aTextWaitsAndItsSoundIsGone() throws {
    let start = Date.now - 3600
    let id = try dictate(startedAt: start)
    #expect(app.waiting().isEmpty)
    try keyboard.store("Grüße, „Amélie“ 👋\n", for: id)
    let entry = try #require(app.waiting().first)
    #expect(entry.id == id)
    #expect(entry.text == "Grüße, „Amélie“ 👋\n")
    #expect(abs(entry.date.timeIntervalSince(start)) < 0.001, "the start of the dictation, not the end")
    #expect(!entry.isClaimed)
    #expect(try !exists(id, "pcm"))
  }

  @Test func knownIncompleteSoundCannotReturnFromAFrozenReader() throws {
    let id = try dictate()
    try keyboard.setAsideIncompleteSound(id)
    #expect(!app.needsText(id))
    #expect(try !app.store("only the beginning", for: id))
    #expect(app.waiting().isEmpty)

    // Another process stopped between publishing the JSON and checking the sound file.
    let other = UUID()
    try app.store("only the beginning", for: other)
    try FileManager.default.moveItem(at: file(other, "json"), to: file(id, "json"))
    #expect(app.waiting().isEmpty)
    app.cleanUp()
    #expect(try exists(id, "pcm"))
    #expect(app.waiting().isEmpty)
    #expect(app.leftOver(now: .now + 60).isEmpty)
    app.cleanUp(now: .now + 8 * day)
    #expect(try files().isEmpty)
  }

  @Test func anEmptyTextIsAText() throws {
    let id = try dictate()
    try keyboard.store("", for: id)
    #expect(app.waiting().map(\.text) == [""])
    #expect(app.leftOver(now: .now + 60).isEmpty)
  }

  @Test func textsWaitInTheOrderInWhichTheyWereSpoken() throws {
    let first = try dictate(startedAt: .now - 120)
    let second = try dictate(startedAt: .now - 60)
    try keyboard.store("second", for: second)
    try app.store("first", for: first)
    #expect(app.waiting().map(\.text) == ["first", "second"])
  }

  @Test func theFirstTextStays() async throws {
    for _ in 0..<50 {
      let id = try dictate()
      #expect(await winners { (try? keyboard.store("\($0)", for: id)) != nil }.count == 8)
      let text = try #require(app.waiting().last?.text)
      try app.store("late", for: id)
      #expect(app.waiting().last?.text == text)
    }
    #expect(try files().count == 50, "a late text leaves nothing behind")
  }

  #if os(macOS)  // on an iPhone, a test cannot start a process
    /// Others count the sound as read as soon as they see a text, so a text must not be seen half written.
    @Test(arguments: [true, false])
    func aTextThatIsNotWrittenToTheEndLeavesItsSound(isEnded: Bool) async throws {
      let id = try dictate()
      let exit: ExitTest.Condition = isEnded ? .signal(SIGXFSZ) : .success
      await #expect(processExitsWith: exit) { [url = url as URL, id = id as UUID, isEnded] in
        let journal = Journal(SharedFolder(url: url))
        // From here on, no file can get longer than ten bytes. The system ends a process that tries, in the middle of
        // writing. If the process ignores that, it gets an error, as on a full disk.
        var limit = rlimit(rlim_cur: 10, rlim_max: 10)
        setrlimit(RLIMIT_FSIZE, &limit)
        if !isEnded { signal(SIGXFSZ, SIG_IGN) }
        #expect(throws: (any Error).self) { try journal.store("longer than ten bytes", for: id) }
      }
      #expect(app.waiting().isEmpty)
      #expect(app.leftOver(now: .now + 60) == [id])
      try app.store("text", for: id)
      #expect(app.waiting().map(\.text) == ["text"])
      app.cleanUp(now: .now + 8 * day)
      #expect(try files().isEmpty, "nor does half a text stay")
    }

    /// The phone is full for a moment, and the operator goes on speaking.
    @Test func soundThatDoesNotFitLeavesNoHalfSample() async throws {
      let id = UUID()
      await #expect(processExitsWith: .success) { [url = url as URL, id = id as UUID] in
        let journal = Journal(SharedFolder(url: url))
        signal(SIGXFSZ, SIG_IGN)
        try journal.append([0.1, 0.2], to: id)
        var limit = rlimit(rlim_cur: 7, rlim_max: rlim_t(Int64.max))  // bytes, so a sample and a half have room
        setrlimit(RLIMIT_FSIZE, &limit)
        #expect(throws: (any Error).self) { try journal.append([0.3, 0.4], to: id) }
        limit.rlim_cur = limit.rlim_max
        setrlimit(RLIMIT_FSIZE, &limit)
        try journal.append([0.5], to: id)
      }
      let sound = try app.sound(of: id, count: 100)
      #expect(sound.map { ($0 * 10).rounded() } == [1, 2, 5])
    }

    /// Until then the sound is all that is left of the words.
    @Test func soundStaysUntilItsTextIsInPlace() throws {
      let id = try dictate()
      // Now the text can be written but not renamed, while the sound could still be deleted.
      try chmod("+a", "everyone allow delete", file(id, "pcm").path)
      try chmod("+a", "everyone deny delete_child", folder.path)
      defer { try? chmod("-N", folder.path) }
      #expect(throws: (any Error).self) { try keyboard.store("text", for: id) }
      #expect(app.leftOver(now: .now + 60) == [id])
    }

    private func chmod(_ arguments: String...) throws {
      try Process.run(URL(filePath: "/bin/chmod"), arguments: arguments).waitUntilExit()
    }
  #endif

  // MARK: Insertion

  @Test func oneProcessMayInsert() async throws {
    for _ in 0..<50 {
      let id = try dictate()
      try keyboard.store("text", for: id)
      #expect(await winners { _ in keyboard.claim(id) }.count == 1)
    }
  }

  @Test func aTextThatWasJustDiscardedIsNotInserted() async throws {
    for _ in 0..<100 {
      let id = UUID()
      async let mayInsert = keyboard.claim(id)
      app.finish(id)
      // Both happen at the same moment. A yes is right only if the claim came first.
      if await mayInsert { #expect(try created(id, "claimed") <= created(id, "done")) }
    }
  }

  @Test func anInsertionThatWasNeverConfirmedIsOfferedAgain() throws {
    let id = try dictate()
    try keyboard.store("text", for: id)
    #expect(keyboard.claim(id))
    #expect(app.waiting().map(\.isClaimed) == [true])
    app.finish(id)
    #expect(app.waiting().isEmpty)
  }

  @Test(arguments: [true, false])
  func aFinishedDictationNeverComesBack(hasText: Bool) throws {
    let id = try dictate()
    if hasText { try app.store("text", for: id) }
    app.finish(id)
    #expect(app.waiting().isEmpty)
    #expect(try !exists(id, "pcm"))

    // The keyboard was frozen all the time, and goes on now.
    try keyboard.append([0.3], to: id)
    #expect(app.leftOver(now: .now + 60).isEmpty)
    app.cleanUp()
    #expect(try !exists(id, "pcm"))
    try keyboard.store("late", for: id)
    #expect(!keyboard.claim(id))
    #expect(app.waiting().isEmpty)

    // The mark is now older than the late text.
    try setDate(.modificationDate, of: file(id, "done"), to: .now - 8 * day)
    app.cleanUp()
    #expect(app.waiting().isEmpty)
  }

  /// The words can be private, and nobody needs them any more.
  @Test func onlyTheMarkOfAFinishedTextStays() throws {
    let id = try dictate(), mark = ["\(id.uuidString).done"]
    keyboard.note(Typing(), of: id)
    try keyboard.store("Good morning.", for: id)
    keyboard.finish(id)
    #expect(try files() == mark)
    app.note(Typing(), of: id)  // from a process that was frozen
    #expect(try files() == mark)
    try app.append([0.1], to: id)
    #expect(try !app.store("Good morning.", for: id), "then the history would keep what the operator has deleted there")
    #expect(try files() == mark)
    try Data().write(to: file(id, "typing"))  // frozen between its look at the mark and its note
    #expect(!app.claim(id))
    app.cleanUp()
    #expect(try files() == mark)
    #expect(!app.claim(id))
  }

  /// iOS has ended the keyboard, and the next process goes on in the text field with the note.
  @Test func theNoteOfATextThatWaitsStays() throws {
    let id = try dictate()
    var typing = Typing()
    for _ in 1...2 { _ = typing.guess("Good morning", in: .init(before: "Dear Anna, ", after: "")) }
    #expect(typing != Typing())
    keyboard.note(typing, of: id)
    try keyboard.store("Good morning.", for: id)
    app.cleanUp()
    #expect(app.waiting().first?.typing == typing)
  }

  // MARK: Cleaning up

  @Test func nothingStaysLongerThanSevenDays() throws {
    let leftOver = try dictate()
    let (waiting, inserted, discarded) = try (dictate(), dictate(), dictate())
    try keyboard.store("waiting", for: waiting)
    _ = keyboard.claim(waiting)
    try keyboard.store("inserted", for: inserted)
    keyboard.finish(inserted)
    keyboard.finish(discarded)

    app.cleanUp(now: .now + 6.9 * day)
    #expect(app.leftOver(now: .now + 60) == [leftOver])
    #expect(app.waiting().map(\.id) == [waiting])
    app.cleanUp(now: .now + 7.1 * day)
    #expect(try files().isEmpty)
  }

  @Test func theSevenDaysBeginWithTheDictation() throws {
    let start = Date.now - 6.9 * day
    let (text, sound) = try (dictate(startedAt: start), dictate(startedAt: start))
    try app.store("read six days later", for: text)
    let partial = try dictate(startedAt: start)
    keyboard.renew(partial)
    try keyboard.setAsideIncompleteSound(partial)
    keyboard.renew(sound)  // somebody has just tried to read it, in vain
    app.cleanUp()
    #expect(app.waiting().map(\.id) == [text])
    #expect(app.leftOver(now: .now + 60) == [sound])
    app.cleanUp(now: start + 7.1 * day)
    #expect(try files().isEmpty)
  }

  @Test func fiftyTextsStayAndFinishedOnesGoFirst() throws {
    let ids = (0..<53).map { _ in UUID() }
    for (number, id) in ids.enumerated() { try keyboard.store("\(number)", for: id) }
    keyboard.finish(ids[0])
    keyboard.finish(ids[52])
    // Three are too many: the two finished ones, however new, and then the one that waits longest.
    app.cleanUp()
    #expect(app.waiting().map(\.text) == (2..<52).map { "\($0)" })
    #expect(try files().count { $0.hasSuffix(".json") } == 50)
    try keyboard.store("from a frozen process", for: ids[0])
    #expect(app.waiting().count == 50, "a finished dictation stays finished")
  }

  @Test func aRunningDictationIsNotCleanedUp() throws {
    // Its start is wrong, as after a change of the clock. What counts is that somebody still writes.
    let now = Date.now
    let id = try dictate(startedAt: now - 30 * day)
    let draft = UUID()  // a text that is being written right now
    try Data("half a te".utf8).write(to: file(draft, "draft"))
    app.cleanUp(now: now)
    #expect(try app.sound(of: id, count: 100).count == 2)
    #expect(try exists(draft, "draft"))
  }

  #if os(macOS)
    /// Another process can store a text and delete its sound while this one looks through the files.
    @Test func cleaningUpLeavesATextWhoseSoundHasJustGone() throws {
      let id = try dictate()
      try keyboard.store("text", for: id)
      // This sound is like one that is gone: it was listed, but nobody can tell how old it is.
      try keyboard.append([0.1], to: id)
      try chmod("+a", "everyone deny readattr", file(id, "pcm").path)
      defer { try? chmod("-N", file(id, "pcm").path) }
      app.cleanUp()
      #expect(app.waiting().map(\.text) == ["text"])
    }
  #endif

  @Test func soundBesideATextIsDeletedUnread() throws {
    let id = try dictate()
    try app.store("text", for: id)
    try keyboard.append([0.3], to: id)
    #expect(app.leftOver(now: .now + 60).isEmpty)
    app.cleanUp()
    #expect(try !exists(id, "pcm"))
    #expect(app.waiting().map(\.text) == ["text"])
  }

  @Test func cleaningUpDoesNotBringFinishedTextsBackForAMoment() async throws {
    for _ in 0..<10 {
      for number in 0..<50 {
        let id = UUID()
        keyboard.finish(id)
        try app.store("\(number)", for: id)  // from a process that was frozen
      }
      async let cleaned: Void = app.cleanUp(now: .now + 8 * day)
      for _ in 0..<1000 where try !files().isEmpty { #expect(keyboard.waiting().isEmpty) }
      await cleaned
    }
  }

  /// Whatever keeps the keyboard from its folder can pass.
  @Test func worksAsSoonAsTheFolderCanBeUsed() throws {
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let journal = Journal(SharedFolder(url: url))
    try Data().write(to: url)  // a file where the folder should be
    let id = UUID()
    #expect(throws: (any Error).self) { try journal.append([0.1], to: id) }
    #expect(throws: (any Error).self) { try journal.store("text", for: id) }
    #expect(!journal.claim(id))
    #expect(journal.waiting().isEmpty)
    try FileManager.default.removeItem(at: url)
    try journal.append([0.1], to: id)
    try journal.store("text", for: id)
    #expect(journal.waiting().map(\.text) == ["text"])
  }

  @Test func spokenWordsStayOutOfBackups() throws {
    try keyboard.append([0.1], to: UUID())
    #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
  }

  // MARK: Helpers

  private var folder: URL { url.appending(path: "journal") }

  private func dictate(startedAt start: Date = .now) throws -> UUID {
    let id = UUID()
    try keyboard.append([0.1, 0.2], to: id)
    try setDate(.creationDate, of: file(id, "pcm"), to: start)
    return id
  }

  /// Eight processes try the same at the same moment. Returns those that succeeded.
  private func winners(_ attempt: @escaping @Sendable (Int) -> Bool) async -> [Int] {
    await withTaskGroup(of: [Int].self) { group in
      for process in 0..<8 { group.addTask { attempt(process) ? [process] : [] } }
      return await group.reduce([], +)
    }
  }

  private func file(_ id: UUID, _ kind: String) -> URL { folder.appending(path: "\(id.uuidString).\(kind)") }

  private func exists(_ id: UUID, _ kind: String) throws -> Bool { try files().contains("\(id.uuidString).\(kind)") }

  private func created(_ id: UUID, _ kind: String) throws -> Date {
    try #require(file(id, kind).resourceValues(forKeys: [.creationDateKey]).creationDate)
  }

  private func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }

  private func setDate(_ key: FileAttributeKey, of file: URL, to date: Date) throws {
    try FileManager.default.setAttributes([key: date], ofItemAtPath: file.path)
  }
}
