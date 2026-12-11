import Foundation
import Synchronization

/// Cooperative cancellation checked between directory batches and read chunks.
public final class CancellationFlag: Sendable {
    private let flag = Atomic<Bool>(false)

    public init() {}

    public func cancel() { flag.store(true, ordering: .relaxed) }
    public var isCancelled: Bool { flag.load(ordering: .relaxed) }
}

/// Lets background analysis pause between work units without holding a thread hostage
/// to a busy loop.
public final class PauseGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var paused = false

    public init() {}

    public var isPaused: Bool {
        condition.lock()
        defer { condition.unlock() }
        return paused
    }

    public func setPaused(_ value: Bool) {
        condition.lock()
        paused = value
        condition.broadcast()
        condition.unlock()
    }

    /// Blocks while paused. Returns early when `cancel` is set. Background analysis also slows
    /// down while the Mac is hot or in Low Power Mode, and waits while it is critically hot.
    public func waitIfPaused(cancel: CancellationFlag) {
        condition.lock()
        while paused && !cancel.isCancelled {
            _ = condition.wait(until: Date().addingTimeInterval(0.25))
        }
        condition.unlock()
        switch SystemLoad.current {
        case .normal:
            break
        case .reduced:
            Thread.sleep(forTimeInterval: SystemLoad.reducedDelay)
        case .critical:
            while SystemLoad.current == .critical && !cancel.isCancelled && !isPaused {
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }
}

/// How hard background analysis may work right now, from the thermal state and Low Power Mode.
public enum SystemLoad: Sendable, Equatable {
    case normal
    /// Hot (serious thermal state) or Low Power Mode: work continues with a pause between files.
    case reduced
    /// Critically hot: background analysis waits.
    case critical

    /// Pause after each analyzed file while reduced.
    public static let reducedDelay: TimeInterval = 0.04

    public static var current: SystemLoad {
        let info = ProcessInfo.processInfo
        switch info.thermalState {
        case .critical: return .critical
        case .serious: return .reduced
        default: return info.isLowPowerModeEnabled ? .reduced : .normal
        }
    }

    public var explanation: String? {
        switch self {
        case .normal: nil
        case .reduced: String(localized: "Working more slowly to keep your Mac cool and save power.")
        case .critical: String(localized: "Paused while your Mac is very hot. It continues when it cools down.")
        }
    }
}

/// Limits progress events to a fixed rate so the UI is not flooded.
public final class Throttle: Sendable {
    private let interval: UInt64
    private let last = Mutex<UInt64>(0)

    public init(perSecond: Int) {
        interval = 1_000_000_000 / UInt64(max(1, perSecond))
    }

    public func shouldFire() -> Bool {
        let now = DispatchTime.now().uptimeNanoseconds
        return last.withLock { last in
            guard now &- last >= interval else { return false }
            last = now
            return true
        }
    }
}

/// Runs blocking filesystem work on a dedicated queue instead of the cooperative pool.
public enum BlockingWork {
    public static func run<T: Sendable>(on queue: DispatchQueue, _ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }
}
