import Foundation
import Testing
@testable import YatCore

struct SupportTests {
  private let folder = SharedFolder(url: .temporaryDirectory.appending(path: UUID().uuidString))

  @Test func eventsAreLinesOfJSONInTheOrderTheyHappened() throws {
    let events = Events(process: "keyboard", in: folder)
    events.log("first", ["ms": 12, "device": "iPhone\nMicrophone", "ok": true])
    events.log("second")
    events.flush()

    let text = try String(contentsOf: folder.url.appending(path: "events/keyboard.jsonl"), encoding: .utf8)
    let lines = try text.split(separator: "\n").map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    #expect(lines.map { $0?["event"] as? String } == ["first", "second"])
    #expect(lines[0]?["ms"] as? Int == 12)
    #expect(lines[0]?["device"] as? String == "iPhone\nMicrophone")
    #expect(lines[0]?["ok"] as? Bool == true)
    let time = try #require(lines[0]?["time"] as? String)
    #expect(try abs(Date(time, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)).timeIntervalSinceNow) < 5)
  }

  @Test func twoProcessesDoNotWriteOverEachOther() throws {
    let writers = [Events(process: "keyboard", in: folder), Events(process: "keyboard", in: folder)]
    DispatchQueue.concurrentPerform(iterations: 2) { writer in
      for number in 0..<500 { writers[writer].log("\(writer)", ["number": .number(Double(number))]) }
      writers[writer].flush()
    }
    let text = try String(contentsOf: folder.url.appending(path: "events/keyboard.jsonl"), encoding: .utf8)
    let lines = text.split(separator: "\n")
    #expect(lines.count == 1000)
    #expect(lines.allSatisfy { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) != nil })
  }

  @Test func aLargeEventFileStartsAgainAndKeepsTheOldOne() throws {
    let file = try folder.folder("events").appending(path: "keyboard.jsonl")
    try Data(repeating: 65, count: 600_000).write(to: file)
    let events = Events(process: "keyboard", in: folder)
    events.log("new")
    events.flush()
    #expect(try Data(contentsOf: file).count < 200)
    #expect(try Data(contentsOf: folder.folder("events").appending(path: "keyboard.old.jsonl")).count == 600_000)
  }

  @Test func nothingIsWrittenWithoutASharedFolder() {
    Events(process: "keyboard", in: nil).log("lost")
    let settings = Settings(nil)
    settings.mayUseMicrophone = true
    #expect(!settings.mayUseMicrophone)
  }

  @Test func theKeyboardReadsWhatTheAppWrote() {
    #expect(!Settings(folder).mayUseMicrophone)
    Settings(folder).mayUseMicrophone = true
    #expect(Settings(folder).mayUseMicrophone)
  }

  @Test func foldersStayOutOfBackups() throws {
    let values = try folder.folder("events").resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)
  }

  @Test func memoryOfThisProcessIsPlausible() {
    let memory = Memory.now()
    #expect(memory.used > 1 && memory.used < 4000)
    #expect(memory.peak >= memory.used)
    #expect(memory.limit == nil, "a Mac has no limit")
  }
}
