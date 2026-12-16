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
    #expect((values?.size, values?.layout) == (.system, .all))
    #expect((values?.effect, values?.model) == ("ribbon", "v3"))
    #expect(values?.keepsHistory == true)
    #expect(values?.mayUseMicrophone == false)
    #expect(values?.microphoneAnsweredAt == nil)
    #expect(values?.keepsMicrophoneReady == true)
  }

  @Test func theKeyboardReadsWhatTheAppWrote() {
    let answeredAt = Date(timeIntervalSinceReferenceDate: 787_000_000.5)
    app.change { ($0.mayUseMicrophone, $0.microphoneAnsweredAt) = (true, answeredAt) }
    app.model = "nano"
    app.size = .larger
    app.layout = .pages
    app.effect = "mesh"
    app.showsPreview = true
    app.keepsMicrophoneReady = false
    app.keepsHistory = false
    app.fillers = ["also"]
    app.collapsesRepeats = false
    app.dictionary = [Cleanup.Entry(heard: "yat yat", written: "Yat Yat")]
    var expected = Settings.Values()
    (expected.mayUseMicrophone, expected.model, expected.size, expected.effect) = (true, "nano", .larger, "mesh")
    (expected.microphoneAnsweredAt, expected.layout) = (answeredAt, .pages)
    (expected.showsPreview, expected.keepsHistory, expected.fillers, expected.collapsesRepeats) = (true, false, ["also"], false)
    expected.keepsMicrophoneReady = false
    expected.dictionary = [Cleanup.Entry(heard: "yat yat", written: "Yat Yat")]
    #expect(keyboard.read() == expected)
    #expect(keyboard.read()?.cleanup.clean("also the the yat yat") == "The the Yat Yat")
  }

  /// iOS answers a running keyboard as it did at the keyboard's start. The newer answer counts.
  @Test func theNewerAnswerAboutTheMicrophoneCounts() {
    let start = Date.now
    var values = Settings.Values()
    #expect(values.mayUseMicrophone(granted: true, since: start), "the app has not answered yet")
    #expect(!values.mayUseMicrophone(granted: false, since: start))

    (values.mayUseMicrophone, values.microphoneAnsweredAt) = (true, start + 1)
    #expect(values.mayUseMicrophone(granted: false, since: start), "an Allow in the app after the keyboard started")
    (values.mayUseMicrophone, values.microphoneAnsweredAt) = (false, start + 1)
    #expect(!values.mayUseMicrophone(granted: true, since: start))

    (values.mayUseMicrophone, values.microphoneAnsweredAt) = (true, start - 1)
    #expect(!values.mayUseMicrophone(granted: false, since: start), "taken away in the Settings app, after the app ran")
    #expect(values.mayUseMicrophone(granted: true, since: start))
  }

  /// As in settings.rs of Yat Yat. Its colors are left out, see `Look`, and our sizes have other names, because they follow iOS.
  @Test func theFileLooksLikeTheOneOfYatYat() throws {
    try write(#"""
      {"keep_history":false,"collapse_repeats":false,"live_transcription":true,"overlay_effect":"mesh",
      "overlay_theme":"clay","overlay_size":"larger","dictionary":[{"from":"jason","to":"JSON"}],"filler_words":["also"]}
      """#)
    var expected = Settings.Values()
    (expected.keepsHistory, expected.collapsesRepeats, expected.showsPreview) = (false, false, true)
    (expected.effect, expected.size) = ("mesh", .larger)
    (expected.dictionary, expected.fillers) = ([Cleanup.Entry(heard: "jason", written: "JSON")], ["also"])
    #expect(keyboard.read() == expected)
  }

  @Test func aValueThatMakesNoSenseLeavesTheOthersAlone() throws {
    try write(#"{"mayUseMicrophone":true,"overlay_size":"regular","layout":"gigantic","model":7,"live_transcription":"yes","overlay_effect":"mesh","filler_words":[1]}"#)
    var expected = Settings.Values()
    (expected.mayUseMicrophone, expected.effect) = (true, "mesh")
    #expect(keyboard.read() == expected)
    app.size = .larger
    expected.size = .larger
    #expect(keyboard.read() == expected, "the next change throws the others away")
    try write("no JSON")
    #expect(keyboard.read() == Settings.Values())
  }

  /// The keyboard then keeps the values that it has.
  @Test func saysWhenItCannotRead() throws {
    try Data().write(to: place)  // a file where the folder should be
    #expect(keyboard.read() == nil)
    #expect(keyboard.model == "v3")
    app.model = "v3"
    try FileManager.default.removeItem(at: place)
    #expect(keyboard.read() == Settings.Values())
  }
}
