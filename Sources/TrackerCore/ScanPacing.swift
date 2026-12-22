import Foundation

/// How often the app reads usage and saves it, depending on how short of
/// memory the Mac is. A scan reads every log and makes many short-lived
/// objects; when memory is tight that pushes this app's own memory (the
/// panel's included) out to disk, and opening the panel then has to read it
/// all back.
public enum ScanPacing {
    /// The least time between timed scans while macOS reports memory
    /// pressure, whatever the Scan interval setting.
    public static let pressuredScanSeconds = 120.0
    /// The least time between reads of subscription files under pressure
    /// (every 5 seconds otherwise).
    public static let pressuredSubscriptionSeconds = 60.0
    /// The least time between the saves that follow scans. Other changes
    /// (settings, account numbers) are saved straight away.
    public static let scanSaveSeconds = 60.0

    /// Whether a timer tick should start a scan, `sinceLast` seconds after
    /// the previous one started.
    public static func scanDue(sinceLast: Double, interval: Double, pressured: Bool) -> Bool {
        sinceLast >= (pressured ? max(interval, pressuredScanSeconds) : 0)
    }

    /// Whether a subscription tick should read the files.
    public static func subscriptionsDue(sinceLast: Double, pressured: Bool) -> Bool {
        !pressured || sinceLast >= pressuredSubscriptionSeconds
    }

    /// How long to wait before saving after a scan: 0 to save now.
    public static func scanSaveDelay(sinceLastSave: Double) -> Double {
        max(scanSaveSeconds - sinceLastSave, 0)
    }
}
