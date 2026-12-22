import AppKit
import TrackerCore

/// The running app (app.py's TokenCounterApp): owns state.json, the menu
/// bar item, the panel and the Settings window; scans on a timer and acts
/// on every click.
///
/// AppKit and live state stay on the main actor. Scans, disk writes and
/// network work use independent snapshots on background queues.
///
/// The other areas live in extensions: Accounts (provider keys and account
/// numbers, Claude's percentages), Leaderboard, Updates, Alerts.
@MainActor
final class AppController {
    let files: AppState.Files
    var state: JSONObject = [:]
    /// Whether the first alert pass of this run has happened (memory only).
    var alertsSeeded = false

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private(set) lazy var panel = PanelController(
        onAction: { [weak self] in self?.handleLater($0, $1) },
        onTabChange: { [weak self] key in self?.tabChanged(to: key) })
    private(set) lazy var settingsWindow = SettingsWindow(onAction: { [weak self] in self?.handleLater($0, $1) })
    /// The Tracking dropdown's choices and selection as last drawn, so a pick
    /// is read against the entries the user saw.
    private var drawnTracking: (choices: [(key: String, name: String)], selected: String?) = ([], nil)
    /// The Tracking dropdown's "Show more…": every AI.
    private(set) lazy var trackingWindow = SettingsWindow(title: PanelLayout.trackingWindowTitle,
                                                          onAction: { [weak self] in self?.handleLater($0, $1) })
    let notifier = Notifier.live(title: Version.appName)

    /// Providers with an account fetch in flight.
    var fetchingAccounts = Set<String>()
    var fetchingClaudeUsage = false
    /// Shown in Settings > About while checking for or installing an update.
    var updateStatus: String?
    /// The Projects tab's "Show more".
    var projectsExpanded = false
    /// Settings > AI tools' "Show more". Not saved.
    var toolsExpanded = false
    /// Whether the Custom range page is open (a tab of its own, after Home).
    /// Not saved: opening the panel or picking another tab closes it.
    var rangeOpen = false
    /// A tab to show once the next draw has made it (the Custom range page).
    private var tabToShow: String?
    /// The open sessions and plugin activity, as the last background scan
    /// found them (see `SessionRegistry`). Clicks draw its snapshot; they
    /// never scan. A scan covers all four tools, so changing the view only
    /// changes what is drawn.
    lazy var registry = SessionRegistry(
        source: { SessionRegistry.Inputs(processes: try ProcessTable.read(), records: ClaudeRecords.read(),
                                         now: Date().timeIntervalSince1970) },
        enrich: { scan, cache, withPlugins in
            SessionEnrichment.enrich(scan, cache: &cache, withPlugins: withPlugins)
        },
        background: { work in DispatchQueue.global(qos: .utility).async { work() } },
        main: { work in DispatchQueue.main.async { onMain { work() } } },
        onScan: { [weak self] _, changed in self?.liveScanned(changed: changed) },
        report: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })

    /// The session diagnostics window (Settings > Scanning).
    lazy var diagnosticsWindow = DiagnosticsWindow()

    /// What the Live tab showed at the last draw. Stop, Resume and Quit act
    /// on this (the rows and start times the person saw), never on a later
    /// scan: a pid reused in between would then pass the start-time check.
    var liveView = LiveSnapshot()
    private var renderWaiting = false
    /// Rows whose detail is open, by row id. Not saved: opening the panel or
    /// changing tab closes them all.
    var openRows: [String: Bool] = [:]
    /// "Read more" ids open in the Settings and Tracking windows. Kept apart
    /// from `openRows`, which opening or changing the panel's tab clears:
    /// those windows stay open meanwhile.
    var windowOpenRows: [String: Bool] = [:]
    /// The "Read more" ids the last render drew in those windows.
    var windowFitIDs = Set<String>()
    /// What the last render knows about each row (its folder).
    var rowInfo: [String: RowInfo] = [:]
    /// Whether Settings > About shows Credits. Not saved: it opens on About.
    var aboutShowsCredits = false
    /// The welcome picker's switches, in the order they were turned on.
    var welcomeChoice: [String] = []
    /// Friend list pushes and pulls run one at a time, off the main thread.
    let leaderboardQueue = DispatchQueue(label: "com.raymondtian.claudetracker.leaderboard")

    private var timer: Timer?
    private var subscriptionTimer: Timer?
    private var showObserver: NSObjectProtocol?
    /// macOS's memory pressure reports (see `ScanPacing`).
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    /// Logs main-thread stalls, such as a slow opening of the panel.
    private let watchdog = MainThreadWatchdog { text in
        let stamp = ISO8601DateFormatter().string(from: Date())
        FileHandle.standardError.write(Data("\(stamp) \(text)\n".utf8))
    }
    /// Whether macOS last reported memory as short (warning or critical).
    private(set) var memoryPressured = false

    init(files: AppState.Files) {
        self.files = files
    }

    // MARK: - Start-up

    func start() {
        let freshInstall = !FileManager.default.fileExists(atPath: files.state.path)
        do {
            state = try TokenMath.loadState(files.state)
        } catch {
            // Never start over on top of a file that couldn't be read: saving
            // would replace someone's totals.
            log("Couldn't read \(files.state.path): \(error)")
            exit(1)
        }
        if let problem = AppState.backupBeforeUpgrade(
            stateFile: files.state, freshInstall: freshInstall,
            fileExists: { FileManager.default.fileExists(atPath: $0.path) },
            copy: { try FileManager.default.copyItem(at: $0, to: $1) }) {
            log(problem)
        }
        AppState.applyLaunchDefaults(&state, freshInstall: freshInstall, today: Day.today())
        notifier.requestPermission()
        Appearance.apply(state.string("appearance") ?? PanelSpeeds.defaultAppearance)

        save()
        refreshSubscriptions()
        scan()
        if state.removeValue(forKey: "updated_to") != nil {
            save()
            notifier.send("Updated to \(Version.version). Your settings are unchanged.")
        }

        panel.animationSeconds = PanelSpeeds.animationSeconds(state.string("panel_animation"))
        panel.attach(statusItem)
        panel.onDidShow = { [weak self] in
            guard let self else { return }
            self.openRows = [:]
            self.projectsExpanded = false
            self.closeRangePage()
            // Show the prepared Home view immediately. Refresh time labels
            // and reset expanded rows after AppKit has presented the panel,
            // unless the prepared view is recent and nothing changed since:
            // drawing reads all of the state, which is slow when macOS has
            // moved it out to disk.
            guard self.preparedViewIsStale() else { return }
            DispatchQueue.main.async { [weak self] in
                onMain { if self?.panel.isShown == true { self?.renderPanel() } }
            }
        }
        renderPanel()
        updateTitle()
        // Opening the app again (e.g. from Finder) asks this copy to show its panel.
        showObserver = SingleInstance.observeShowRequests { [weak self] in
            onMain { self?.panel.show() }
        }
        if !JSON.truthy(state["onboarding_done"]) {
            // First run: ask which tools to track, once the menu bar item is up.
            DispatchQueue.main.async { [weak self] in
                onMain { self?.panel.show() }
            }
        }
        startTimer(seconds: state.int("scan_interval_seconds") ?? AppState.refreshSeconds)
        startSubscriptionTimer()
        watchMemoryPressure()
    }

    /// Scans less often while memory is short, and hands freed memory back
    /// to macOS when it asks.
    private func watchMemoryPressure() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let event = source?.data else { return }
            onMain { self?.memoryPressureChanged(event) }
        }
        source.resume()
        memoryPressureSource = source
    }

    private func memoryPressureChanged(_ event: DispatchSource.MemoryPressureEvent) {
        memoryPressured = !event.contains(.normal)
        if memoryPressured {
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    // MARK: - Scanning

    private var scanning = false
    private var scanPending = false
    /// When the last scan started (system uptime).
    private var lastScanStart = -Double.infinity
    private var cachedView: Tools.View?
    private var detectedTools = Tools.detectTools()

    func invalidateUsage() {
        cachedView = nil
        if scanning { scanPending = true }
    }

    private func currentView() -> Tools.View {
        if let cachedView { return cachedView }
        let view = AppState.currentView(state, detected: detectedTools)
        cachedView = view
        return view
    }

    /// A settings change or a fetched opencode catalog invalidates an
    /// in-flight scan. Coalesce those changes into one fresh snapshot.
    func scan() {
        guard !scanning else { scanPending = true; return }
        scanning = true
        lastScanStart = ProcessInfo.processInfo.systemUptime
        let input = UncheckedBox(state)
        inBackground({
            let result = autoreleasepool { UsageScan(state: input.value) }
            malloc_zone_pressure_relief(nil, 0)
            return result
        }, then: { [weak self] result in
            guard let self else { return }
            self.scanning = false
            guard !self.scanPending, result.apply(to: &self.state) else {
                self.scanPending = false
                self.scan()
                return
            }
            // An unchanged scan keeps the view already worked out.
            if result.changed || self.cachedView == nil || result.detected != self.detectedTools {
                self.cachedView = result.matchesSelection(self.state) ? result.view : nil
            }
            self.detectedTools = result.detected
            result.errors.forEach { self.log($0) }
            self.finishScan(changed: result.changed)
        })
    }

    func refresh() {
        // A slow disk must not cause an endless queue of timer ticks.
        if !scanning { scan() }
    }

    private func finishScan(changed: Bool) {
        if changed { saveAfterScan() }
        checkAlerts()
        fetchAccounts()
        fetchClaudeUsage()
        // Today's count only changes with news, or when the day does.
        if changed || ProcessInfo.processInfo.systemUptime - lastTitleUpdate > Self.labelSeconds {
            updateTitle()
        }
        runDailyLeaderboardSync()
        // The sessions are searched for in the background and drawn when found.
        if panel.isShown || settingsWindow.isShown || trackingWindow.isShown {
            // A scan that found nothing new redraws only to move the time
            // labels on, once a minute.
            if changed || drawnAge > Self.labelSeconds { renderPanel() }
            searchLive()
        } else {
            prewarmPanel(minimumGap: Self.prewarmGap)
        }
    }

    /// How long a closed panel may go without being brought up to date.
    static let prewarmGap = 30.0
    private var lastPrewarm = 0.0

    /// Time labels ("resets in 2h 5m") count minutes: a drawing younger
    /// than this needs no redraw just for them.
    static let labelSeconds = 60.0
    /// How old the closed panel's drawing may be for an opening to show it
    /// as it is. The closed panel is drawn after each scan (at most every
    /// `prewarmGap`), and the first scan with news after the opening draws
    /// it again. Drawing during the opening is what made it slow: it reads
    /// all of the state and every view, which takes seconds once macOS has
    /// moved them out to disk.
    static let preparedViewSeconds = 120.0

    /// The last finished draw: when, and whether it was drawn the way an
    /// opening starts (no row open, Projects not expanded, no Custom range
    /// page) for the AIs found then.
    private var lastDrawn: (at: Double, reset: Bool, detected: [String])?

    private var drawnAge: Double {
        lastDrawn.map { ProcessInfo.processInfo.systemUptime - $0.at } ?? .infinity
    }

    /// Whether an opening has to draw again.
    private func preparedViewIsStale() -> Bool {
        guard let lastDrawn else { return true }
        return drawnAge > Self.preparedViewSeconds || !lastDrawn.reset || lastDrawn.detected != detectedTools
    }

    /// Draws the closed panel's Home tab now, so that opening it has next to
    /// nothing left to do. Building the views is the expensive part of an
    /// opening (a few hundred milliseconds of the main thread), and doing it in
    /// the click's own time makes the opening stutter, worst when the CPU is
    /// busy. The draw changes nothing when the data is the same as last time.
    /// Not while the panel is open or moving, and at most once per `minimumGap`.
    func prewarmPanel(minimumGap: Double = 0) {
        let now = ProcessInfo.processInfo.systemUptime
        guard !panel.isShown, !panel.isAnimating, now - lastPrewarm >= minimumGap else { return }
        lastPrewarm = now
        // What an opening resets anyway.
        openRows = [:]
        projectsExpanded = false
        closeRangePage()
        panel.goHome()
        renderPanel()
    }

    private func startTimer(seconds: Int) {
        timer?.invalidate()
        let timer = Timer(timeInterval: TimeInterval(seconds), repeats: true) { [weak self] _ in
            onMain { self?.timedScan(interval: Double(seconds)) }
        }
        // The default mode only, as rumps' timers: no scan while a dialog is open.
        RunLoop.main.add(timer, forMode: .default)
        self.timer = timer
    }

    /// A tick of the scan timer: fewer scans while memory is short.
    private func timedScan(interval: Double) {
        let since = ProcessInfo.processInfo.systemUptime - lastScanStart
        if ScanPacing.scanDue(sinceLast: since, interval: interval, pressured: memoryPressured) {
            refresh()
        }
    }

    private func startSubscriptionTimer() {
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            onMain { self?.timedSubscriptions() }
        }
        RunLoop.main.add(timer, forMode: .default)
        subscriptionTimer = timer
    }

    private var readingSubscriptions = false
    private var lastSubscriptionRead = -Double.infinity

    private func timedSubscriptions() {
        let since = ProcessInfo.processInfo.systemUptime - lastSubscriptionRead
        if ScanPacing.subscriptionsDue(sinceLast: since, pressured: memoryPressured) {
            refreshSubscriptions()
        }
    }

    private func refreshSubscriptions() {
        guard !readingSubscriptions else { return }
        readingSubscriptions = true
        lastSubscriptionRead = ProcessInfo.processInfo.systemUptime
        let input = UncheckedBox(state)
        inBackground({
            var copy = input.value
            return Subscriptions.refresh(&copy) ? copy.object("subscriptions") : nil
        }, then: { [weak self] subscriptions in
            guard let self else { return }
            self.readingSubscriptions = false
            guard AppState.strings(self.state["enabled_tools"]) == AppState.strings(input.value["enabled_tools"])
            else { self.refreshSubscriptions(); return }
            guard let subscriptions else { return }
            self.state["subscriptions"] = subscriptions
            self.save()
            if self.panel.isShown { self.renderPanel() }
        })
    }

    func setScanInterval(_ seconds: Int) {
        state["scan_interval_seconds"] = seconds
        save()
        // A fresh timer, so the new interval counts from now.
        startTimer(seconds: seconds)
    }

    // MARK: - Saving

    private lazy var writer = StateWriter(
        url: files.state,
        queue: DispatchQueue(label: "com.raymondtian.claudetracker.state", qos: .utility),
        report: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })

    func save() {
        lastSave = ProcessInfo.processInfo.systemUptime
        writer.save(state)
    }

    /// When `save` last ran (system uptime).
    private var lastSave = -Double.infinity
    private var scanSaveWaiting = false

    /// Saves what a scan read, at most once a minute (`ScanPacing`). A save
    /// for any other reason writes it too. The offsets and totals are always
    /// saved together, so after a crash the lines read since are read again
    /// and counted once.
    private func saveAfterScan() {
        let delay = ScanPacing.scanSaveDelay(sinceLastSave: ProcessInfo.processInfo.systemUptime - lastSave)
        guard delay > 0 else { save(); return }
        guard !scanSaveWaiting else { return }
        scanSaveWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            onMain { self?.saveWaitingScan() }
        }
    }

    private func saveWaitingScan() {
        guard scanSaveWaiting else { return }
        scanSaveWaiting = false
        save()
    }

    func flushWrites() {
        saveWaitingScan()
        writer.flush()
    }

    /// Runs `body`, logging (to ~/Library/Logs/ClaudeTracker/agent.err.log) instead of stopping on an error.
    func attempt(_ what: String, _ body: () throws -> Void) {
        do {
            try body()
        } catch {
            log("Couldn't \(what): \(error)")
        }
    }

    func log(_ text: String) {
        FileHandle.standardError.write(Data("\(text)\n".utf8))
    }

    // MARK: - Drawing

    /// When `updateTitle` last ran (system uptime).
    private var lastTitleUpdate = -Double.infinity

    func updateTitle() {
        lastTitleUpdate = ProcessInfo.processInfo.systemUptime
        let view = currentView()
        let display = MenuBarModel.display(view, state: state, today: Day.today())
        let image = display.icon != "all" ? ToolIcons.menuBarImage(display.icon) : nil
        let (title, showIcon) = AppState.menuBarLabel(display.icon, display.count, hasIcon: image != nil)
        guard let button = statusItem.button else { return }
        // At the size picked in Settings, with even-width digits so the item
        // doesn't jiggle as the count changes.
        let size = CGFloat(state.int("menu_bar_font_size") ?? PanelModel.defaultMenuBarFontSize)
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        button.toolTip = display.model
        let label = NSAttributedString(string: title, attributes: [.font: font])
        if !button.attributedTitle.isEqual(to: label) { button.attributedTitle = label }
        button.image = showIcon ? image : nil
        button.imagePosition = .imageLeft
    }

    func renderPanel() {
        // Not while the panel unfolds or folds up: drawing takes a moment, and
        // a frame that has to wait for it shows as lag. It draws right after.
        if panel.isAnimating {
            if !renderWaiting {
                renderWaiting = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    onMain {
                        self?.renderWaiting = false
                        self?.renderPanel()
                    }
                }
            }
            return
        }
        let detected = detectedTools
        let view = currentView()
        let enabled = AppState.strings(state["enabled_tools"])
        let showBoard = AppState.showsLeaderboard(view.key, state: state)
        let friends = showBoard ? Leaderboard.sortedFriends(loadFriends(), by: state.string("leaderboard_view") ?? "total") : []
        // The saved search result, never a new search: that takes over half a
        // second, and every click draws. Another tool's? Search again.
        let tools = AppState.sessionTools(view.key, enabled: enabled)
        // The first scan of all; if it failed, the timer and the Live tab retry
        // it (drawing must not, or a failing `ps` would loop).
        if !registry.snapshot.scanned && registry.snapshot.error == nil && !registry.isScanning {
            searchLive()
        }
        let drawnLive = LiveSnapshot(registry.snapshot, tools: tools)
        liveView = drawnLive
        let result = PanelModel.buildPanelResult(
            view, state: state, sessions: [], friends: friends,
            showLeaderboard: showBoard,
            projectsExpanded: projectsExpanded, plugins: nil, rangeOpen: rangeOpen,
            context: PanelContext(open: openRows, measure: TextMeasures.live),
            live: drawnLive)
        let tabs = result.tabs
        rowInfo = result.rows
        let welcome = JSON.truthy(state["onboarding_done"]) ? nil
            : PanelModel.fitted(PanelModel.welcomeTab(detected: detected, chosen: welcomeChoice),
                                measure: TextMeasures.live, open: openRows)
        OpenRows.prune(&openRows, present: Set(result.rows.keys).union(welcome?.ids ?? []))
        let firstSeen = state.string("first_seen_at") ?? Day.today().iso
        let choices = PanelModel.viewChoices(state, detected: detected)
        drawnTracking = (choices, view.key)
        panel.render(
            tabs: tabs, footer: "Tracking since \(PanelModel.formatLongDate(firstSeen))",
            toolChoices: choices, selectedTool: view.key,
            welcome: welcome?.tab,
            subtitle: view.key == "all" ? "All AIs" : "for \(view.name)",
            // Same rule as the menu bar: the AI's logo, the coin when combined.
            logo: view.key != "all" ? ToolIcons.iconImage(view.key, size: ToolIcons.headerIconSize) : nil)
        if let key = tabToShow {
            tabToShow = nil
            panel.select(key: key)
        }
        if rangeOpen {
            panel.showRangePopup(PanelModel.rangePopupCard(view, state: state))
        } else {
            panel.closeRangePopup()
        }
        // Settings is drawn only while it's open; opening it draws it first.
        if settingsWindow.isOpen {
            settingsFitIDs = renderSettings(detected: detected)
        }
        var windowIDs = settingsFitIDs
        if trackingWindow.isShown {  // Show more renders it just before it opens
            windowIDs.formUnion(renderTrackingWindow(detected: detected, selected: view.key))
        }
        windowFitIDs = windowIDs
        OpenRows.prune(&windowOpenRows, present: windowIDs)
        lastDrawn = (ProcessInfo.processInfo.systemUptime,
                     openRows.isEmpty && !projectsExpanded && !rangeOpen, detected)
    }

    /// The "Read more" ids the Settings window last drew.
    private var settingsFitIDs = Set<String>()

    /// Draws the Settings window; returns its "Read more" ids.
    private func renderSettings(detected: [String]) -> Set<String> {
        let settings = PanelModel.fitted(
            PanelModel.settingsTab(state, intervalChoices: AppState.scanIntervalChoices, detected: detected,
                                   updateStatus: updateStatus, showCredits: aboutShowsCredits,
                                   toolsExpanded: toolsExpanded),
            measure: TextMeasures.live, open: windowOpenRows)
        settingsWindow.render(settings.tab)
        return settings.ids
    }

    /// Draws the Tracking window (Show more) with its "Read more" links;
    /// returns their ids.
    @discardableResult
    func renderTrackingWindow(detected: [String], selected: String) -> Set<String> {
        let fit = PanelModel.fitted(PanelModel.trackingWindowTab(state, detected: detected, selected: selected),
                                    measure: TextMeasures.live, open: windowOpenRows)
        trackingWindow.render(fit.tab)
        windowFitIDs.formUnion(fit.ids)
        return fit.ids
    }

    /// Picking another tab closes every open row, "Show less" the projects
    /// and the Custom range popup. The redraw waits for the next run-loop
    /// turn: this runs inside `selectTab`, which must not be re-entered.
    private func tabChanged(to key: String) {
        var changed = !openRows.isEmpty || projectsExpanded
        if key == "sessions" {
            // The Live tab is never older than its last look: until the scan
            // lands it says it is looking, not the previous scan's rows.
            registry.markStale()
            changed = true
            searchLive()
        }
        openRows = [:]
        projectsExpanded = false
        if rangeOpen {
            closeRangePage()
            changed = true
        }
        guard changed else { return }
        DispatchQueue.main.async { [weak self] in
            onMain { self?.renderPanel() }
        }
    }

    /// Opens the Custom range popup.
    private func openRangePage() {
        RangeDraft.clear()
        rangeOpen = true
    }

    /// Closes the Custom range popup.
    private func closeRangePage() {
        rangeOpen = false
        RangeDraft.clear()
        panel.closeRangePopup()
    }

    /// Starts a scan for open sessions and plugin activity off the main
    /// thread (one at a time; one asked for during another runs right after
    /// it). When it ends, `liveScanned` draws the result.
    func searchLive() {
        let view = currentView()
        registry.withPlugins = AppState.showsPlugins(view.key, enabled: AppState.strings(state["enabled_tools"]))
        registry.refresh()
    }

    /// A scan ended. The Live tab is drawn after every scan while it is the
    /// tab on show, so ages ("idle for 5 min") and subagents stay current even
    /// when nothing else changed; any other tab is drawn only if the scan
    /// found something new.
    private func liveScanned(changed: Bool) {
        let liveShown = panel.isShown && panel.selected == "sessions"
        if (changed && (panel.isShown || settingsWindow.isShown || trackingWindow.isShown)) || liveShown {
            renderPanel()
        } else if changed && !panel.isShown {
            prewarmPanel(minimumGap: 5)  // the closed panel's Live tab is out of date: draw it now, not at the click
        }
    }

    // MARK: - Actions

    /// Controls call this from inside their own event handling; act once
    /// that's done, since acting redraws (replaces) the control.
    private func handleLater(_ action: String, _ value: ActionValue) {
        DispatchQueue.main.async { [weak self] in
            onMain { self?.handle(action, value) }
        }
    }

    /// Called when a button, switch or picker in the panel or Settings is used.
    func handle(_ action: String, _ value: ActionValue) {
        guard let parsed = AppAction.parse(action, value) else {
            renderPanel()
            return
        }
        if parsed.opensDialog {
            panel.close()  // dialogs can't sit on top of the popover
        }
        switch parsed {
        case .quit:
            NSApp.terminate(nil)
            return
        case .openSettings:
            panel.close()
            settingsFitIDs = renderSettings(detected: detectedTools)
            windowFitIDs.formUnion(settingsFitIDs)
            settingsWindow.show()
        case .leaderboardSetup: startLeaderboardSetup()
        case .leaderboardShare: shareFriendCode()
        case .leaderboardAdd: addFriendByCode()
        case .providerKey(let provider): addAPIKey(provider)
        case .providerKeyRemove(let provider): removeAPIKey(provider)
        case .subscriptionEmail(let tool): editSubscriptionEmail(tool)
        case .provider(let key, let on): setProviderEnabled(key, on)
        case .leaderboardPush: pushLeaderboardUpdate()
        case .leaderboardPull: pullLeaderboardUpdates()
        case .leaderboardView(let key):
            state["leaderboard_view"] = key
            save()
        case .titleMode(let mode):
            state["title_mode"] = mode
            save()
            updateTitle()
        case .menuBarFontSize(let size):
            state["menu_bar_font_size"] = size
            save()
            updateTitle()
        case .appearance(let key):
            state["appearance"] = key
            Appearance.apply(key)
            save()
        case .panelAnimation(let key):
            state["panel_animation"] = key
            panel.animationSeconds = PanelSpeeds.animationSeconds(key)
            save()
        case .alertsEnabled(let on):
            state["alerts_enabled"] = on
            save()
        case .alertThresholds(let thresholds):
            if AppState.setAlertThresholds(&state, thresholds) {
                save()
            }
        case .alertWindow(let window, let on):
            AppState.setAlertWindow(&state, window, on)
            save()
        case .alertTest: sendTestAlert()
        case .claudeUsageEnabled(let on):
            AppState.setClaudeUsageEnabled(&state, on)
            save()
            fetchClaudeUsage()
        case .scanInterval(let seconds): setScanInterval(seconds)
        case .login(let on): setStartAtLogin(on)
        case .leaderboardEnabled(let on):
            state["leaderboard_enabled"] = on
            save()
        case .showEffort(let on):
            state["show_effort"] = on
            save()
        case .chartDays, .chartAll, .chartCustom, .chartRange:
            let earliest = UsageStats.earliestDay(AppState.currentView(state, detected: Tools.detectTools()).daily)
            AppState.applyChart(parsed, to: &state, today: Day.today(), earliest: earliest)
            save()
            // Custom, and Change dates, open a popup to pick the dates on; Apply or another range closes it.
            if parsed == .chartCustom {
                openRangePage()
            } else {
                closeRangePage()
            }
        case .chartEdit: openRangePage()
        case .chartCancel: closeRangePage()
        case .currency(let code):
            state["currency"] = code
            save()
        case .modelSort(let key):
            state["model_sort"] = key
            save()
        case .projectsExpand: projectsExpanded.toggle()
        case .toolsExpand: toolsExpanded.toggle()
        case .sessionStop(let pid): pauseOrResume(.stop, [pid])
        case .sessionResume(let pid): pauseOrResume(.resume, [pid])
        case .sessionQuit(let pid): quitSessions([pid])
        case .sessionsQuitAll: quitSessions(livePids)
        case .sessionsStopAll: pauseOrResume(.stop, livePids)
        case .sessionDiagnostics: showSessionDiagnostics()
        case .sessionsResumeAll: pauseOrResume(.resume, liveView.controllable.filter(\.stopped).compactMap(\.pid))
        case .aboutView(let showCredits): aboutShowsCredits = showCredits
        case .checkUpdates: checkForUpdates()
        case .openRepo:
            panel.close()
            if let url = URL(string: Version.repoURL) {
                NSWorkspace.shared.open(url)
            }
        case .menuBarModel(let index):
            let view = currentView()
            let models = MenuBarModel.choices(view)
            guard index <= models.count else { return }
            var pins = state.object("menu_bar_models") ?? [:]
            pins[view.key] = index == 0 ? nil : models[index - 1]
            state["menu_bar_models"] = pins
            save()
            updateTitle()
        case .selectTool(let index):
            // The list the dropdown was drawn from: worked out again, a scan in
            // between could shift the entries under the click.
            let (choices, selected) = drawnTracking
            switch PanelLayout.trackingPick(index: index, choices: choices, selected: selected) {
            case .select(let key): selectView(key)
            case .showMore:
                panel.close()
                // Its list now: renderPanel waits while the panel folds up.
                let detected = Tools.detectTools()
                renderTrackingWindow(detected: detected,
                                     selected: AppState.currentView(state, detected: detected).key)
                trackingWindow.show()
            case nil: break
            }
        case .pickTool(let key):
            trackingWindow.close()
            let detected = Tools.detectTools()
            // An AI that's off is turned on first, as its Settings switch would.
            if Providers.providerNames[key] != nil,
               !AppState.strings(state["enabled_providers"]).contains(key) {
                setProviderEnabled(key, true)
            } else if Tools.toolNames[key] != nil, detected.contains(key),
                      !AppState.strings(state["enabled_tools"]).contains(key) {
                setToolEnabled(key, true)
            }
            guard PanelModel.viewChoices(state, detected: detected).contains(where: { $0.key == key }) else { break }
            selectView(key)
            // A click in the window while the panel was open started folding it
            // up; end that first, or show() would see it open and do nothing.
            panel.close()
            renderPanel()
            panel.show()  // opens on Home, as every opening does
        case .welcomeTool(let key, let on):
            welcomeChoice = AppState.welcomeChoice(welcomeChoice, key, on)
        case .welcomeDone: finishWelcome()
        case .tool(let key, let on): setToolEnabled(key, on)
        case .toggleRow(let id) where windowFitIDs.contains(id):
            OpenRows.toggle(&windowOpenRows, id: id, path: nil) { _ in false }
        case .toggleRow(let id):
            let home = UsageStats.homeDirectory
            OpenRows.toggle(&openRows, id: id, path: rowInfo[id]?.path) { path in
                let full = path.hasPrefix("~") ? home + path.dropFirst() : path
                return FileManager.default.fileExists(atPath: full)
            }
        }
        renderPanel()
    }

    func finishWelcome() {
        AppState.finishWelcome(&state, chosen: welcomeChoice)
        cachedView = nil
        refreshSubscriptions()
        scan()
        save()
        updateTitle()
    }

    /// Track `key` (a key of `PanelModel.viewChoices`).
    private func selectView(_ key: String) {
        state["selected_tool"] = key
        cachedView = nil
        save()
        updateTitle()
        searchLive()  // the new view may show plugins the last scan didn't work out
    }

    func setToolEnabled(_ key: String, _ on: Bool) {
        AppState.setToolEnabled(&state, key, on)
        invalidateUsage()
        refreshSubscriptions()
        if on { scan() }
        save()
        updateTitle()
    }

    func setProviderEnabled(_ key: String, _ on: Bool) {
        AppState.setProviderEnabled(&state, key, on)
        invalidateUsage()
        if on {
            scan()  // a provider's models may be in tools not enabled yet
            fetchAccounts()
        }
        save()
        updateTitle()
    }

    func setStartAtLogin(_ on: Bool) {
        do {
            try LoginItem.setStartAtLogin(on)
        } catch {
            panel.close()
            Dialogs.alert("Couldn't update login setting", "\(error)")
            return
        }
        state["start_at_login"] = on
        save()
    }

    // MARK: - Background work

    /// Runs `work` on a background queue, then `done` with its result on the
    /// main thread. `work` must not touch the controller: pass it copies.
    func inBackground<Result>(on queue: DispatchQueue = .global(qos: .utility),
                              _ work: @escaping @Sendable () -> Result,
                              then done: @escaping @MainActor (Result) -> Void) {
        let box = UncheckedBox((work, done))
        queue.async {
            let result = UncheckedBox(box.value.0())
            DispatchQueue.main.async {
                onMain { box.value.1(result.value) }
            }
        }
    }
}

/// Hands a value to another thread. The values passed this way are copies
/// (JSON objects, strings) that only one thread uses at a time.
struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
