#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Byte limits per uncompressed archive member (or raw FB2), and for the entire archive directory.
public struct ReadingLimits: Sendable, Equatable {
    public var maximumEntries: Int
    public var maximumResourceBytes: Int
    public var maximumTotalBytes: Int

    public init(maximumEntries: Int = .max, maximumResourceBytes: Int = .max, maximumTotalBytes: Int = .max) {
        self.maximumEntries = maximumEntries
        self.maximumResourceBytes = maximumResourceBytes
        self.maximumTotalBytes = maximumTotalBytes
    }

    public enum Failure: Error, Equatable {
        case entryCount
        case resourceSize
        case totalSize
    }

    package func check(_ size: UInt64) throws {
        guard size <= UInt64(clamping: maximumResourceBytes) else { throw Failure.resourceSize }
        guard size <= UInt64(clamping: maximumTotalBytes) else { throw Failure.totalSize }
    }

    package func checkDirectory<S: Sequence>(_ sizes: S) throws where S.Element == UInt64 {
        var remaining = UInt64(clamping: maximumTotalBytes)
        for (index, size) in sizes.enumerated() {
            guard index < maximumEntries else { throw Failure.entryCount }
            try check(size)
            guard size <= remaining else { throw Failure.totalSize }
            remaining -= size
        }
    }
}

/// A byte-bounded, per-publication least-recently-used cache. Loading never holds the cache lock.
package final class ResourceCache: Sendable {
    private struct State: Sendable {
        var values: [[UInt8]: (bytes: Data, used: UInt64)] = [:]
        var cost = 0
        var clock: UInt64 = 0
        var hits = 0
    }

    private let state = AdaptiveLock(State())
    private let capacity: Int

    package init(capacity: Int) { self.capacity = max(0, capacity) }
    package var bytes: Int { state.withLock { $0.cost } }
    package var hits: Int { state.withLock { $0.hits } }
    package func clear() { state.withLock { $0 = State() } }

    package func read(_ id: String, load: () throws -> Data) rethrows -> Data {
        guard capacity > 0 else { return try load() }
        let key = Array(id.utf8)
        if let value = state.withLock({ state -> Data? in
            guard let value = state.values[key] else { return nil }
            state.clock &+= 1
            state.values[key]?.used = state.clock
            state.hits &+= 1
            return value.bytes
        }) {
            return value
        }
        let bytes = try load()
        guard !bytes.isEmpty, bytes.count <= capacity else { return bytes }
        state.withLock { state in
            guard state.values[key] == nil else { return }
            while state.cost > capacity - bytes.count,
                let oldest = state.values.min(by: { $0.value.used < $1.value.used })
            {
                state.values.removeValue(forKey: oldest.key)
                state.cost -= oldest.value.bytes.count
            }
            state.clock &+= 1
            state.values[key] = (bytes, state.clock)
            state.cost += bytes.count
        }
        return bytes
    }
}
