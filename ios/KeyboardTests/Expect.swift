import Testing

/// Something that holds only while a wait lasts, counted from `start`. A busy Mac can wake a test later than it asked.
/// Then the answer says nothing about the keys, and it does not count.
func expect(
  _ holds: @autoclosure () -> Bool, within wait: Duration, since start: ContinuousClock.Instant, _ comment: Comment? = nil,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  let answer = holds()
  if ContinuousClock.now - start < wait { #expect(answer, comment, sourceLocation: sourceLocation) }
}
