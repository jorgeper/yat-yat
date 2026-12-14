import Foundation
import Testing
@testable import YatCore

struct PreparedModelsTests {
  private let caches = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let folder: URL
  private let whole = "24B91034/8F2C/8F2C.bundle", abandoned = "24B91034/51AA/51AA.tmp.1000001_4560396608.bundle"
  private var running: String { "24B91034/77D0/77D0.tmp.\(getpid())_1.bundle" }

  init() {
    folder = PreparedModels.folder(in: caches)
  }

  @Test func onlyOneVersionCanUseThem() throws {
    try prepare(whole)
    PreparedModels.cleanUp(folder, for: "27.2, 1")
    #expect(try files().isEmpty, "they are from a time without a note")
    try prepare(whole)
    PreparedModels.cleanUp(folder, for: "27.2, 1")
    #expect(try files() == [whole], "iOS would take a minute to prepare them again")
    PreparedModels.cleanUp(folder, for: "27.2, 2")
    #expect(try files().isEmpty)
  }

  /// iOS ended the keyboard in the middle of it. Another keyboard can be at work on its own at the same time.
  @Test func whatWasNeverFinishedGoes() throws {
    PreparedModels.cleanUp(folder, for: "1")
    try prepare(whole, abandoned, running)
    PreparedModels.cleanUp(folder, for: "1")
    #expect(try files() == [running, whole])
  }

  @Test func theFirstOneOfANewInstallationStays() throws {
    PreparedModels.cleanUp(folder, for: "1")
    try prepare(whole)
    PreparedModels.cleanUp(folder, for: "1")
    #expect(try files() == [whole])
  }

  /// Otherwise each start of the keyboard would delete them again.
  @Test func withoutANoteNothingGoes() throws {
    try prepare(whole)
    let home = folder.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: home.appending(path: "yatyat.version"), withIntermediateDirectories: true)
    PreparedModels.cleanUp(folder, for: "1")
    #expect(try files() == [whole])
  }

  private func prepare(_ names: String...) throws {
    for name in names {
      let bundle = folder.appending(path: name)
      try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
      try Data([0]).write(to: bundle.appending(path: "weights"))
    }
  }

  private func files() throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".bundle") }.sorted()
  }
}
