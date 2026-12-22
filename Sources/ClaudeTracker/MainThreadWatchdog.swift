import Foundation

/// Notes in the log (~/Library/Logs/ClaudeTracker/agent.err.log) when the
/// main thread was too busy to answer for a while, the way a slow opening of
/// the panel feels. A background timer sends the main thread a ping once a
/// second; a ping answered late means everything on the main thread (clicks
/// included) waited that long.
final class MainThreadWatchdog: @unchecked Sendable {
    /// Waits shorter than this aren't noted.
    static let threshold = 1.0

    private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    private let lock = NSLock()
    private var sentAt: Double?
    private let report: @Sendable (String) -> Void

    init(report: @escaping @Sendable (String) -> Void) {
        self.report = report
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in self?.ping() }
        timer.resume()
    }

    private func ping() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let waiting = sentAt != nil
        if !waiting { sentAt = now }
        lock.unlock()
        guard !waiting else { return }  // the last ping is still waiting
        DispatchQueue.main.async { [weak self] in self?.answered() }
    }

    private func answered() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let sent = sentAt
        sentAt = nil
        lock.unlock()
        guard let sent, now - sent >= Self.threshold else { return }
        report(String(format: "Main thread was busy for %.1f s", now - sent))
    }
}
