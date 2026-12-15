import SwiftUI

extension View {
  /// Each text field in here begins with our own keyboard, whichever one was used last. So nobody has to look for it
  /// behind the globe.
  func beginsWithOwnKeyboard() -> some View { modifier(OwnKeyboard()) }
}

private struct OwnKeyboard: ViewModifier {
  private final class Memory { var hasBegun = false }
  @State private var memory = Memory()

  func body(content: Content) -> some View {
    let center = NotificationCenter.default
    content
      // SwiftUI makes a text view of a field that can have several lines.
      .onReceive(center.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in memory.hasBegun = true }
      .onReceive(center.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in memory.hasBegun = true }
      .onReceive(center.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
        // Only once for each field. After that, the globe leads to the other keyboards, as everywhere.
        if memory.hasBegun { Self.show() }
        memory.hasBegun = false
      }
  }

  /// Not documented, and before this moment iOS goes back to the keyboard that was used last. Without it, somebody has to
  /// tap the globe, and the screens say so.
  private static func show() {
    let active = NSSelectorFromString("activeInstance"), change = NSSelectorFromString("setInputMode:")
    guard UserDefaults.standard.stringArray(forKey: "AppleKeyboards")?.contains(Bundle.main.keyboard) == true,
      let type = NSClassFromString("UIKeyboardImpl") as? NSObject.Type, type.responds(to: active),
      let keyboard = type.perform(active)?.takeUnretainedValue() as? NSObject, keyboard.responds(to: change)
    else { return }
    keyboard.perform(change, with: Bundle.main.keyboard)
  }
}
