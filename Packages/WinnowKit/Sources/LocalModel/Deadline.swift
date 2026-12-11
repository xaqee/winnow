import Foundation
import Synchronization

/// Bounds how long a model request may take.
enum Deadline {
    /// Returns `operation`'s result, or `nil` once `timeout` passes or the calling task is
    /// cancelled. When the deadline wins the operation is cancelled, and the caller never
    /// waits for an operation that ignores cancellation.
    static func run<T: Sendable>(within timeout: Duration, _ operation: @escaping @Sendable () async -> T?) async -> T? {
        let race = Race<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                race.start(continuation, timeout: timeout, operation: operation)
            }
        } onCancel: {
            race.finish(nil)
        }
    }
}

/// Resumes the continuation exactly once, with whichever of the operation, the timer, or
/// cancellation finishes first, then cancels the others.
private final class Race<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T?, Never>?
        var tasks: [Task<Void, Never>] = []
        var finished = false
    }

    private let state = Mutex(State())

    func start(_ continuation: CheckedContinuation<T?, Never>, timeout: Duration,
               operation: @escaping @Sendable () async -> T?) {
        let cancelledEarly = state.withLock { state in
            if state.finished { return true }
            state.continuation = continuation
            return false
        }
        if cancelledEarly {
            continuation.resume(returning: nil)
            return
        }
        let work = Task { self.finish(await operation()) }
        let timer = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            self.finish(nil)
        }
        let alreadyFinished = state.withLock { state in
            if state.finished { return true }
            state.tasks = [work, timer]
            return false
        }
        if alreadyFinished {
            work.cancel()
            timer.cancel()
        }
    }

    func finish(_ value: T?) {
        let taken = state.withLock { state -> (CheckedContinuation<T?, Never>?, [Task<Void, Never>])? in
            guard !state.finished else { return nil }
            state.finished = true
            defer {
                state.continuation = nil
                state.tasks = []
            }
            return (state.continuation, state.tasks)
        }
        guard let (continuation, tasks) = taken else { return }
        for task in tasks { task.cancel() }
        continuation?.resume(returning: value)
    }
}
