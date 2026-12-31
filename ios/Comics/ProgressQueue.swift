import Foundation

// MARK: - Durable reading-progress queue
//
// The web reader (src/client/reader.js pushProgress) writes every
// progress save into localStorage 'pending' BEFORE posting it, and
// only clears it once the POST succeeds (or fails with a final
// 4xx). home.js syncPending replays whatever is left, oldest
// first, on the next load. Native saves used to fire the POST and
// forget it, so a save made offline was lost. This is the same
// outbox, kept in Application Support so it survives relaunches.

struct KHPendingProgress: Codable, Equatable {
    var at: Double            // ms since epoch, like the web's e.at
    var body: [String: KHJSONValue]
    var path: String { body["path"]?.string ?? "" }
    var seq: Int { body["seq"]?.int ?? 0 }
    var sid: String { body["sid"]?.string ?? "" }
    var page: Int { body["page"]?.int ?? 0 }
}

/// Minimal JSON value so a progress body round-trips through Codable.
enum KHJSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: KHJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let o = try? c.decode([String: KHJSONValue].self) { self = .object(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n):
            if n == n.rounded() && abs(n) < 1e15 { try c.encode(Int(n)) } else { try c.encode(n) }
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }

    static func from(_ any: Any) -> KHJSONValue {
        switch any {
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            return .number(n.doubleValue)
        case let s as String: return .string(s)
        case let d as [String: Any]: return .object(d.mapValues { from($0) })
        default: return .null
        }
    }

    var any: Any {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? Int(n) as Any : n as Any
        case .bool(let b): return b
        case .object(let o): return o.mapValues { $0.any }
        case .null: return NSNull()
        }
    }

    var string: String? { if case .string(let s) = self { return s }; return nil }
    var int: Int? { if case .number(let n) = self { return Int(n) }; return nil }
}

/// The web keeps one pending save per path: the newest replaces
/// the older one (setPending), and entries older than 7 days go.
func khProgressQueuePut(_ queue: [String: KHPendingProgress], body: [String: Any],
                        at: Double) -> [String: KHPendingProgress] {
    var out = khProgressQueuePruned(queue, now: at)
    guard let path = body["path"] as? String, !path.isEmpty else { return out }
    out[path] = KHPendingProgress(at: at, body: body.mapValues { KHJSONValue.from($0) })
    return out
}

func khProgressQueuePruned(_ queue: [String: KHPendingProgress], now: Double) -> [String: KHPendingProgress] {
    let cutoff = now - 7 * 86_400_000
    return queue.filter { $0.value.at > cutoff }
}

/// Oldest first, as syncPending replays them.
func khProgressQueueOrdered(_ queue: [String: KHPendingProgress]) -> [KHPendingProgress] {
    queue.values.sorted { $0.at != $1.at ? $0.at < $1.at : $0.path < $1.path }
}

/// clearPending: drop the entry only if it is still the save that
/// was sent (same seq), so a newer save made meanwhile stays.
func khProgressQueueClear(_ queue: [String: KHPendingProgress], path: String,
                          seq: Int?) -> [String: KHPendingProgress] {
    var out = queue
    if let e = out[path], seq == nil || e.seq <= (seq ?? 0) { out[path] = nil }
    return out
}

/// The web treats a 2xx, or a 4xx other than 403/408/429, as
/// settled; anything else (offline, 5xx) stays queued.
func khProgressPostSettled(status: Int?) -> Bool {
    guard let s = status else { return false }
    if (200..<300).contains(s) { return true }
    return s >= 400 && s < 500 && s != 403 && s != 408 && s != 429
}

/// Conflict rule when a queued save is replayed later: the web's
/// latest-wins rule (src/client/reader.js). If the server copy is as
/// new as or newer than the queued save, the server copy stays;
/// otherwise the queued save is sent.
func khQueuedProgressShouldSend(queuedPage: Int, queuedAt: Double,
                               serverPage: Int?, serverFinished: Bool,
                               serverUpdatedAt: Double?) -> Bool {
    guard serverPage != nil, let serverUpdatedAt else { return true }
    return queuedAt > serverUpdatedAt
}

/// Remove a replayed entry only if the queue still holds exactly
/// that entry. Sequence numbers restart with each app run, so
/// compare the whole save.
func khProgressQueueRemoveExact(_ queue: [String: KHPendingProgress],
                                entry: KHPendingProgress) -> [String: KHPendingProgress] {
    var out = queue
    if out[entry.path] == entry { out[entry.path] = nil }
    return out
}

/// File-backed store for the queue.
final class KHProgressQueueStore {
    static let shared = KHProgressQueueStore()
    private let lock = NSLock()
    private var cache: [String: KHPendingProgress]?

    private var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("kh-progress-pending.json")
    }

    func load() -> [String: KHPendingProgress] {
        lock.lock(); defer { lock.unlock() }
        if let cache { return cache }
        let q = (try? Data(contentsOf: url)).flatMap {
            try? JSONDecoder().decode([String: KHPendingProgress].self, from: $0)
        } ?? [:]
        cache = q
        return q
    }

    func update(_ f: (inout [String: KHPendingProgress]) -> Void) {
        _ = load()
        lock.lock()
        defer { lock.unlock() }
        var q = cache ?? [:]
        f(&q)
        cache = q
        if let data = try? JSONEncoder().encode(q) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
