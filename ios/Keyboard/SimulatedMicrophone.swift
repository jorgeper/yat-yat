import Foundation
import YatCore

extension WebMicrophone {
  /// The page that records. In the simulator, the sound file `test/speech` in the shared folder takes the place of the
  /// microphone, so that a test can speak.
  static func page(in folder: SharedFolder) -> String {
    #if DEBUG && targetEnvironment(simulator)
      if let file = try? folder.folder("test").appending(path: "speech"), let speech = try? Data(contentsOf: file) {
        return source + """
          <script>
          // Not on navigator.mediaDevices: WebKit makes that object anew after a while.
          MediaDevices.prototype.getUserMedia = async () => {
            const context = new AudioContext(), microphone = context.createMediaStreamDestination()
            const play = (buffer, loop) => {
              const source = context.createBufferSource()
              Object.assign(source, {buffer, loop})
              source.connect(microphone)
              source.start()
            }
            await context.resume()
            const room = context.createBuffer(1, context.sampleRate, context.sampleRate)  // never quite silent
            room.getChannelData(0).forEach((_, i, values) => values[i] = (Math.random() - 0.5) / 2000)
            play(room, true)
            const speech = Uint8Array.from(atob('\(speech.base64EncodedString())'), letter => letter.charCodeAt(0))
            play(await context.decodeAudioData(speech.buffer), false)
            return microphone.stream
          }
          </script>
          """
      }
    #endif
    return source
  }
}
