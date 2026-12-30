import AppKit
import Combine
import KeyboardShortcuts
import SwiftState
import SwiftUI

/// Keys used by `UserDefaults`. Keeping the original names means existing
/// installations keep their preferences after the redesign.
enum TBPreferences {
    static let stopAfterBreak = "stopAfterBreak"
    static let showTimerInMenuBar = "showTimerInMenuBar"
    static let workIntervalLength = "workIntervalLength"
    static let shortRestIntervalLength = "shortRestIntervalLength"
    static let longRestIntervalLength = "longRestIntervalLength"
    static let workIntervalsInSet = "workIntervalsInSet"
    static let overrunTimeLimit = "overrunTimeLimit"
    static let sessionGoal = "sessionGoal"

    static let windupVolume = "windupVolume"
    static let dingVolume = "dingVolume"
    static let tickingVolume = "tickingVolume"

    static let windupEnabled = "windupEnabled"
    static let dingEnabled = "dingEnabled"
    static let backgroundSoundEnabled = "backgroundSoundEnabled"
    static let backgroundSoundName = "backgroundSoundName"
    static let backgroundVolume = "backgroundVolume"
}

enum TBTimerPreset: String, CaseIterable, Identifiable {
    case classic, deep, sprint, custom

    var id: String { rawValue }

    var values: (work: Int, shortRest: Int, longRest: Int, set: Int)? {
        switch self {
        case .classic:
            return (25, 5, 15, 4)
        case .deep:
            return (50, 10, 25, 4)
        case .sprint:
            return (45, 15, 30, 3)
        case .custom:
            return nil
        }
    }

    var title: String {
        switch self {
        case .classic:
            return "25/5"
        case .deep:
            return "50/10"
        case .sprint:
            return "45/15"
        case .custom:
            return L("Timer.preset.custom")
        }
    }
}

/// High-frequency countdown state, deliberately kept apart from `TBTimer` so
/// only the views that render the clock subscribe to once-per-second updates.
final class TBTimerClock: ObservableObject {
    @Published var timeLeft: TimeInterval = 0
}

final class TBTimer: NSObject, ObservableObject {
    static let workIntervalRange = 1 ... 60
    static let shortRestIntervalRange = 1 ... 60
    static let longRestIntervalRange = 1 ... 60
    static let workIntervalsInSetRange = 1 ... 10
    static let adjustStep: TimeInterval = 300
    static let minimumRemaining: TimeInterval = 60
    static let maximumRemaining: TimeInterval = 99 * 60 + 59

    static weak var shared: TBTimer?

    // MARK: - Preferences

    @Published var stopAfterBreak: Bool {
        didSet {
            defaults.set(stopAfterBreak, forKey: TBPreferences.stopAfterBreak)
        }
    }

    @Published var showTimerInMenuBar: Bool {
        didSet {
            defaults.set(showTimerInMenuBar, forKey: TBPreferences.showTimerInMenuBar)
            updateMenuBarTitle()
            rescheduleTimerSource()
        }
    }

    @Published var workIntervalLength: Int {
        didSet {
            defaults.set(workIntervalLength, forKey: TBPreferences.workIntervalLength)
        }
    }

    @Published var shortRestIntervalLength: Int {
        didSet {
            defaults.set(shortRestIntervalLength, forKey: TBPreferences.shortRestIntervalLength)
        }
    }

    @Published var longRestIntervalLength: Int {
        didSet {
            defaults.set(longRestIntervalLength, forKey: TBPreferences.longRestIntervalLength)
        }
    }

    @Published var workIntervalsInSet: Int {
        didSet {
            defaults.set(workIntervalsInSet, forKey: TBPreferences.workIntervalsInSet)
        }
    }

    @Published var sessionGoal: String {
        didSet {
            defaults.set(sessionGoal, forKey: TBPreferences.sessionGoal)
        }
    }

    // MARK: - Published state

    @Published private(set) var phase: TBStateMachineStates = .idle
    @Published private(set) var totalDuration: TimeInterval = 0

    /// The once-per-second countdown lives in its own observable object so a
    /// tick only invalidates the dial, not the whole popover (tabs, shortcut
    /// recorders, toggles, statistics).
    let clock = TBTimerClock()
    var timeLeft: TimeInterval {
        get { clock.timeLeft }
        set { clock.timeLeft = newValue }
    }

    @Published private(set) var completedWorkIntervals = 0
    @Published private(set) var isLongRest = false
    @Published private(set) var isPaused = false

    /// Set by the status item while the popover is visible. When the popover
    /// is closed, there is no reason to publish a timestamp every second: only
    /// the menu bar title needs the current value.
    var isPopoverVisible = false {
        didSet {
            guard oldValue != isPopoverVisible else {
                return
            }
            if isPopoverVisible {
                refreshTimeLeft()
            }
            rescheduleTimerSource()
        }
    }

    // MARK: - Dependencies

    let player: TBPlayer

    private let defaults: UserDefaults
    private let stateMachine = TBStateMachine(state: .idle)
    /// Created on the first focus interval instead of at launch: notifications
    /// are only needed once a timer actually runs, and touching
    /// `UNUserNotificationCenter` at launch connects to `usernoted` (and asks
    /// for permission) before the user has done anything.
    private var notificationCenter: TBNotificationCenter?
    private let overrunTimeLimit: TimeInterval

    // MARK: - Timer

    /// What the current `DispatchSourceTimer` is scheduled to do, so showing or
    /// hiding the popover does not tear down and recreate an identical timer.
    private enum TimerSchedule: Equatable {
        case ticking
        case oneShot(Date)
    }

    private var finishTime: Date?
    private var timer: DispatchSourceTimer?
    private var scheduled: TimerSchedule?
    private var wakeObserver: NSObjectProtocol?
    private var lastMenuBarTitle: String?
    private var pausedRemaining: TimeInterval = 0
    private var completedIntervalDuration: TimeInterval = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        workIntervalLength = Self.clamp(
            defaults.object(forKey: TBPreferences.workIntervalLength) as? Int ?? 25,
            to: Self.workIntervalRange
        )
        shortRestIntervalLength = Self.clamp(
            defaults.object(forKey: TBPreferences.shortRestIntervalLength) as? Int ?? 5,
            to: Self.shortRestIntervalRange
        )
        longRestIntervalLength = Self.clamp(
            defaults.object(forKey: TBPreferences.longRestIntervalLength) as? Int ?? 15,
            to: Self.longRestIntervalRange
        )
        workIntervalsInSet = Self.clamp(
            defaults.object(forKey: TBPreferences.workIntervalsInSet) as? Int ?? 4,
            to: Self.workIntervalsInSetRange
        )
        stopAfterBreak = defaults.object(forKey: TBPreferences.stopAfterBreak) as? Bool ?? false
        showTimerInMenuBar = defaults.object(forKey: TBPreferences.showTimerInMenuBar) as? Bool ?? true
        sessionGoal = defaults.string(forKey: TBPreferences.sessionGoal) ?? ""
        let overrunLimit = defaults.object(forKey: TBPreferences.overrunTimeLimit) as? Double ?? -60
        overrunTimeLimit = min(overrunLimit, -1)

        player = TBPlayer(defaults: defaults)

        super.init()
        Self.shared = self

        configureStateMachine()

        KeyboardShortcuts.onKeyUp(for: .startStopTimer) { [weak self] in
            self?.startStop()
        }
        KeyboardShortcuts.onKeyUp(for: .pauseResumeTimer) { [weak self] in
            self?.togglePause()
        }
        KeyboardShortcuts.onKeyUp(for: .skipRestTimer) { [weak self] in
            self?.skipRest()
        }
        KeyboardShortcuts.onKeyUp(for: .extendTimer) { [weak self] in
            self?.extendTime()
        }
        KeyboardShortcuts.onKeyUp(for: .shortenTimer) { [weak self] in
            self?.shortenTime()
        }

        // `DispatchSourceTimer` does not fire while the Mac is asleep. Catch up
        // as soon as the machine wakes instead of waiting for the next tick.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onTimerTick()
        }
    }

    deinit {
        timer?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    // MARK: - Derived values

    var isRunning: Bool {
        phase != .idle
    }

    var remainingTime: TimeInterval {
        currentRemaining()
    }

    var progress: Double {
        guard phase != .idle, totalDuration > 0 else {
            return 0
        }
        return min(max(1 - timeLeft / totalDuration, 0), 1)
    }

    var timeString: String {
        let seconds: Int
        switch phase {
        case .idle:
            seconds = workIntervalLength * 60
        case .work, .rest:
            seconds = Int(ceil(currentRemaining()))
        }
        return Self.format(seconds: seconds)
    }

    var sessionNumber: Int {
        let setLength = max(workIntervalsInSet, 1)
        switch phase {
        case .idle:
            return 0
        case .work:
            return min(completedWorkIntervals + 1, setLength)
        case .rest:
            return min(max(completedWorkIntervals, 1), setLength)
        }
    }

    var selectedPreset: TBTimerPreset {
        for preset in TBTimerPreset.allCases {
            guard let values = preset.values else { continue }
            if workIntervalLength == values.work,
               shortRestIntervalLength == values.shortRest,
               longRestIntervalLength == values.longRest,
               workIntervalsInSet == values.set
            {
                return preset
            }
        }
        return .custom
    }

    var statusSummary: String {
        let title: String
        if isPaused {
            title = L("TBPopoverView.phase.paused")
        } else {
            switch phase {
            case .idle:
                title = L("TBPopoverView.phase.idle")
            case .work:
                title = L("TBPopoverView.phase.work")
            case .rest:
                title = isLongRest
                    ? L("TBPopoverView.phase.longRest")
                    : L("TBPopoverView.phase.shortRest")
            }
        }
        return "\(title) · \(timeString)"
    }

    var statusJSON: String {
        let phaseValue: String
        switch phase {
        case .idle:
            phaseValue = "idle"
        case .work:
            phaseValue = "work"
        case .rest:
            phaseValue = "rest"
        }
        let remaining: Int
        let total: Int
        if phase == .idle {
            remaining = workIntervalLength * 60
            total = workIntervalLength * 60
        } else {
            remaining = Int(ceil(currentRemaining()))
            total = Int(totalDuration.rounded())
        }
        let object: [String: Any] = [
            "phase": phaseValue,
            "paused": isPaused,
            "running": isRunning,
            "remaining": remaining,
            "time": timeString,
            "total": total,
            "progress": phase == .idle ? 0 : (progress * 1000).rounded() / 1000,
            "session": sessionNumber,
            "sessionsInSet": workIntervalsInSet,
            "completedInSet": completedWorkIntervals,
            "longRest": isLongRest,
            "preset": selectedPreset.rawValue,
            "goal": sessionGoal,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }

    // MARK: - Public actions

    func startStop() {
        stateMachine <-! .startStop
    }

    func skipRest() {
        stateMachine <-! .skipRest
    }

    func togglePause() {
        guard phase != .idle else {
            return
        }
        if isPaused {
            resume()
        } else {
            pause()
        }
    }

    func pause() {
        guard phase != .idle, !isPaused else {
            return
        }
        let remaining = max(currentRemaining(), 0)
        isPaused = true
        pausedRemaining = remaining
        finishTime = nil
        cancelTimerSource()
        timeLeft = remaining
        player.pauseBackgroundSound()
        TBStatusItem.shared?.setIcon(name: .paused)
        updateMenuBarTitle()
    }

    func resume() {
        guard phase != .idle, isPaused else {
            return
        }
        let remaining = max(pausedRemaining, 0)
        isPaused = false
        pausedRemaining = 0
        finishTime = Date().addingTimeInterval(remaining)
        timeLeft = remaining
        startTimerSource()
        player.resumeBackgroundSound()
        refreshStatusIcon()
        updateMenuBarTitle()

        if remaining <= 0 {
            DispatchQueue.main.async { [weak self] in
                self?.onTimerTick()
            }
        }
    }

    func extendTime() {
        adjustTime(by: Self.adjustStep)
    }

    func shortenTime() {
        adjustTime(by: -Self.adjustStep)
    }

    func adjustTime(by delta: TimeInterval) {
        guard phase != .idle else {
            return
        }
        let oldRemaining = max(currentRemaining(), 0)
        let newRemaining = min(
            max(oldRemaining + delta, Self.minimumRemaining),
            Self.maximumRemaining
        )
        guard abs(newRemaining - oldRemaining) > 0.5 else {
            return
        }
        let elapsed = max(totalDuration - oldRemaining, 0)
        totalDuration = elapsed + newRemaining
        if isPaused {
            pausedRemaining = newRemaining
        } else {
            finishTime = Date().addingTimeInterval(newRemaining)
            rescheduleTimerSource()
        }
        timeLeft = newRemaining
        updateMenuBarTitle()
    }

    func selectPreset(_ preset: TBTimerPreset) {
        guard let values = preset.values else {
            return
        }
        workIntervalLength = values.work
        shortRestIntervalLength = values.shortRest
        longRestIntervalLength = values.longRest
        workIntervalsInSet = values.set
    }

    func resetSettings() {
        workIntervalLength = 25
        shortRestIntervalLength = 5
        longRestIntervalLength = 15
        workIntervalsInSet = 4
        stopAfterBreak = false
        showTimerInMenuBar = true
        sessionGoal = ""
        player.resetSettings()
        KeyboardShortcuts.resetAll()
    }

    /// Bring the published countdown up to date when the popover becomes
    /// visible again. While it is closed, `timeLeft` is intentionally not
    /// updated on every tick.
    func refreshTimeLeft() {
        guard phase != .idle, !isPaused, let finishTime else {
            return
        }
        timeLeft = max(finishTime.timeIntervalSinceNow, 0)
    }

    func shutdown() {
        stopTimer()
        player.stopAll()
        updateMenuBarTitle()
    }

    // MARK: - URL scheme

    func handleURL(_ urlString: String) {
        guard let url = URL(string: urlString),
              url.scheme?.caseInsensitiveCompare("tomatobar") == .orderedSame,
              let command = url.host?.lowercased()
        else {
            print("url handling error: cannot parse url")
            return
        }

        switch command {
        case "startstop":
            startStop()
        case "pause":
            pause()
        case "resume":
            resume()
        case "pauseresume", "togglepause":
            togglePause()
        case "extend", "add5":
            extendTime()
        case "shorten", "sub5":
            shortenTime()
        case "skiprest":
            skipRest()
        case "status":
            copyStatusToPasteboard()
        case "show":
            TBStatusItem.shared?.showPopover(nil)
        case "hide":
            TBStatusItem.shared?.closePopover(nil)
        default:
            print("url handling error: unknown command \(command)")
        }
    }

    private func copyStatusToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(statusJSON, forType: .string)
        print(statusJSON)
    }

    // MARK: - State machine

    private func configureStateMachine() {
        /*
         * State diagram
         *
         *                 start/stop
         *       +--------------+-------------+
         *       |              |             |
         *       |  start/stop  |  timerFired |
         *       V    |         |    |        |
         * +--------+ |  +--------+  | +--------+
         * | idle   |--->| work   |--->| rest   |
         * +--------+    +--------+    +--------+
         *   A                  A        |    |
         *   |                  |        |    |
         *   |                  +--------+    |
         *   |  timerFired (!stopAfterBreak)  |
         *   |             skipRest           |
         *   |                                |
         *   +--------------------------------+
         *      timerFired (stopAfterBreak)
         *
         */
        stateMachine.addRoutes(event: .startStop, transitions: [
            .idle => .work, .work => .idle, .rest => .idle,
        ])
        stateMachine.addRoutes(event: .timerFired, transitions: [.work => .rest])
        stateMachine.addRoutes(event: .timerFired, transitions: [.rest => .idle]) { [weak self] _ in
            self?.stopAfterBreak ?? false
        }
        stateMachine.addRoutes(event: .timerFired, transitions: [.rest => .work]) { [weak self] _ in
            !(self?.stopAfterBreak ?? false)
        }
        stateMachine.addRoutes(event: .skipRest, transitions: [.rest => .work])

        /*
         * "Finish" handlers are called when a time interval ends.
         * "End" handlers are called when a time interval ends or is cancelled.
         *
         * Orders are explicit here: the work-finish handler must increment the
         * interval counter before the rest-start handler picks a long break.
         */
        stateMachine.addAnyHandler(.any => .work, order: 1) { [weak self] _ in
            self?.onWorkStart()
        }
        stateMachine.addAnyHandler(.work => .rest, order: 0) { [weak self] _ in
            self?.onWorkFinish()
        }
        stateMachine.addAnyHandler(.work => .any, order: 2) { [weak self] context in
            self?.onWorkEnd(context: context)
        }
        stateMachine.addAnyHandler(.any => .rest, order: 3) { [weak self] _ in
            self?.onRestStart()
        }
        stateMachine.addAnyHandler(.rest => .work, order: 0) { [weak self] context in
            self?.onRestFinish(context: context)
        }
        stateMachine.addAnyHandler(.any => .idle, order: 3) { [weak self] _ in
            self?.onIdleStart()
        }
        stateMachine.addAnyHandler(.any => .any, order: 200) { context in
            logger.append(event: TBLogEventTransition(fromContext: context))
        }

        stateMachine.addErrorHandler { context in
            let event = context.event.map { "\($0)" } ?? "none"
            print("state transition ignored: \(event) (\(context.fromState) -> \(context.toState))")
        }
    }

    private func onWorkStart() {
        // Request notification permission now so break banners are allowed by
        // the time the first interval ends.
        ensureNotificationCenter()
        if isLongRest {
            completedWorkIntervals = 0
            isLongRest = false
        }

        phase = .work
        isPaused = false
        pausedRemaining = 0
        completedIntervalDuration = 0
        TBStatusItem.shared?.setIcon(name: .work)
        player.playWindup()
        player.startBackgroundSound()
        startTimer(seconds: max(workIntervalLength, 1) * 60)
    }

    private func onWorkFinish() {
        completedWorkIntervals += 1
        player.playDing()
    }

    private func onWorkEnd(context: TBStateMachine.Context) {
        let completed = context.toState == .rest
        let elapsed: TimeInterval
        if completed {
            elapsed = completedIntervalDuration > 0 ? completedIntervalDuration : totalDuration
        } else {
            elapsed = max(totalDuration - currentRemaining(), 0)
        }
        if completed || elapsed >= 1 {
            logger.append(
                event: TBLogEventWorkSession(
                    duration: Int(elapsed.rounded()),
                    completed: completed,
                    goal: normalizedGoal
                )
            )
        }
        NotificationCenter.default.post(name: .tbSessionsDidChange, object: nil)
        player.stopBackgroundSound()
    }

    private func onRestStart() {
        let isLong = completedWorkIntervals >= max(workIntervalsInSet, 1)
        isLongRest = isLong
        isPaused = false
        pausedRemaining = 0
        completedIntervalDuration = 0

        let length = isLong ? longRestIntervalLength : shortRestIntervalLength
        let body = NSLocalizedString(
            isLong ? "TBTimer.onRestStart.long.body" : "TBTimer.onRestStart.short.body",
            comment: "Break body"
        )

        phase = .rest
        TBStatusItem.shared?.setIcon(name: isLong ? .longRest : .shortRest)
        ensureNotificationCenter().send(
            title: NSLocalizedString("TBTimer.onRestStart.title", comment: "Time's up title"),
            body: body,
            category: .restStarted
        )
        startTimer(seconds: max(length, 1) * 60)
    }

    private func onRestFinish(context: TBStateMachine.Context) {
        guard context.event != .skipRest else {
            return
        }
        ensureNotificationCenter().send(
            title: NSLocalizedString("TBTimer.onRestFinish.title", comment: "Break is over title"),
            body: NSLocalizedString("TBTimer.onRestFinish.body", comment: "Break is over body"),
            category: .restFinished
        )
    }

    private func onIdleStart() {
        phase = .idle
        isPaused = false
        pausedRemaining = 0
        stopTimer()
        player.stopBackgroundSound()
        completedWorkIntervals = 0
        isLongRest = false
        TBStatusItem.shared?.setIcon(name: .idle)
        updateMenuBarTitle()
    }

    @discardableResult
    private func ensureNotificationCenter() -> TBNotificationCenter {
        if let notificationCenter {
            return notificationCenter
        }
        let center = TBNotificationCenter()
        center.setActionHandler { [weak self] action in
            self?.handleNotificationAction(action)
        }
        notificationCenter = center
        return center
    }

    private func handleNotificationAction(_ action: TBNotification.Action) {
        guard action == .skipRest, phase == .rest else {
            return
        }
        skipRest()
    }

    // MARK: - Countdown

    private func startTimer(seconds: Int) {
        stopTimer()
        guard seconds > 0 else {
            return
        }

        let duration = TimeInterval(seconds)
        totalDuration = duration
        timeLeft = duration
        pausedRemaining = 0
        completedIntervalDuration = 0
        isPaused = false
        finishTime = Date().addingTimeInterval(duration)
        startTimerSource()
        updateMenuBarTitle()
    }

    private func startTimerSource() {
        rescheduleTimerSource()
    }

    /// While the popover is open or the menu bar countdown is enabled we need
    /// one tick per second. Otherwise schedule a single wake-up at the finish
    /// time instead of waking the process 60 times a minute for nothing.
    /// Only rebuild the source when the required cadence actually changes.
    private func rescheduleTimerSource() {
        let desired: TimerSchedule?
        if !isPaused, let finishTime, phase != .idle {
            desired = (isPopoverVisible || showTimerInMenuBar)
                ? .ticking
                : .oneShot(finishTime)
        } else {
            desired = nil
        }

        if desired != nil, desired == scheduled, timer != nil {
            return
        }

        timer?.cancel()
        timer = nil
        scheduled = nil
        guard let desired else {
            return
        }

        let source = DispatchSource.makeTimerSource(queue: .main)
        switch desired {
        case .ticking:
            source.schedule(
                deadline: .now() + .seconds(1),
                repeating: .seconds(1),
                leeway: .milliseconds(250)
            )
        case .oneShot(let finishTime):
            let delay = max(finishTime.timeIntervalSinceNow, 0.05)
            source.schedule(
                deadline: .now() + delay,
                repeating: .never,
                leeway: .milliseconds(100)
            )
        }
        source.setEventHandler { [weak self] in
            self?.onTimerTick()
        }
        timer = source
        scheduled = desired
        source.resume()
    }

    private func cancelTimerSource() {
        timer?.cancel()
        timer = nil
        scheduled = nil
    }

    private func stopTimer() {
        cancelTimerSource()
        finishTime = nil
        timeLeft = 0
        totalDuration = 0
        pausedRemaining = 0
        isPaused = false
    }

    private func currentRemaining() -> TimeInterval {
        if isPaused {
            return max(pausedRemaining, 0)
        }
        if let finishTime {
            return max(finishTime.timeIntervalSinceNow, 0)
        }
        return max(timeLeft, 0)
    }

    private func onTimerTick() {
        // A one-shot source has just fired (or caught up after wake); mark it
        // spent so a retry arming it again is not mistaken for "unchanged".
        if case .oneShot = scheduled {
            scheduled = nil
        }
        guard !isPaused, let finishTime else {
            return
        }

        let remaining = finishTime.timeIntervalSinceNow

        // While the popover is closed, do not publish a new time value every
        // second. The menu bar title below is updated directly in AppKit and
        // the SwiftUI view is refreshed by `refreshTimeLeft()` on show.
        if isPopoverVisible {
            timeLeft = max(remaining, 0)
        }

        if showTimerInMenuBar {
            updateMenuBarTitle()
        }

        guard remaining <= 0 else {
            // A one-shot sleep timer can wake a hair early; re-arm it.
            if !isPopoverVisible && !showTimerInMenuBar {
                rescheduleTimerSource()
            }
            return
        }

        completedIntervalDuration = totalDuration

        // Cancel before changing state. A new timer is created by the state
        // handler for the next interval; keeping the old source alive would
        // create duplicate ticks (and duplicate transitions).
        stopTimer()

        if remaining < overrunTimeLimit {
            /*
             Ticks can be missed while the Mac sleeps. If an interval has been
             overrun by more than the limit, stop instead of starting a break
             that should have finished long ago.
             */
            stateMachine <-! .startStop
        } else {
            stateMachine <-! .timerFired
        }
    }

    /// Reflect the active phase in the menu bar glyph: plain tomato when
    /// idle, W while focusing, R/L during breaks, and pause bars inside the
    /// plain tomato while paused.
    private func refreshStatusIcon() {
        let name: NSImage.Name
        if phase == .idle {
            name = .idle
        } else if isPaused {
            name = .paused
        } else if phase == .work {
            name = .work
        } else {
            name = isLongRest ? .longRest : .shortRest
        }
        TBStatusItem.shared?.setIcon(name: name)
    }

    private func updateMenuBarTitle() {
        let title: String?
        if phase == .idle || !showTimerInMenuBar {
            title = nil
        } else {
            title = timeString
        }
        guard title != lastMenuBarTitle else {
            return
        }
        lastMenuBarTitle = title
        TBStatusItem.shared?.setTitle(title: title)
    }

    private var normalizedGoal: String? {
        let goal = sessionGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty else {
            return nil
        }
        return String(goal.prefix(80))
    }

    // MARK: - Helpers

    static func format(seconds: Int) -> String {
        let value = max(seconds, 0)
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
