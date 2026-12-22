import Foundation
import Testing
@testable import TrackerCore

private func entry(_ tokens: Int) -> JSONObject {
    ["type": "assistant", "timestamp": "2026-07-29T12:00:00.000Z",
     "message": ["model": "claude-sonnet", "usage": ["input_tokens": tokens]] as JSONObject]
}

// MARK: - Claude logs with nothing new

@Test func refreshGrandTotalDoesNotOpenALogWithNothingNew() throws {
    let tmp = TempDir()
    let projects = tmp.url("projects")
    let log = tmp.mkdir("projects/p").appendingPathComponent("a.jsonl")
    writeJSONL(log, [entry(10)])
    var state: JSONObject = ["grand_total": 0, "file_offsets": JSONObject()]
    try TokenMath.refreshGrandTotal(&state, projectsDir: projects)
    #expect(state.int("grand_total") == 10)

    // Unreadable now: opening it would throw.
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: log.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: log.path) }
    try TokenMath.refreshGrandTotal(&state, projectsDir: projects)
    #expect(state.int("grand_total") == 10)
    #expect(state.object("file_offsets")?.int(log.path) == fileSize(log))
}

@Test func refreshGrandTotalStillReadsAppendedLines() throws {
    let tmp = TempDir()
    let projects = tmp.url("projects")
    let log = tmp.mkdir("projects/p").appendingPathComponent("a.jsonl")
    writeJSONL(log, [entry(10)])
    var state: JSONObject = ["grand_total": 0, "file_offsets": JSONObject()]
    try TokenMath.refreshGrandTotal(&state, projectsDir: projects)
    try TokenMath.refreshGrandTotal(&state, projectsDir: projects)
    appendJSONL(log, [entry(5)])
    try TokenMath.refreshGrandTotal(&state, projectsDir: projects)
    #expect(state.int("grand_total") == 15)
}

@Test func jsonlSizesComeOnlyFromRegularFiles() throws {
    let tmp = TempDir()
    let dir = tmp.mkdir("projects/p")
    let log = dir.appendingPathComponent("a.jsonl")
    writeJSONL(log, [entry(10)])
    let link = dir.appendingPathComponent("b.jsonl")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: log)
    let sizes = TokenMath.jsonlFileSizes(in: tmp.url("projects"))
    #expect(sizes.count == 2)
    #expect(sizes[tmp.url("projects").path + "/p/a.jsonl"] == .some(fileSize(log)))
    #expect(sizes[tmp.url("projects").path + "/p/b.jsonl"] == .some(nil))
}

// MARK: - Scans that change nothing

@Test func aScanThatFindsNothingNewReportsNoChange() {
    let tmp = TempDir()
    let paths = ["claude_code": tmp.url("projects")]
    let log = tmp.url("projects/a.jsonl")
    writeText(log, jsonLine(entry(12)))
    var state: JSONObject = ["enabled_tools": ["claude_code"], "selected_tool": "claude_code"]
    let first = UsageScan(state: state, paths: paths)
    #expect(first.changed)
    #expect(first.apply(to: &state))

    let second = UsageScan(state: state, paths: paths)
    #expect(!second.changed)
    let before = state
    #expect(second.apply(to: &state))
    #expect(jsonEqual(state, before))

    appendJSONL(log, [entry(3)])
    let third = UsageScan(state: state, paths: paths)
    #expect(third.changed)
    #expect(third.apply(to: &state))
    #expect(state.int("grand_total") == 15)
}

@Test func sameTreatsEqualJSONAsEqual() {
    #expect(UsageScan.same(nil, nil))
    #expect(!UsageScan.same(nil, 1))
    #expect(UsageScan.same(1, 1.0))
    #expect(UsageScan.same(["a": [1, 2]] as JSONObject, ["a": [1, 2]] as JSONObject))
    #expect(!UsageScan.same(["a": [1, 2]] as JSONObject, ["a": [1, 3]] as JSONObject))
}

// MARK: - Writing state.json

private final class Writes: @unchecked Sendable {
    private let lock = NSLock()
    private var all = [Data]()
    func add(_ data: Data) { lock.lock(); all.append(data); lock.unlock() }
    var list: [Data] { lock.lock(); defer { lock.unlock() }; return all }
}

@Test func stateWriterSkipsBytesAlreadyWritten() {
    let writes = Writes()
    let writer = StateWriter(url: URL(fileURLWithPath: "/unused"), queue: DispatchQueue(label: "t"),
                             write: { data, _ in writes.add(data) }, report: { _ in })
    writer.save(["a": 1, "b": ["x": 1, "y": 2]])
    writer.flush()
    writer.save(["b": ["y": 2, "x": 1], "a": 1])  // same content
    writer.flush()
    #expect(writes.list.count == 1)
    writer.save(["a": 2])
    writer.flush()
    #expect(writes.list.count == 2)
    #expect(jsonEqual(JSON.parse(writes.list[1]), ["a": 2]))
}

@Test func stateWriterWritesOnlyTheNewestOfQueuedSnapshots() {
    let writes = Writes()
    let queue = DispatchQueue(label: "t")
    let writer = StateWriter(url: URL(fileURLWithPath: "/unused"), queue: queue,
                             write: { data, _ in writes.add(data) }, report: { _ in })
    queue.suspend()
    writer.save(["n": 1])
    writer.save(["n": 2])
    writer.save(["n": 3])
    queue.resume()
    writer.flush()
    #expect(writes.list.count == 1)
    #expect(jsonEqual(JSON.parse(writes.list[0]), ["n": 3]))
}

@Test func stateWriterReportsFailedWrites() {
    let reports = Writes()
    struct Failure: Error {}
    let writer = StateWriter(url: URL(fileURLWithPath: "/unused"), queue: DispatchQueue(label: "t"),
                             write: { _, _ in throw Failure() }, report: { reports.add(Data($0.utf8)) })
    writer.save(["a": 1])
    writer.flush()
    writer.save(["a": 1])  // not written last time, so tried again
    writer.flush()
    #expect(reports.list.count == 2)
}

@Test func stateWriterWritesARealFile() throws {
    let tmp = TempDir()
    let url = tmp.url("state.json")
    let writer = StateWriter(url: url, queue: DispatchQueue(label: "t"), report: { _ in })
    writer.save(["grand_total": 5])
    writer.flush()
    #expect(try TokenMath.loadState(url).int("grand_total") == 5)
}

// MARK: - Pacing

@Test func scansSpreadOutOnlyUnderMemoryPressure() {
    #expect(ScanPacing.scanDue(sinceLast: 15, interval: 15, pressured: false))
    #expect(!ScanPacing.scanDue(sinceLast: 15, interval: 15, pressured: true))
    #expect(ScanPacing.scanDue(sinceLast: 120, interval: 15, pressured: true))
    // A long interval setting is kept.
    #expect(!ScanPacing.scanDue(sinceLast: 200, interval: 300, pressured: true))
    #expect(ScanPacing.scanDue(sinceLast: .infinity, interval: 15, pressured: true))
}

@Test func subscriptionsReadLessOftenUnderPressure() {
    #expect(ScanPacing.subscriptionsDue(sinceLast: 5, pressured: false))
    #expect(!ScanPacing.subscriptionsDue(sinceLast: 5, pressured: true))
    #expect(ScanPacing.subscriptionsDue(sinceLast: 60, pressured: true))
}

@Test func scanSavesWaitForTheMinute() {
    #expect(ScanPacing.scanSaveDelay(sinceLastSave: .infinity) == 0)
    #expect(ScanPacing.scanSaveDelay(sinceLastSave: 60) == 0)
    #expect(ScanPacing.scanSaveDelay(sinceLastSave: 45) == 15)
}
