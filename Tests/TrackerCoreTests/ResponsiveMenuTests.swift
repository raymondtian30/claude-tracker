import Foundation
import Testing
@testable import TrackerCore

@Test func scanPreservesConcurrentEditsAndRejectsChangedTools() {
    let tmp = TempDir()
    let paths = ["claude_code": tmp.url("projects")]
    writeText(tmp.url("projects/a.jsonl"), jsonLine([
        "type": "assistant", "timestamp": "2026-07-29T12:00:00.000Z",
        "message": ["model": "claude-sonnet", "usage": ["input_tokens": 12]],
    ]))
    var state: JSONObject = ["enabled_tools": ["claude_code"], "selected_tool": "claude_code"]
    let result = UsageScan(state: state, paths: paths)
    #expect(result.errors.isEmpty)
    #expect(result.view.grandTotal == 12)
    state["currency"] = "EUR"
    state["selected_tool"] = "all"
    state["claude_usage"] = ["new": true]
    #expect(!result.matchesSelection(state))
    #expect(result.apply(to: &state))
    #expect(state.string("currency") == "EUR")
    #expect(state.object("claude_usage")?.bool("new") == true)
    #expect(state.string("selected_tool") == "all")
    let second = UsageScan(state: state, paths: paths)
    #expect(second.view.grandTotal == 12)
    state["enabled_tools"] = ["codex"]
    #expect(!second.apply(to: &state))
}

@Test func modelPinFollowsProviderModeAndTrackingView() {
    var daily = JSONObject()
    let today = Day(2026, 7, 29)
    for (day, model, tokens) in [(today, "gpt-6.2-sol", 5), (Day(2026, 7, 28), "gpt-6.2-sol", 7),
                                 (today, "mistralai/mistral-large", 20)] {
        UsageStats.addUsage(&daily, day: day, model: model, project: "p", parts: ["input": tokens])
    }
    var view = Tools.View(key: "all", name: "All AIs", daily: daily, grandTotal: 32, error: nil)
    var state: JSONObject = ["menu_bar_models": ["all": "gpt-6.2-sol"]]
    #expect(MenuBarModel.choices(view) == ["gpt-6.2-sol", "mistralai/mistral-large"])
    let pinned = MenuBarModel.display(view, state: state, today: today)
    #expect(pinned.icon == "openai" && pinned.count == "12")
    state["title_mode"] = "today"
    #expect(MenuBarModel.display(view, state: state, today: today).count == "5")
    state["menu_bar_models"] = ["all": "mistralai/mistral-large"]
    state["title_mode"] = "icon"
    let icon = MenuBarModel.display(view, state: state, today: today)
    #expect(icon.icon == "mistral" && icon.count == nil)
    view.key = "codex"
    #expect(MenuBarModel.display(view, state: state, today: today).icon == "codex")
    #expect(AppAction.parse("menu_bar_model", .index(0)) == .menuBarModel(index: 0))
    #expect(AppAction.parse("menu_bar_model", .index(-1)) == nil)
}

@Test func hiddenTabEvictionPreservesVisibleView() {
    var cache = TabViewCache<Int>()
    _ = cache.view(for: "home") { 1 }
    _ = cache.view(for: "sessions") { 2 }
    cache.remove("sessions")
    #expect(cache.view(for: "home") { 3 } == 1)
    #expect(cache.view(for: "sessions") { 4 } == 4)
}
