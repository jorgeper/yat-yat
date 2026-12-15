import SwiftUI

extension Image {
  /// Yat Yat's icons are letters, drawn by whatever font of the Mac has them. iOS has the same fonts, but each letter has
  /// another size and place in its line. So this makes a picture of it, and all of them are equally large.
  @MainActor init(letter: String, font: String) {
    let outline = CTFontCreateWithName(font as CFString, 100, nil), units = Array(letter.utf16)
    var glyph = CGGlyph()
    CTFontGetGlyphsForCharacters(outline, units, &glyph, 1)
    let path = CTFontCreatePathForGlyph(outline, glyph, nil)!, box = path.boundingBoxOfPath, side = 22.0
    let picture = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { picture in
      let scale = side / max(box.width, box.height)
      picture.cgContext.translateBy(x: side / 2, y: side / 2)
      picture.cgContext.scaleBy(x: scale, y: -scale)
      picture.cgContext.translateBy(x: -box.midX, y: -box.midY)
      picture.cgContext.addPath(path)
      picture.cgContext.fillPath()
    }
    self.init(uiImage: picture.withRenderingMode(.alwaysTemplate))
  }
}
