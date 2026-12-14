import Foundation
import Testing

@testable import YatCore

struct SettingsTests {
  private let place = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let app, keyboard: Settings

  init() { (app, keyboard) = (Settings(SharedFolder(url: place)), Settings(SharedFolder(url: place))) }

  private func write(_ json: String) throws {
    let folder = try SharedFolder(url: place).folder("settings")
    try Data(json.utf8).write(to: folder.appending(path: "settings.json"))
  }

  @Test func startAsInYatYat() {
    let values = keyboard.read()
    #expect(values == Settings.Values())
    #expect(values?.showsPreview == false)
    #expect(values?.size == .regular)
    #expect((values?.effect, values?.model) == ("ribbon", "ultra"))
    #expect(values?.keepsHistory == false, "texts are private")
    #expect(values?.mayUseMicrophone == false)
    #expect(values?.keepsMicrophoneReady == true)
  }

  @Test func theKeyboardReadsWhatTheAppWrote() {
    app.mayUseMicrophone = true
    app.model = "nano"
    app.theme = "matrix"
    app.size = .large
    app.effect = "mesh"
    app.showsPreview = true
    app.keepsMicrophoneReady = false
    app.keepsHistory = true
    app.fillers = ["also"]
    app.collapsesRepeats = false
    app.dictionary = [Cleanup.Entry(heard: "yat yat", written: "Yat Yat")]
    var expected = Settings.Values()
    (expected.mayUseMicrophone, expected.model, expected.size, expected.effect) = (true, "nano", .large, "mesh")
    (expected.showsPreview, expected.keepsHistory, expected.fillers, expected.collapsesRepeats) = (true, true, ["also"], false)
    (expected.keepsMicrophoneReady, expected.theme) = (false, "matrix")
    expected.dictionary = [Cleanup.Entry(heard: "yat yat", written: "Yat Yat")]
    #expect(keyboard.read() == expected)
    #expect(keyboard.read()?.cleanup.clean("also the the yat yat") == "The the Yat Yat")
  }

  /// As in settings.rs of Yat Yat. Its colors are left out, see `Look`.
  @Test func theFileLooksLikeTheOneOfYatYat() throws {
    try write(#"""
      {"keep_history":true,"collapse_repeats":false,"live_transcription":true,"overlay_effect":"mesh",
      "overlay_theme":"clay","overlay_size":"large","dictionary":[{"from":"jason","to":"JSON"}],"filler_words":["also"]}
      """#)
    var expected = Settings.Values()
    (expected.keepsHistory, expected.collapsesRepeats, expected.showsPreview) = (true, false, true)
    (expected.effect, expected.size) = ("mesh", .large)
    (expected.dictionary, expected.fillers) = ([Cleanup.Entry(heard: "jason", written: "JSON")], ["also"])
    #expect(keyboard.read() == expected)
  }

  @Test func aValueThatMakesNoSenseLeavesTheOthersAlone() throws {
    try write(#"{"mayUseMicrophone":true,"overlay_size":"gigantic","model":7,"live_transcription":"yes","overlay_effect":"mesh","filler_words":[1]}"#)
    var expected = Settings.Values()
    (expected.mayUseMicrophone, expected.effect) = (true, "mesh")
    #expect(keyboard.read() == expected)
    app.size = .large
    expected.size = .large
    #expect(keyboard.read() == expected, "the next change throws the others away")
    try write("no JSON")
    #expect(keyboard.read() == Settings.Values())
  }

  /// In the first moments, iOS can deny Full Access that is on. The keyboard then keeps the values that it has.
  @Test func saysWhenItCannotRead() throws {
    try Data().write(to: place)  // a file where the folder should be
    #expect(keyboard.read() == nil)
    #expect(keyboard.model == "ultra")
    app.model = "v3"
    try FileManager.default.removeItem(at: place)
    #expect(keyboard.read() == Settings.Values())
  }
}
