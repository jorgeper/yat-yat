# ISEmojiView in Yat Yat

This is version 1.0.0 of [ISEmojiView](https://github.com/isaced/ISEmojiView), commit 7feeb43, under the MIT license in
`LICENSE`. It lies here so that a build needs no network.

**Left out:** the examples and tests, `EmojiKeyboardView.swift` and `EmojiTextField.swift`, the second copy of the
pictures, and the lists of emoji for versions of iOS before 26.4.

**Changed:**

- The popup with the skin tones and the mark of the chosen category follow the dark look.
- The popup stays inside the view, because iOS cuts off whatever is above a keyboard. It measures the view for that, and
  not the screen.
- The number of rows follows from the height, so that the emoji also fit on an iPhone on its side.
- The list does not blur its edges, because that blurred the whole first row. For that, it needs iOS 26, and it names the
  same version as Yat Yat.
