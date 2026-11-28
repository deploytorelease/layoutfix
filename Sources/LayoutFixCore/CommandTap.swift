public struct CommandTap {
    public enum Side: Hashable {
        case left, right
    }

    private var candidate: (side: Side, startedAt: Double)?

    public init() {}

    public mutating func pressed(_ side: Side, at time: Double, alone: Bool) {
        guard alone, candidate == nil else {
            cancel()
            return
        }
        candidate = (side, time)
    }

    public mutating func released(_ side: Side, at time: Double, alone: Bool) -> Side? {
        defer { cancel() }
        guard let candidate, alone, side == candidate.side,
              (0...0.30).contains(time - candidate.startedAt) else { return nil }
        return side
    }

    public mutating func cancel() { candidate = nil }
}
