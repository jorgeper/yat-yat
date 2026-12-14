import UIKit

/// Columns that move with the voice, as on a mixing desk. In silence they are a row of dots.
///
/// Every column is one bar, or a pile of cells that stand still while the light moves over them.
final class SoundBars: UIView {
  /// How loud it is, from 0 to 1 as a person hears it.
  var level = 0.0
  var isMoving = false { didSet { link.isEnabled = isMoving || height > 0.01 } }
  var theme = Theme.standard { didSet { setNeedsLayout() } }

  /// The level of a quiet room, and the one at which the columns are as high as they get.
  private static let quiet = 0.35, loud = 0.85
  private static let glyphs = Array("ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789")

  private var columns: [[CALayer]] = []
  /// Follows the level without jumps.
  private var height = 0.0
  private var flash: (cell: CALayer, since: TimeInterval)?
  /// Left to itself, it only watches: after one picture that looks like the last, everything would stand still until
  /// something else on the screen changes.
  private lazy var link = {
    let link = UIUpdateLink(view: self) { [weak self] _, info in self?.move(to: info.modelTime) }
    link.requiresContinuousUpdates = true
    return link
  }()

  private var cell: CGSize {
    switch theme.style {
    case .bars: CGSize(width: 3, height: bounds.height)
    case .segments: CGSize(width: 6, height: 3)
    case .glyphs: CGSize(width: 9, height: 9)
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let cell = cell, gap = CGSize(width: theme.style == .glyphs ? 1 : 3, height: theme.style == .glyphs ? 0 : 2)
    let count = max(1, min(41, Int((bounds.width + gap.width) / (cell.width + gap.width)) / 2 * 2 - 1))
    let rows = max(1, Int((bounds.height + gap.height) / (cell.height + gap.height)))
    func place(_ number: Int, of count: Int) -> Double { Double(number) - Double(count - 1) / 2 }  // 0 in the middle

    columns.joined().forEach { $0.removeFromSuperlayer() }
    columns = (0..<count).map { column in
      (0..<rows).map { row in
        let outwards = theme.style == .bars ? place(column, of: count) / Double(count) : place(row, of: rows) / Double(rows)
        let color = theme.sound[Int(abs(outwards) * 2 * Double(theme.sound.count))].resolvedColor(with: traitCollection)
        let layer = CALayer()
        layer.bounds.size = cell
        layer.position = CGPoint(
          x: bounds.midX + place(column, of: count) * (cell.width + gap.width),
          y: bounds.midY + place(row, of: rows) * (cell.height + gap.height))
        if theme.style == .glyphs {
          layer.contents = glyph(color)
          layer.setValue(color, forKey: "color")
        } else {
          layer.backgroundColor = color.cgColor
          layer.cornerRadius = theme.style == .bars ? cell.width / 2 : 1
        }
        self.layer.addSublayer(layer)
        return layer
      }
    }
    move(to: 0)
  }

  private func move(to time: TimeInterval) {
    let loudness = isMoving ? min(1, max(0, (level - Self.quiet) / (Self.loud - Self.quiet))) : 0
    height += (loudness - height) * (loudness > height ? 0.3 : 0.12)  // up quickly, down slowly
    if !isMoving, height < 0.01 { (height, link.isEnabled) = (0, false) }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (number, column) in columns.enumerated() {
      let place = 2 * Double(number) / Double(max(1, columns.count - 1)) - 1  // from -1 to 1
      let arch = 1 - 0.75 * place * place
      let wave = 0.55 + 0.27 * sin(time * 7 + Double(number) * 1.1) + 0.18 * sin(time * 11 - Double(number) * 2.3)
      let part = height * arch * wave
      if theme.style == .bars {
        column[0].bounds.size.height = 3 + (bounds.height - 3) * part
      } else {
        for (row, cell) in column.enumerated() {
          let fromMiddle = abs(2 * Double(row) + 1 - Double(column.count))  // in half rows
          cell.opacity = Float(min(1, max(0.2, (part * Double(column.count) - fromMiddle) / 2 + 1)))
        }
      }
    }
    if theme.style == .glyphs, abs(time - (flash?.since ?? 0)) > 0.07, let cell = columns.randomElement()?.randomElement() {
      if let last = flash?.cell { last.contents = (last.value(forKey: "color") as? UIColor).flatMap(glyph) }
      cell.contents = glyph(theme.flash)
      flash = (cell, time)
    }
    CATransaction.commit()
  }

  /// Mirrored as in the film, so that nobody tries to read it.
  private func glyph(_ color: UIColor) -> CGImage? {
    let size = cell, text = String(Self.glyphs.randomElement()!)
    return UIGraphicsImageRenderer(size: size).image { context in
      context.cgContext.translateBy(x: size.width, y: 0)
      context.cgContext.scaleBy(x: -1, y: 1)
      let font = UIFont.monospacedSystemFont(ofSize: size.height, weight: .semibold)
      let drawn = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]), space = drawn.size()
      drawn.draw(at: CGPoint(x: (size.width - space.width) / 2, y: (size.height - space.height) / 2))
    }.cgImage
  }
}
