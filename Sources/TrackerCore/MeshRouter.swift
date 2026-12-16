import Foundation

/// A subset of Claude Code and Codex, never another contributor to All AIs.
enum MeshRouter {
    static let key = "mesh_router"

    static func scan(_ sources: inout JSONObject, claude: JSONObject, enabled: [String],
                     paths: [String: URL], logs: [String: [URL]]) throws {
        guard enabled.contains("claude_code") || enabled.contains("codex") else { return }
        var mesh = sources.object(key) ?? [:]
        // Desktop sessions on the default account write ordinary CLI logs.
        // Only use events for attribution. Usage snapshots can be cumulative.
        var ids = Set(AppState.strings(mesh["ids"]))
        var offsets = mesh.object("events") ?? [:]
        if let events = paths["mesh_events"] {
            for path in TokenMath.jsonlFiles(in: events) {
                let file = URL(fileURLWithPath: path)
                guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                      let stat = SourceFile.Stat(path) else { continue }
                ids.insert(id.uuidString.lowercased())
                let saved = offsets.int(path) ?? 0
                if saved == stat.size { continue }
                let start = saved > stat.size ? 0 : saved
                let bytes = try TokenMath.forEachCompleteLine(path, from: start, upTo: stat.size) { line in
                    guard line.range(of: Data("\"sessionStarted\"".utf8)) != nil,
                          let native = JSON.parseObject(line)?.object("kind")?.object("sessionStarted")?.string("nativeId"),
                          let uuid = UUID(uuidString: native) else { return }
                    ids.insert(uuid.uuidString.lowercased())
                }
                offsets[path] = start + bytes
            }
        }
        guard !ids.isEmpty || !logs.isEmpty || !mesh.isEmpty else { return }
        mesh["ids"] = ids.sorted()
        mesh["events"] = offsets
        func matches(_ path: String, tool: String) -> Bool {
            if logs[tool]?.contains(where: { path.hasPrefix($0.path + "/") }) == true { return true }
            let file = URL(fileURLWithPath: path).deletingPathExtension()
            if tool == "codex" { return ids.contains(String(file.lastPathComponent.suffix(36)).lowercased()) }
            // Claude subagents live beneath the parent session UUID.
            return file.pathComponents.contains { ids.contains($0.lowercased()) }
        }
        if enabled.contains("claude_code") {
            // Backfill existing installations up to the main scanner's last complete line.
            var daily = mesh.object("daily") ?? [:]
            var read = mesh.object("file_offsets") ?? [:]
            let files = claude.object("file_offsets") ?? [:]
            for path in files.keys where matches(path, tool: "claude_code") {
                let start = read.int(path) ?? 0
                guard let end = files.int(path), end > start else { continue }
                let (_, offset) = try TokenMath.sumUsageSince(path, offset: start, stopAt: end) { entry in
                    UsageStats.recordEntry(&daily, entry)
                }
                read[path] = offset
            }
            mesh["daily"] = daily
            mesh["file_offsets"] = read
        }
        if enabled.contains("codex") {
            let files = sources.object("codex")?.object("files") ?? [:]
            var selected = Set(AppState.strings(mesh["codex_files"]))
            selected.formUnion(files.keys.filter { matches($0, tool: "codex") })
            mesh["codex_files"] = selected.sorted()
        }
        sources[key] = mesh
    }

    static func view(_ state: JSONObject) -> Tools.View {
        let sources = state.object("sources") ?? [:]
        let mesh = sources.object(key) ?? [:]
        let enabled = AppState.strings(state["enabled_tools"])
        var subset = JSONObject()
        if enabled.contains("claude_code") {
            let daily = mesh.object("daily") ?? [:]
            subset["daily"] = daily
            subset["grand_total"] = SourceFile.total(daily)
        }
        if enabled.contains("codex") {
            let files = sources.object("codex")?.object("files") ?? [:]
            let paths = Set(AppState.strings(mesh["codex_files"]))
            subset["sources"] = ["codex": ["files": files.filter { paths.contains($0.key) }]]
        }
        var view = Tools.combinedView(subset, enabled: enabled.filter { ["claude_code", "codex"].contains($0) })
        view.key = key
        view.name = "Mesh Router"
        return view
    }
}
