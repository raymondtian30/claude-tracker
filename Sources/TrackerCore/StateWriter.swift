import Foundation

/// Writes state.json off the main thread. Of several snapshots saved while a
/// write waits, only the newest is written, and never when the file already
/// holds the same bytes: most scans change nothing, and rewriting the file
/// every time came to gigabytes a day.
public final class StateWriter: @unchecked Sendable {
    private let url: URL
    private let queue: DispatchQueue
    private let writeData: (Data, URL) throws -> Void
    private let report: (String) -> Void
    private let lock = NSLock()
    /// The newest snapshot not yet written (under `lock`).
    private var pending: JSONObject?
    /// The bytes last written (on `queue` only).
    private var written: Data?

    public init(url: URL, queue: DispatchQueue,
                write: @escaping (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) },
                report: @escaping (String) -> Void) {
        self.url = url
        self.queue = queue
        self.writeData = write
        self.report = report
    }

    public func save(_ state: JSONObject) {
        lock.lock()
        let queued = pending != nil
        pending = state
        lock.unlock()
        guard !queued else { return }  // the write already queued takes this one
        queue.async { self.writePending() }
    }

    /// Waits for queued writes.
    public func flush() {
        queue.sync {}
    }

    private func writePending() {
        autoreleasepool {
            lock.lock()
            let snapshot = pending
            pending = nil
            lock.unlock()
            guard let snapshot else { return }
            do {
                let data = try JSON.encode(snapshot, sortedKeys: true)
                guard data != written else { return }
                try writeData(data, url)
                written = data
            } catch {
                report("Couldn't save \(url.path): \(error)")
            }
        }
    }
}
