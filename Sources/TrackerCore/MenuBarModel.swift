import Foundation

/// A model pin is scoped to the active Tracking view. It affects only the
/// menu bar, so the panel still shows the other models available to pick.
public enum MenuBarModel {
    public static func choices(_ view: Tools.View) -> [String] {
        var names = Set<String>()
        for value in view.daily.values {
            if let models = JSON.object(value)?.object("models") { names.formUnion(models.keys) }
        }
        return names.sorted()
    }

    public static func selection(_ state: JSONObject, view: Tools.View) -> String? {
        state.object("menu_bar_models")?.string(view.key)
    }

    public static func display(_ view: Tools.View, state: JSONObject, today: Day)
        -> (icon: String, count: String?, model: String?) {
        let mode = state.string("title_mode")
        guard let model = selection(state, view: view), choices(view).contains(model) else {
            return (view.key, AppState.menuBarCount(view, titleMode: mode, today: today), nil)
        }
        let entry = OpencodeSource.byokModels(state)[model]
        let listed = JSON.truthy(entry?["provider_ambiguous"]) ? nil : Providers.normalizeProvider(entry?.string("provider"))
        let provider = Providers.providerNames[view.key] != nil ? view.key :
            ((view.key == "opencode" ? listed : nil) ?? Providers.providerOf(model) ?? listed)
        let icon = provider ?? view.key
        if mode == "icon" { return (icon, nil, model) }
        let days = mode == "today" ? [today.iso] : Array(view.daily.keys)
        let total = days.reduce(0) { sum, day in
            let parts = view.daily.object(day)?.object("models")?.object(model) ?? [:]
            return sum + parts.values.compactMap(JSON.int).reduce(0, +)
        }
        return (icon, TokenMath.formatCount(total), model)
    }
}
