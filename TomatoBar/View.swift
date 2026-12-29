import AppKit
import KeyboardShortcuts
import LaunchAtLogin
import SwiftUI

extension KeyboardShortcuts.Name {
    static let startStopTimer = Self("startStopTimer")
}

// MARK: - Palette

private enum TBPalette {
    static let focus = Color(red: 1.00, green: 0.36, blue: 0.27)
    static let focusDeep = Color(red: 0.90, green: 0.15, blue: 0.24)
    static let rest = Color(red: 0.20, green: 0.78, blue: 0.67)
    static let restDeep = Color(red: 0.13, green: 0.53, blue: 0.86)
    static let idle = Color(red: 0.78, green: 0.45, blue: 0.40)

    static func accent(for phase: TBStateMachineStates) -> Color {
        switch phase {
        case .idle:
            return idle
        case .work:
            return focus
        case .rest:
            return rest
        }
    }

    static func deepAccent(for phase: TBStateMachineStates) -> Color {
        switch phase {
        case .idle:
            return idle
        case .work:
            return focusDeep
        case .rest:
            return restDeep
        }
    }
}

private func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

enum TBAbout {
    static let projectURL = URL(string: "https://github.com/xianlihuang/TomatoBar")!

    static func credits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 2

        let credits = NSMutableAttributedString()
        func append(_ text: String, size: CGFloat, color: NSColor, link: URL? = nil) {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size),
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ]
            if let link {
                attributes[.link] = link
            }
            credits.append(NSAttributedString(string: text + "\n", attributes: attributes))
        }

        append(L("About.description"), size: 11, color: .secondaryLabelColor)
        append("", size: 5, color: .secondaryLabelColor)
        append(L("About.project"), size: 10, color: .secondaryLabelColor)
        append(projectURL.absoluteString, size: 11, color: .linkColor, link: projectURL)
        append("\(L("About.basedOn")) · \(L("About.license"))", size: 10, color: .tertiaryLabelColor)
        if credits.string.hasSuffix("\n") {
            credits.deleteCharacters(in: NSRange(location: credits.length - 1, length: 1))
        }
        return credits
    }

    static func present() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits(),
        ])
    }
}

// MARK: - Tabs

private enum PopoverTab: String, CaseIterable, Identifiable, Equatable {
    case intervals, settings, sounds

    var id: String { rawValue }

    var title: String {
        switch self {
        case .intervals:
            return L("TBPopoverView.intervals.label")
        case .settings:
            return L("TBPopoverView.settings.label")
        case .sounds:
            return L("TBPopoverView.sounds.label")
        }
    }

    var symbol: String {
        switch self {
        case .intervals:
            return "timer"
        case .settings:
            return "slider.horizontal.3"
        case .sounds:
            return "speaker.wave.2.fill"
        }
    }
}

// MARK: - Popover

struct TBPopoverView: View {
    @ObservedObject var timer: TBTimer
    var onClose: () -> Void

    @AppStorage("popoverActiveTab") private var activeTabRaw = PopoverTab.intervals.rawValue
    @Namespace private var tabNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let contentHeight: CGFloat = 172

    private var activeTab: PopoverTab {
        PopoverTab(rawValue: activeTabRaw) ?? .intervals
    }

    private var accent: Color {
        TBPalette.accent(for: timer.phase)
    }

    private var deepAccent: Color {
        TBPalette.deepAccent(for: timer.phase)
    }

    private var completedInSet: Int {
        min(timer.completedWorkIntervals, max(timer.workIntervalsInSet, 1))
    }

    private var phaseTitle: String {
        switch timer.phase {
        case .idle:
            return L("TBPopoverView.phase.idle")
        case .work:
            return L("TBPopoverView.phase.work")
        case .rest:
            return timer.isLongRest
                ? L("TBPopoverView.phase.longRest")
                : L("TBPopoverView.phase.shortRest")
        }
    }

    private var dialSubtitle: String {
        switch timer.phase {
        case .idle:
            return String.localizedStringWithFormat(
                L("TBPopoverView.idle.subtitle"),
                timer.workIntervalLength
            )
        case .work:
            return String.localizedStringWithFormat(
                L("TBPopoverView.session"),
                timer.sessionNumber,
                timer.workIntervalsInSet
            )
        case .rest:
            return timer.isLongRest
                ? L("TBPopoverView.rest.long.subtitle")
                : L("TBPopoverView.rest.subtitle")
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            timerCard
            tabBar
            tabContent
            footer
        }
        .padding(14)
        .frame(width: 320)
        .background(ambientGlow)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: timer.phase)
    }

    // MARK: Header card

    private var timerCard: some View {
        VStack(spacing: 12) {
            cardHeader
            dial
            sessionDots
            actionButtons
        }
        .padding(16)
        .background(alignment: .top) {
            Circle()
                .fill(accent.opacity(0.30))
                .frame(width: 190, height: 190)
                .blur(radius: 46)
                .offset(y: -28)
                .allowsHitTesting(false)
        }
        .glassEffect(
            .regular.tint(accent.opacity(0.10)),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.30), .white.opacity(0.015)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
    }

    private var cardHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)

            Text("TomatoBar")
                .font(.system(size: 13, weight: .semibold, design: .rounded))

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                Circle()
                    .fill(accent)
                    .frame(width: 5, height: 5)
                Text(phaseTitle.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background {
                Capsule(style: .continuous)
                    .fill(accent.opacity(0.13))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(accent.opacity(0.20), lineWidth: 0.5)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: timer.phase)
        }
    }

    // MARK: Dial

    private var dial: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.primary.opacity(0.075), lineWidth: 11)

            Circle()
                .trim(from: 0, to: timer.progress)
                .stroke(
                    AngularGradient(
                        colors: [accent.opacity(0.55), accent, deepAccent],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.opacity(0.35), radius: 7)
                .animation(reduceMotion ? nil : .smooth(duration: 0.55), value: timer.progress)

            VStack(spacing: 3) {
                Text(timer.timeString)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: timer.timeString)

                Text(dialSubtitle)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(width: 156, height: 156)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(phaseTitle))
        .accessibilityValue(Text("\(phaseTitle), \(timer.timeString), \(dialSubtitle)"))
    }

    // MARK: Session progress

    private var sessionDots: some View {
        HStack(spacing: 6) {
            ForEach(0 ..< max(timer.workIntervalsInSet, 1), id: \.self) { index in
                Circle()
                    .fill(index < completedInSet ? accent : Color.primary.opacity(0.12))
                    .frame(
                        width: index < completedInSet ? 7 : 6,
                        height: index < completedInSet ? 7 : 6
                    )
                    .animation(
                        reduceMotion ? nil : .snappy(duration: 0.3),
                        value: timer.completedWorkIntervals
                    )
            }

            Spacer(minLength: 8)

            Text("\(completedInSet)/\(timer.workIntervalsInSet)")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .frame(height: 10)
    }

    // MARK: Actions

    @ViewBuilder
    private var actionButtons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                switch timer.phase {
                case .idle:
                    Button(action: startStop) {
                        Label(L("TBPopoverView.start.label"), systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TBPalette.focus)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityHint(Text(L("TBPopoverView.start.hint")))

                case .work:
                    Button(action: startStop) {
                        Label(L("TBPopoverView.stop.label"), systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TBPalette.focus)
                    .keyboardShortcut(.defaultAction)

                case .rest:
                    Button(action: skipRest) {
                        Label(L("TBPopoverView.skipRest.label"), systemImage: "forward.end.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TBPalette.rest)
                    .keyboardShortcut(.defaultAction)

                    Button(action: startStop) {
                        Image(systemName: "stop.fill")
                            .frame(width: 18)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(L("TBPopoverView.stop.label")))
                }
            }
        }
        .controlSize(.large)
        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
    }

    // MARK: Tabs

    private var tabBar: some View {
        HStack(spacing: 3) {
            ForEach(PopoverTab.allCases) { tab in
                Button {
                    select(tab)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(activeTab == tab ? Color.primary : Color.secondary)
                .background {
                    if activeTab == tab {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(TBPalette.focus.opacity(0.16))
                            .matchedGeometryEffect(id: "selectedTab", in: tabNamespace)
                    }
                }
                .accessibilityAddTraits(activeTab == tab ? [.isSelected] : [])
            }
        }
        .padding(4)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var tabContent: some View {
        Group {
            switch activeTab {
            case .intervals:
                IntervalsView(timer: timer)
            case .settings:
                SettingsView(timer: timer)
            case .sounds:
                SoundsView(player: timer.player)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.contentHeight)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 16) {
            Button(action: showAbout) {
                Label(L("TBPopoverView.about.label"), systemImage: "info.circle")
            }
            .keyboardShortcut("a", modifiers: .command)

            Button(action: quit) {
                Label(L("TBPopoverView.quit.label"), systemImage: "power")
            }
            .keyboardShortcut("q", modifiers: .command)

            Spacer(minLength: 8)

            if let version = Self.appVersion {
                Text("v\(version)")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    private var ambientGlow: some View {
        RadialGradient(
            colors: [accent.opacity(0.13), .clear],
            center: .top,
            startRadius: 0,
            endRadius: 320
        )
        .allowsHitTesting(false)
    }

    // MARK: Actions

    private func startStop() {
        timer.startStop()
        onClose()
    }

    private func skipRest() {
        timer.skipRest()
        onClose()
    }

    private func select(_ tab: PopoverTab) {
        if reduceMotion {
            activeTabRaw = tab.rawValue
        } else {
            withAnimation(.snappy(duration: 0.28)) {
                activeTabRaw = tab.rawValue
            }
        }
    }

    private func showAbout() {
        TBAbout.present()
    }

    private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private static let appVersion = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String
}

// MARK: - Intervals

private struct IntervalsView: View {
    @ObservedObject var timer: TBTimer

    var body: some View {
        VStack(spacing: 0) {
            IntervalRow(
                symbol: "brain.head.profile",
                title: L("IntervalsView.workIntervalLength.label"),
                help: L("IntervalsView.workIntervalLength.help"),
                value: $timer.workIntervalLength,
                range: TBTimer.workIntervalRange,
                unit: L("IntervalsView.min")
            )
            RowDivider()
            IntervalRow(
                symbol: "cup.and.saucer.fill",
                title: L("IntervalsView.shortRestIntervalLength.label"),
                help: L("IntervalsView.shortRestIntervalLength.help"),
                value: $timer.shortRestIntervalLength,
                range: TBTimer.shortRestIntervalRange,
                unit: L("IntervalsView.min")
            )
            RowDivider()
            IntervalRow(
                symbol: "moon.stars.fill",
                title: L("IntervalsView.longRestIntervalLength.label"),
                help: L("IntervalsView.longRestIntervalLength.help"),
                value: $timer.longRestIntervalLength,
                range: TBTimer.longRestIntervalRange,
                unit: L("IntervalsView.min")
            )
            RowDivider()
            IntervalRow(
                symbol: "square.stack.3d.up.fill",
                title: L("IntervalsView.workIntervalsInSet.label"),
                help: L("IntervalsView.workIntervalsInSet.help"),
                value: $timer.workIntervalsInSet,
                range: TBTimer.workIntervalsInSetRange,
                unit: nil
            )
        }
        .tbContentCard()
    }
}

private struct IntervalRow: View {
    let symbol: String
    let title: String
    let help: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String?

    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(TBPalette.focus)
                .frame(width: 17)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.9)

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                StepButton(
                    symbol: "minus",
                    label: L("IntervalsView.decrease.label"),
                    isDisabled: value <= range.lowerBound
                ) {
                    adjust(by: -1)
                }

                TextField("", text: $text)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .focused($isEditing)
                    .frame(width: 30, height: 22)
                    .background {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isEditing ? TBPalette.focus.opacity(0.12) : Color.primary.opacity(0.055))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                TBPalette.focus.opacity(isEditing ? 0.7 : 0),
                                lineWidth: 1
                            )
                    }
                    .onSubmit {
                        commit()
                        isEditing = false
                    }
                    .onChange(of: text) { _, newValue in
                        let filtered = String(newValue.filter(\.isNumber).prefix(2))
                        if filtered != newValue {
                            text = filtered
                        }
                    }
                    .onChange(of: isEditing) { _, editing in
                        if editing {
                            DispatchQueue.main.async {
                                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                            }
                        } else {
                            commit()
                        }
                    }
                    .onChange(of: value) { _, newValue in
                        if !isEditing {
                            text = "\(newValue)"
                        }
                    }
                    .help(L("IntervalsView.value.hint"))
                    .accessibilityLabel(Text(title))
                    .accessibilityValue(Text("\(value) \(unit ?? "")"))

                StepButton(
                    symbol: "plus",
                    label: L("IntervalsView.increase.label"),
                    isDisabled: value >= range.upperBound
                ) {
                    adjust(by: 1)
                }
            }
            .accessibilityElement(children: .contain)

            Text(unit ?? "")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 26, alignment: .leading)
        }
        .frame(height: 38)
        .background(ScrollWheelCatcher { delta in
            adjust(by: delta)
        })
        .help(help)
        .onAppear {
            text = "\(value)"
        }
    }

    private func commit() {
        if let entered = Int(text) {
            value = min(max(entered, range.lowerBound), range.upperBound)
        }
        text = "\(value)"
    }

    private func adjust(by delta: Int) {
        let newValue = min(max(value + delta, range.lowerBound), range.upperBound)
        if newValue != value {
            value = newValue
        }
        text = "\(value)"
    }
}

/// Circular outline keeps the +/- affordances consistent with the round dial
/// and the round preview buttons, and stays crisp at small sizes.
private struct StepButton: View {
    let symbol: String
    let label: String
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(isHovering && !isDisabled ? TBPalette.focus : Color.primary.opacity(0.72))
                .frame(width: 20, height: 20)
                .contentShape(Circle())
                .background {
                    Circle()
                        .fill(
                            isHovering && !isDisabled
                                ? TBPalette.focus.opacity(0.16)
                                : Color.primary.opacity(0.065)
                        )
                }
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                }
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.35 : 1)
        .onHover { hovering in
            isHovering = hovering
        }
        .help(label)
        .accessibilityLabel(Text(label))
    }
}

/// Converts scroll-wheel input over the stepper into small, predictable ±1
/// steps. One notched wheel click is one step; a trackpad needs to travel
/// `preciseThreshold` points per step, momentum is ignored and steps are
/// rate-limited so values never race.
private struct ScrollWheelCatcher: NSViewRepresentable {
    let onStep: (Int) -> Void

    func makeNSView(context _: Context) -> ScrollWheelView {
        let view = ScrollWheelView()
        view.onStep = onStep
        return view
    }

    func updateNSView(_ nsView: ScrollWheelView, context _: Context) {
        nsView.onStep = onStep
    }

    static func dismantleNSView(_ nsView: ScrollWheelView, coordinator _: ()) {
        nsView.stopMonitoring()
    }
}

private final class ScrollWheelView: NSView {
    var onStep: ((Int) -> Void)?

    private var monitor: Any?
    private var accumulatedDelta: CGFloat = 0
    private var lastStepTime: TimeInterval = 0
    private let preciseThreshold: CGFloat = 16
    private let preciseCooldown: TimeInterval = 0.09
    private let wheelCooldown: TimeInterval = 0.03

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else {
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let window = self.window, event.window === window else {
                return event
            }
            let location = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(location) else {
                return event
            }
            self.handle(event)
            return nil
        }
    }

    func stopMonitoring() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func handle(_ event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime

        if event.hasPreciseScrollingDeltas {
            // Ignore momentum after the fingers leave the trackpad, and reset
            // the accumulator at gesture boundaries.
            if event.momentumPhase != [] || event.phase == .ended || event.phase == .cancelled {
                accumulatedDelta = 0
                return
            }

            accumulatedDelta += event.scrollingDeltaY
            guard abs(accumulatedDelta) >= preciseThreshold else {
                return
            }
            accumulatedDelta = 0
            guard now - lastStepTime >= preciseCooldown else {
                return
            }
            lastStepTime = now
            onStep?(event.scrollingDeltaY > 0 ? 1 : -1)
        } else {
            // A classic notched wheel sends one event per notch.
            guard event.scrollingDeltaY != 0, now - lastStepTime >= wheelCooldown else {
                return
            }
            lastStepTime = now
            onStep?(event.scrollingDeltaY > 0 ? 1 : -1)
        }
    }
}

// MARK: - Settings

private struct SettingsView: View {
    @ObservedObject var timer: TBTimer
    @ObservedObject private var launchAtLogin = LaunchAtLogin.observable

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "command")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TBPalette.focus)
                    .frame(width: 17)

                Text(L("SettingsView.shortcut.label"))
                    .font(.system(size: 12, weight: .medium))

                Spacer(minLength: 8)

                KeyboardShortcuts.Recorder(for: .startStopTimer) {
                    EmptyView()
                }
                .fixedSize()
                .controlSize(.small)
                .accessibilityLabel(Text(L("SettingsView.shortcut.label")))
            }
            .frame(height: 38)
            .help(L("SettingsView.shortcut.help"))

            RowDivider()

            ToggleRow(
                symbol: "moon.zzz.fill",
                title: L("SettingsView.stopAfterBreak.label"),
                help: L("SettingsView.stopAfterBreak.help"),
                isOn: $timer.stopAfterBreak
            )

            RowDivider()

            ToggleRow(
                symbol: "textformat.123",
                title: L("SettingsView.showTimerInMenuBar.label"),
                help: L("SettingsView.showTimerInMenuBar.help"),
                isOn: $timer.showTimerInMenuBar
            )

            RowDivider()

            ToggleRow(
                symbol: "power",
                title: L("SettingsView.launchAtLogin.label"),
                help: L("SettingsView.launchAtLogin.help"),
                isOn: $launchAtLogin.isEnabled
            )
        }
        .tbContentCard()
    }
}

private struct ToggleRow: View {
    let symbol: String
    let title: String
    let help: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TBPalette.focus)
                    .frame(width: 17)

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)

                Spacer(minLength: 8)
            }
        }
        .toggleStyle(.switch)
        .tint(TBPalette.focus)
        .frame(height: 38)
        .help(help)
    }
}

// MARK: - Sounds

private extension TBBackgroundSound {
    var title: String {
        switch self {
        case .ticking:
            return L("SoundsView.backgroundSound.ticking")
        case .rain:
            return L("SoundsView.backgroundSound.rain")
        case .waves:
            return L("SoundsView.backgroundSound.waves")
        case .wind:
            return L("SoundsView.backgroundSound.wind")
        }
    }
}

private struct SoundsView: View {
    @ObservedObject var player: TBPlayer

    var body: some View {
        VStack(spacing: 0) {
            SoundControlRow(
                symbol: "wind",
                title: L("SoundsView.startSound.label"),
                help: L("SoundsView.startSound.help"),
                isOn: $player.isWindupEnabled,
                volume: $player.windupVolume,
                isPreviewing: false,
                isPreviewDisabled: !player.isWindupEnabled || player.windupVolume <= 0
            ) {
                player.preview(.windup)
            }

            RowDivider()

            SoundControlRow(
                symbol: "bell.fill",
                title: L("SoundsView.endSound.label"),
                help: L("SoundsView.endSound.help"),
                isOn: $player.isDingEnabled,
                volume: $player.dingVolume,
                isPreviewing: false,
                isPreviewDisabled: !player.isDingEnabled || player.dingVolume <= 0
            ) {
                player.preview(.ding)
            }

            RowDivider()

            BackgroundSoundControl(player: player)
        }
        .tbContentCard()
    }
}

private struct SoundControlRow: View {
    let symbol: String
    let title: String
    let help: String
    @Binding var isOn: Bool
    @Binding var volume: Double
    let isPreviewing: Bool
    let isPreviewDisabled: Bool
    let preview: () -> Void

    private var volumeText: String {
        "\(Int((volume * 100).rounded()))%"
    }

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TBPalette.focus)
                    .frame(width: 17)

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)

                Spacer(minLength: 4)

                PreviewButton(isPreviewing: isPreviewing, action: preview)
                    .disabled(isPreviewDisabled)
                    .opacity(isPreviewDisabled ? 0.4 : 1)

                Toggle("", isOn: $isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(TBPalette.focus)
                    .accessibilityLabel(Text(title))
            }

            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 25, height: 1)

                Slider(value: $volume, in: 0 ... 2)
                    .controlSize(.mini)
                    .tint(TBPalette.focus)
                    .disabled(!isOn)
                    .opacity(isOn ? 1 : 0.38)
                    .accessibilityLabel(Text(title))

                Text(volumeText)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .frame(width: 30, alignment: .trailing)
                    .opacity(isOn ? 1 : 0.5)
            }
        }
        .padding(.vertical, 5)
        .help(help)
    }
}

private struct BackgroundSoundControl: View {
    @ObservedObject var player: TBPlayer

    private var isPreviewDisabled: Bool {
        player.isBackgroundPlaying
            || !player.isBackgroundSoundEnabled
            || player.backgroundVolume <= 0
    }

    private var volumeText: String {
        "\(Int((player.backgroundVolume * 100).rounded()))%"
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TBPalette.focus)
                    .frame(width: 17)

                Text(L("SoundsView.backgroundSound.label"))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)

                Spacer(minLength: 4)

                PreviewButton(isPreviewing: player.isPreviewingBackground) {
                    player.preview(.background)
                }
                .disabled(isPreviewDisabled)
                .opacity(isPreviewDisabled ? 0.4 : 1)

                Toggle("", isOn: $player.isBackgroundSoundEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(TBPalette.focus)
                    .accessibilityLabel(Text(L("SoundsView.backgroundSound.label")))
            }

            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 25, height: 1)

                Picker("", selection: $player.backgroundSound) {
                    ForEach(TBBackgroundSound.allCases) { sound in
                        Text(sound.title).tag(sound)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityLabel(Text(L("SoundsView.backgroundSound.label")))
            }

            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 25, height: 1)

                Slider(value: $player.backgroundVolume, in: 0 ... 2)
                    .controlSize(.mini)
                    .tint(TBPalette.focus)
                    .disabled(!player.isBackgroundSoundEnabled)
                    .opacity(player.isBackgroundSoundEnabled ? 1 : 0.38)
                    .accessibilityLabel(Text(L("SoundsView.backgroundSound.label")))

                Text(volumeText)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .frame(width: 30, alignment: .trailing)
                    .opacity(player.isBackgroundSoundEnabled ? 1 : 0.5)
            }
        }
        .padding(.vertical, 5)
        .help(L("SoundsView.backgroundSound.help"))
    }
}

private struct PreviewButton: View {
    let isPreviewing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPreviewing ? "stop.fill" : "play.fill")
                .font(.system(size: 8.5, weight: .bold))
                .frame(width: 18, height: 18)
                .background {
                    Circle()
                        .fill(Color.primary.opacity(0.06))
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(L("TBPopoverView.preview.label")))
    }
}

// MARK: - Shared pieces

private struct RowDivider: View {
    var body: some View {
        Divider()
            .opacity(0.35)
            .padding(.leading, 26)
    }
}

private extension View {
    func tbContentCard() -> some View {
        padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.thickMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                    }
            }
    }
}
