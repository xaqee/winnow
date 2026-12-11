import CoreServices
import Domain
import Foundation

/// Watches folders with FSEvents and reports which of them changed. Events are a hint that a
/// location should be read again, never an inventory of what changed and never a reason to
/// clean anything. Dropped events, history gaps and root changes are reported as "everything".
public final class ChangeMonitor: @unchecked Sendable {
    public struct Batch: Sendable {
        /// Changed directories or files, as FSEvents reported them.
        public let paths: [String]
        /// FSEvents could not say exactly what changed; every watched location should be read again.
        public let mustRescanEverything: Bool
        /// Replay of changes made while the app was not running has finished.
        public let historyDone: Bool
        public let lastEventID: UInt64
    }

    private let paths: [String]
    private let since: UInt64?
    private let latency: TimeInterval
    private let handler: @Sendable (Batch) -> Void
    private let queue = DispatchQueue(label: "clearspace.changes", qos: .utility)
    private let lock = NSLock()
    private var stream: FSEventStreamRef?
    /// The stream's `info`. FSEvents retains it for as long as the stream can call back, and it
    /// refers to the monitor weakly, so a callback already running never reaches a freed monitor.
    private lazy var callbackTarget = CallbackTarget(self)

    private final class CallbackTarget {
        weak var monitor: ChangeMonitor?
        init(_ monitor: ChangeMonitor) { self.monitor = monitor }
    }

    /// - Parameter since: resume after this event ID (changes made while the app was closed are
    ///   replayed first); nil watches from now.
    public init(paths: [String], since: UInt64?, latency: TimeInterval = 3, handler: @escaping @Sendable (Batch) -> Void) {
        self.paths = paths
        self.since = since
        self.latency = latency
        self.handler = handler
    }

    deinit { stop() }

    /// The newest event ID on this Mac. Saved with a scan so changes after it can be replayed later.
    public static var currentEventID: UInt64 { FSEventsGetCurrentEventId() }

    /// The FSEvents history identifier of the volume holding `path`. When it differs from the one
    /// saved with a scan, the saved event IDs no longer mean anything for that volume.
    public static func volumeUUID(forPath path: String) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0, let uuid = FSEventsCopyUUIDForDevice(info.st_dev) else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    @discardableResult
    public func start() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard stream == nil, !paths.isEmpty else { return stream != nil }
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(callbackTarget).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<CallbackTarget>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<CallbackTarget>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        let start = since.map { FSEventStreamEventId($0) } ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow)
        guard let created = FSEventStreamCreate(nil, Self.callback, &context, paths as CFArray, start, latency, flags) else { return false }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        return true
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private static let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, eventIDs in
        guard let info, let monitor = Unmanaged<CallbackTarget>.fromOpaque(info).takeUnretainedValue().monitor else { return }
        let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
        var changed: [String] = []
        var everything = false
        var historyDone = false
        var last: UInt64 = 0
        let rescan = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
            | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped | kFSEventStreamEventFlagRootChanged
            | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount)
        for index in 0..<count {
            let flags = eventFlags[index]
            last = max(last, eventIDs[index])
            if flags & UInt32(kFSEventStreamEventFlagHistoryDone) != 0 {
                historyDone = true
                continue
            }
            if flags & rescan != 0 { everything = true }
            if index < paths.count { changed.append(paths[index]) }
        }
        monitor.handler(Batch(paths: changed, mustRescanEverything: everything, historyDone: historyDone, lastEventID: last))
    }
}
