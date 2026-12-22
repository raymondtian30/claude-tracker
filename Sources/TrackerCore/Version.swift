import Foundation

/// App name, version and credits.
///
/// The version follows Semantic Versioning (https://semver.org): MAJOR.MINOR.PATCH.
/// Bump MAJOR for changes that break existing installs or saved data, MINOR for
/// new features, PATCH for fixes. 2.0.0 marks the redesign on top of the
/// original 1.x app; 3.0.0 the rewrite in Swift; 3.1.0 limit names, Fable and new limits, effort levels; 3.2.0 effort switch, interactive chart, folder names, currency; 3.3.0 own data folder, fast clicks, all-time and custom chart; 3.4.0 Stop and Quit for each Claude session; 3.5.0 apply button for custom dates, exact sessions, smoother unfolding; 3.6.0 Custom range tab with two calendars, chat titles, Quit all with confirmation; 3.8.0 subscription details; 3.8.1 hourly one-day chart; 3.9.0 25 more AI providers, Show more for the Tracking dropdown, effort rows sorted by tokens; 3.10.0 one Limits card for every tracked AI, no card in Plans, container folders in Projects, Read more; 3.11.0 Show more for Settings AI tools, colored Live state tags, 3-day hourly chart; 3.11.1 memory use cut from about 250 MB to about 30 MB; 3.11.2 Codex costs priced; 3.11.3 Wi-Fi message when the update check is offline; 3.11.4 panel stays open when switching desktops, unused code removed; 3.11.5 FAQ removed from Settings, 3.11.6 Mesh Router account logs included in model totals, 3.12.0 background scans and menu bar model pins with provider logos, 3.13.0 Mesh Router desktop usage view, 3.13.1 fewer scans, reads and writes so the panel opens fast when memory is short, 3.13.2 panel opens without rebuilding its views, slow-moment log.
public enum Version {
    public static let appName = "Claude Tracker"
    public static let version = "3.13.2"

    public static let originalAuthor = "BrodyKretz"
    public static let forkAuthor = "Raymond Tian"
    public static let repoURL = "https://github.com/raymondtian30/claude-tracker"
}
