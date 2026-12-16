/// Hands out one level for every thirtieth of a second, as the effects expect it. The sound comes in larger blocks.
public struct LevelQueue {
  private var waiting: [Double] = []
  private var last = 0.0

  public init() {}

  public mutating func add(_ levels: [Double]) { waiting = (waiting + levels).suffix(4) }

  /// Those that are due. If more than one could wait, a single late picture would make all later ones late, too.
  public mutating func take(at time: Double) -> [Double] {
    var due: [Double] = []
    while waiting.count > 1 || !waiting.isEmpty && time - last > 1 / 30 - 0.001 {
      due.append(waiting.removeFirst())
      last = time
    }
    return due
  }
}
