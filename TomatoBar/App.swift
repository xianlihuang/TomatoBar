import AppKit
import LaunchAtLogin
import SwiftUI


extension NSImage.Name {
    static let idle = Self("BarIconIdle")
    static let work = Self("BarIconWork")
    static let shortRest = Self("BarIconShortRest")
    static let longRest = Self("BarIconLongRest")
    static let paused = Self("BarIconPaused")
}

@main
struct TBApp: App {
    @NSApplicationDelegateAdaptor(TBStatusItem.self) private var appDelegate

    init() {
        LaunchAtLogin.migrateIfNeeded()
        logger.append(event: TBLogEventAppStart())
    }

    var body: some Scene {
        Settings {}
    }
}

final class TBStatusItem: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    static var shared: TBStatusItem?

    private static let pendingURLFileName = "pending-url.txt"
    private static let pendingURLDarwinName = "com.github.ivoronin.TomatoBar.pendingURL" as CFString

    private var secondaryInstance = false
    private var pendingURLString: String?

    private static let digitFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let titleAttributes: [NSAttributedString.Key: Any] = {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineHeightMultiple = 0.95
        paragraphStyle.alignment = .center
        return [
            .font: TBStatusItem.digitFont,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: NSColor.labelColor,
        ]
    }()

    private var popover: NSPopover?
    private var statusBarItem: NSStatusItem?
    private var timer: TBTimer?
    private var anchorObservers: [NSObjectProtocol] = []
    private var isAnchorSyncScheduled = false
    private var lastAnchorSyncFrame: CGRect?
    private var pendingShowAttempts: Int?

    func applicationWillFinishLaunching(_: Notification) {
        // Register before the app finishes launching so a URL that started it
        // (cold launch via `tomatobar://...`) is not dropped.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_: Notification) {
        // Two copies (for example an installed build plus a local one) would
        // create two identical menu bar icons, fight over global shortcuts
        // and show popovers anchored to the other copy's icon. Keep a single
        // instance: hand off URL commands to the running copy and exit.
        if let existing = NSRunningApplication
            .runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier })
        {
            secondaryInstance = true
            if let pending = pendingURLString {
                pendingURLString = nil
                forwardURLToPrimary(pending)
                finishSecondary()
                return
            }
            existing.activate(options: [.activateIgnoringOtherApps])
            // Stay alive briefly so a URL event that races with startup can
            // still be forwarded before this hidden duplicate exits.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                NSApp.terminate(nil)
            }
            return
        }

        TBStatusItem.shared = self
        configureStatusItem()
        configureTimer()

        if let pending = pendingURLString {
            pendingURLString = nil
            // The status item is not attached to the menu bar yet during
            // didFinishLaunching; wait one runloop turn before acting on a
            // launch URL such as `tomatobar://show`.
            DispatchQueue.main.async { [weak self] in
                self?.timer?.handleURL(pending)
            }
        }

        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            observer,
            { _, observer, _, _, _ in
                guard let observer else {
                    return
                }
                let instance = Unmanaged<TBStatusItem>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async {
                    instance.consumePendingURL()
                }
            },
            Self.pendingURLDarwinName,
            nil,
            .deliverImmediately
        )
    }

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        guard let urlString = event.forKeyword(AEKeyword(keyDirectObject))?.stringValue else {
            return
        }
        if secondaryInstance {
            forwardURLToPrimary(urlString)
            finishSecondary()
            return
        }
        if let timer {
            timer.handleURL(urlString)
        } else {
            pendingURLString = urlString
        }
    }

    private func pendingURLFileURL() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(Self.pendingURLFileName)
    }

    private func forwardURLToPrimary(_ urlString: String) {
        // Both copies share the same sandbox container, so leave the URL in a
        // file and poke the primary with a Darwin notification. Cross-process
        // distributed notifications are not delivered between two processes
        // with the same bundle identifier.
        guard (try? urlString.write(to: pendingURLFileURL(), atomically: true, encoding: .utf8)) != nil else {
            return
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(rawValue: Self.pendingURLDarwinName),
            nil,
            nil,
            true
        )
    }

    /// Give the primary instance a moment to consume the forwarded URL file
    /// before this short-lived duplicate exits.
    private func finishSecondary() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NSApp.terminate(nil)
        }
    }

    private func consumePendingURL() {
        let url = pendingURLFileURL()
        guard let urlString = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        try? FileManager.default.removeItem(at: url)
        timer?.handleURL(urlString)
    }

    func applicationWillTerminate(_: Notification) {
        timer?.shutdown()
    }

    // MARK: - Status item

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusBarItem = item

        guard let button = item.button else {
            return
        }

        button.imagePosition = .imageLeading
        button.imageScaling = .scaleProportionallyDown
        button.imageHugsTitle = true
        button.postsFrameChangedNotifications = true
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "TomatoBar"
        button.setAccessibilityLabel("TomatoBar")
        setIcon(name: .idle)
    }

    func setTitle(title: String?) {
        guard let button = statusBarItem?.button else {
            return
        }

        guard let title else {
            button.attributedTitle = NSAttributedString(string: "")
            button.setAccessibilityValue(nil)
            schedulePopoverAnchorSync()
            return
        }

        button.attributedTitle = NSAttributedString(
            string: " \(title)",
            attributes: Self.titleAttributes
        )
        button.setAccessibilityValue(title)
        schedulePopoverAnchorSync()
    }

    func setIcon(name: NSImage.Name) {
        guard let button = statusBarItem?.button else {
            return
        }

        let image = NSImage(named: name)
        image?.isTemplate = true
        button.image = image
    }

    // MARK: - Popover

    private func configureTimer() {
        timer = TBTimer()
    }

    /// The SwiftUI popover is created lazily. Building it at launch kept an
    /// offscreen hosting view alive (and animating) even if the user never
    /// opened the app.
    private func ensurePopover() -> Bool {
        if let popover, popover.contentViewController != nil {
            return true
        }
        guard let timer else {
            return false
        }

        let popover = self.popover ?? NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let rootView = TBPopoverView(timer: timer) { [weak self] in
            self?.closePopover(nil)
        }

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController

        // Let SwiftUI determine the height instead of hard-coding it. This
        // replaces the GeometryReader-based sizing workaround from older
        // versions and keeps the popover correct across localizations.
        hostingController.view.layoutSubtreeIfNeeded()
        var size = hostingController.preferredContentSize
        if size.width <= 0 || size.height <= 0 {
            // Only ask AppKit for a fitting size when SwiftUI did not provide
            // one; computing it eagerly forces a second layout pass on every
            // popover open.
            let fittingSize = hostingController.view.fittingSize
            if size.width <= 0 {
                size.width = max(fittingSize.width, 320)
            }
            if size.height <= 0 {
                size.height = max(fittingSize.height, 580)
            }
        }
        popover.contentSize = size

        self.popover = popover
        return true
    }

    func showPopover(_: AnyObject?) {
        guard let button = statusBarItem?.button, ensurePopover(), let popover, !popover.isShown else {
            return
        }

        // A launch URL can ask for the popover before the status item has
        // been attached to the menu bar (its window still has a zero frame).
        // Retry for a short while instead of silently failing.
        let windowFrame = button.window?.frame ?? .zero
        if windowFrame.height <= 0 || windowFrame.origin == .zero {
            if let attempts = pendingShowAttempts, attempts >= 30 {
                pendingShowAttempts = nil
                return
            }
            pendingShowAttempts = (pendingShowAttempts ?? 0) + 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.showPopover(nil)
            }
            return
        }
        pendingShowAttempts = nil

        // Setting `isPopoverVisible` already refreshes the published countdown.
        timer?.isPopoverVisible = true
        NSApp.activate(ignoringOtherApps: true)
        // The status item's width changes with the menu bar title, so make
        // sure the button has committed its final bounds before anchoring.
        button.window?.contentView?.layoutSubtreeIfNeeded()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        lastAnchorSyncFrame = button.window?.frame
        startAnchorObservation()
        let window = popover.contentViewController?.view.window
        window?.makeKey()
        // Do not let the first editable duration field grab focus (and show
        // its edit state) just because the popover opened.
        window?.makeFirstResponder(nil)
        DispatchQueue.main.async {
            window?.makeFirstResponder(nil)
        }
    }

    // MARK: - Popover anchor

    /// Keeps the popover arrow under the icon when the status item changes
    /// width or moves while the popover is open (starting/stopping the timer
    /// adds or removes the countdown text, other menu bar extras come and go,
    /// or the display configuration changes).
    private func startAnchorObservation() {
        stopAnchorObservation()
        guard let button = statusBarItem?.button else {
            return
        }
        lastAnchorSyncFrame = button.window?.frame
        let center = NotificationCenter.default
        button.postsFrameChangedNotifications = true
        anchorObservers.append(
            center.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: button,
                queue: .main
            ) { [weak self] _ in
                self?.schedulePopoverAnchorSync()
            }
        )
        if let window = button.window {
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                anchorObservers.append(
                    center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                        self?.schedulePopoverAnchorSync()
                    }
                )
            }
        }
    }

    private func stopAnchorObservation() {
        let center = NotificationCenter.default
        anchorObservers.forEach { center.removeObserver($0) }
        anchorObservers.removeAll()
        lastAnchorSyncFrame = nil
    }

    private func schedulePopoverAnchorSync() {
        guard popover?.isShown == true, !isAnchorSyncScheduled else {
            return
        }
        // The countdown title changes every second but its monospaced width
        // (and the status item frame) usually stays the same; skip the
        // popover layout round-trip when the anchor has not moved.
        let frame = statusBarItem?.button?.window?.frame
        if let frame, frame == lastAnchorSyncFrame {
            return
        }
        isAnchorSyncScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.isAnchorSyncScheduled = false
            self.syncPopoverAnchor()
        }
    }

    private func syncPopoverAnchor() {
        guard let popover, popover.isShown, let button = statusBarItem?.button else {
            return
        }
        let bounds = button.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            return
        }
        let frame = button.window?.frame
        if let frame, frame == lastAnchorSyncFrame {
            return
        }
        lastAnchorSyncFrame = frame
        button.window?.contentView?.layoutSubtreeIfNeeded()
        // Re-assigning the positioning rect makes NSPopover recompute its
        // on-screen position and arrow for the current status item geometry.
        popover.positioningRect = button.bounds
    }

    func closePopover(_ sender: AnyObject?) {
        popover?.performClose(sender)
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        if popover?.isShown == true {
            closePopover(sender)
        } else {
            showPopover(sender)
        }
    }

    @objc private func handleStatusItemClick(_ sender: AnyObject?) {
        let event = NSApp.currentEvent
        let isSecondaryClick = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        if isSecondaryClick {
            showQuickMenu()
        } else {
            togglePopover(sender)
        }
    }

    // MARK: - Quick menu

    private func showQuickMenu() {
        guard let button = statusBarItem?.button else {
            return
        }
        let menu = makeQuickMenu()
        statusBarItem?.menu = menu
        button.performClick(nil)
        statusBarItem?.menu = nil
    }

    private func makeQuickMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        guard let timer else {
            return menu
        }

        let isIdle = timer.phase == .idle
        let isRest = timer.phase == .rest

        if isRest {
            menu.addItem(
                menuItem(
                    title: L("Menu.skipRest"),
                    action: #selector(menuSkipRest(_:)),
                    symbol: "forward.end.fill"
                )
            )
        }

        if isIdle {
            menu.addItem(
                menuItem(
                    title: L("Menu.start"),
                    action: #selector(menuStartStop(_:)),
                    symbol: "play.fill"
                )
            )
        } else {
            menu.addItem(
                menuItem(
                    title: timer.isPaused ? L("Menu.resume") : L("Menu.pause"),
                    action: #selector(menuPauseResume(_:)),
                    symbol: timer.isPaused ? "play.fill" : "pause.fill"
                )
            )
            menu.addItem(
                menuItem(
                    title: L("Menu.stop"),
                    action: #selector(menuStartStop(_:)),
                    symbol: "stop.fill"
                )
            )
        }

        menu.addItem(.separator())

        menu.addItem(
            menuItem(
                title: L("Menu.extend"),
                action: #selector(menuExtend(_:)),
                symbol: "plus.circle",
                isEnabled: !isIdle
            )
        )
        menu.addItem(
            menuItem(
                title: L("Menu.shorten"),
                action: #selector(menuShorten(_:)),
                symbol: "minus.circle",
                isEnabled: !isIdle
            )
        )

        menu.addItem(.separator())

        menu.addItem(
            menuItem(
                title: popover?.isShown == true ? L("Menu.hide") : L("Menu.show"),
                action: #selector(menuTogglePopover(_:)),
                symbol: "macwindow"
            )
        )
        menu.addItem(
            menuItem(
                title: L("Menu.settings"),
                action: #selector(menuOpenSettings(_:)),
                symbol: "gear"
            )
        )
        menu.addItem(
            menuItem(
                title: L("Menu.about"),
                action: #selector(menuAbout(_:)),
                symbol: "info.circle"
            )
        )

        menu.addItem(.separator())

        menu.addItem(
            menuItem(
                title: L("Menu.quit"),
                action: #selector(menuQuit(_:)),
                symbol: "power"
            )
        )

        return menu
    }

    private func menuItem(
        title: String,
        action: Selector,
        symbol: String,
        isEnabled: Bool = true
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = isEnabled
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    @objc private func menuStartStop(_: Any?) {
        timer?.startStop()
    }

    @objc private func menuPauseResume(_: Any?) {
        timer?.togglePause()
    }

    @objc private func menuSkipRest(_: Any?) {
        timer?.skipRest()
    }

    @objc private func menuExtend(_: Any?) {
        timer?.extendTime()
    }

    @objc private func menuShorten(_: Any?) {
        timer?.shortenTime()
    }

    @objc private func menuTogglePopover(_ sender: AnyObject?) {
        togglePopover(sender)
    }

    @objc private func menuOpenSettings(_: Any?) {
        UserDefaults.standard.set(PopoverTab.settings.rawValue, forKey: "popoverActiveTab")
        if popover?.isShown != true {
            showPopover(nil)
        }
    }

    @objc private func menuAbout(_: Any?) {
        TBAbout.present()
    }

    @objc private func menuQuit(_: Any?) {
        NSApplication.shared.terminate(nil)
    }

    func popoverDidClose(_: Notification) {
        stopAnchorObservation()
        timer?.isPopoverVisible = false
        // A sound preview belongs to the popover; stop it as soon as the UI
        // that started it closes so the audio player is released right away.
        timer?.player.stopBackgroundPreview()

        // Release the SwiftUI hosting graph after the close animation. It is
        // recreated on the next open instead of being retained for the rest of
        // the process lifetime.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self,
                  self.timer?.isPopoverVisible != true,
                  self.popover?.isShown != true
            else {
                return
            }
            autoreleasepool {
                self.popover?.contentViewController = nil
                self.popover = nil
            }
            // SwiftUI/AppKit leave freed arenas resident after the hosting
            // graph is torn down. Ask malloc to return those pages to the OS
            // so an idle, closed popover settles close to the launch footprint.
            malloc_zone_pressure_relief(nil, 0)
        }
    }
}
