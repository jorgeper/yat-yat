import Foundation
import Testing

@testable import YatCore

struct HistoryTests {
  private let place = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let keyboard, app: History

  init() {
    (keyboard, app) = (History(SharedFolder(url: place)), History(SharedFolder(url: place)))
    Settings(SharedFolder(url: place)).keepsHistory = true
  }

  private func entry(_ number: Int) -> History.Entry {
    History.Entry(id: UUID(), text: "text \(number)", date: Date(timeIntervalSince1970: Double(number)), model: "ultra")
  }

  @Test func theNewestTwentyStay() {
    #expect(app.entries().isEmpty)
    for number in 1...25 { keyboard.add(entry(number)) }
    #expect(app.entries().map(\.text) == (6...25).reversed().map { "text \($0)" })
    #expect(app.entries().first?.model == "ultra")
  }

  @Test func offMeansThatNothingIsKept() {
    Settings(SharedFolder(url: place)).keepsHistory = false
    keyboard.add(entry(1))
    #expect(app.entries().isEmpty)
  }

  /// Every app can have a keyboard of its own, and two can finish at the same moment.
  @Test func twoKeyboardsDoNotWriteOverEachOther() {
    let keyboards = [keyboard, History(SharedFolder(url: place))]
    DispatchQueue.concurrentPerform(iterations: 20) { keyboards[$0 % 2].add(entry($0)) }
    #expect(app.entries().count == 20)
  }

  @Test func whatIsDeletedIsGone() throws {
    let entries = (1...3).map(entry)
    entries.forEach(keyboard.add)
    app.remove(entries[1].id)
    #expect(app.entries().map(\.text) == ["text 3", "text 1"])
    app.clear()
    #expect(app.entries().isEmpty)
    keyboard.add(entries[0])
    #expect(app.entries() == [entries[0]], "the folder is there again")
  }

  @Test func aBrokenFileHidesOnlyItself() throws {
    keyboard.add(entry(1))
    try Data("no entry".utf8).write(to: place.appending(path: "history/\(UUID()).json"))
    #expect(app.entries().map(\.text) == ["text 1"])
  }
}
