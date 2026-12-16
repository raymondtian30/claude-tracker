import Foundation

/// Run on a private snapshot. Only the scanner's fields may replace live
/// state, since settings, alerts and account responses can change meanwhile.
public struct UsageScan {
    private static let fields = [
        "file_offsets", "daily", "grand_total", "claude_limit_hits", "claude_recent", "sources",
        "daily_backfilled", "limits_backfilled", "efforts_backfilled", "hourly_backfilled",
    ]
    private let snapshot: JSONObject
    public let errors: [String]
    public let detected: [String]
    public let view: Tools.View

    public init(state: JSONObject, paths: [String: URL] = Tools.defaultPaths) {
        var next = state
        var failures = [String]()
        func attempt(_ name: String, _ work: () throws -> Void) {
            do { try work() } catch { failures.append("Couldn't \(name): \(error)") }
        }
        // Backfills must use the previous offsets, before scanning new lines.
        attempt("backfill daily totals") { try TokenMath.backfillDaily(&next) }
        attempt("backfill limits") { try TokenMath.backfillLimits(&next) }
        attempt("backfill efforts") { try TokenMath.backfillEfforts(&next) }
        attempt("backfill hourly totals") { try TokenMath.backfillTodayHours(&next) }
        let found = Tools.detectTools(paths: paths)
        let tools = Providers.toolsToScan(next, detected: found)
        attempt("scan") { try Tools.scanTools(&next, enabled: tools, paths: paths) }
        snapshot = next
        errors = failures
        detected = found
        view = AppState.currentView(next, detected: found)
    }

    /// Retry with a fresh snapshot if the tracked tools changed while reading.
    public func apply(to state: inout JSONObject) -> Bool {
        guard AppState.strings(state["enabled_tools"]) == AppState.strings(snapshot["enabled_tools"]),
              AppState.strings(state["enabled_providers"]) == AppState.strings(snapshot["enabled_providers"])
        else { return false }
        for key in Self.fields { state[key] = snapshot[key] }
        return true
    }

    public func matchesSelection(_ state: JSONObject) -> Bool {
        state.string("selected_tool") == snapshot.string("selected_tool")
    }
}
