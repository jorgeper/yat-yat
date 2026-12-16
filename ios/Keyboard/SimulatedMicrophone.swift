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
          let context, room, noise, sentence, voice, microphone
          const play = (buffer, loop) => {
            const source = context.createBufferSource()
            Object.assign(source, {buffer, loop})
            source.connect(microphone)
            source.start()
            return source
          }
          // The sentence begins with the dictation, however early the microphone was opened.
          const begin = startRecording
          startRecording = async (...recording) => {
            await begin(...recording)
            voice?.stop()
            if (microphone) voice = play(sentence, false)
          }
          // Not on navigator.mediaDevices: WebKit makes that object anew after a while.
          MediaDevices.prototype.getUserMedia = async () => {
            context ??= new AudioContext()
            await context.resume()
            if (!sentence) {
              const speech = Uint8Array.from(atob('\(speech.base64EncodedString())'), letter => letter.charCodeAt(0))
              sentence = await context.decodeAudioData(speech.buffer)
              room = context.createBuffer(1, context.sampleRate, context.sampleRate)  // never quite silent
              room.getChannelData(0).forEach((_, i, values) => values[i] = (Math.random() - 0.5) / 2000)
            }
            noise?.stop()
            microphone = context.createMediaStreamDestination()
            noise = play(room, true)
            return microphone.stream
          }
          </script>
          """
      }
    #endif
    return source
  }
}
