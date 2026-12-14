protocol StateLock<State>: Sendable {
    associatedtype State

    func withLock<Result>(
        _ operation: (inout State) throws -> Result
    ) rethrows -> Result
}
