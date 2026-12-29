import AppKit
import Combine
import KeyboardShortcuts
import LaunchAtLogin
import SwiftUI

extension KeyboardShortcuts.Name {
    // Recommended defaults. Control-Option combinations are rarely claimed
    // by macOS or other apps, and three-key shortcuts (two modifiers plus a
    // key) are much less likely to be triggered by accident. The arrows for
    // extending and shortening mirror "more / less time".
    static let startStopTimer = Self(
        "startStopTimer",
        default: .init(.s, modifiers: [.control, .option])
    )
    static let pauseResumeTimer = Self(
        "pauseResumeTimer",
        default: .init(.p, modifiers: [.control, .option])
    )
    static let skipRestTimer = Self(
        "skipRestTimer",
        default: .init(.n, modifiers: [.control, .option])
    )
    static let extendTimer = Self(
        "extendTimer",
        default: .init(.rightArrow, modifiers: [.control, .option])
    )
    static let shortenTimer = Self(
        "shortenTimer",
        default: .init(.leftArrow, modifiers: [.control, .option])
    )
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

    /// Tinted ink for the lock-screen style countdown. Instead of near-black
    /// numerals, the digits use a deep, phase-matched gradient that sits
    /// comfortably with the glass card and the progress ring. Dark mode flips
    /// to a light tint so contrast stays high on dark glass.
    static func clockGradient(
        for phase: TBStateMachineStates,
        colorScheme: ColorScheme
    ) -> LinearGradient {
        let colors: [Color]
        if colorScheme == .dark {
            switch phase {
            case .idle:
                colors = [
                    Color(red: 0.98, green: 0.89, blue: 0.85),
                    Color(red: 0.93, green: 0.72, blue: 0.66),
                ]
            case .work:
                colors = [
                    Color(red: 1.00, green: 0.90, blue: 0.86),
                    Color(red: 1.00, green: 0.64, blue: 0.54),
                ]
            case .rest:
                colors = [
                    Color(red: 0.87, green: 0.99, blue: 0.96),
                    Color(red: 0.56, green: 0.92, blue: 0.86),
                ]
            }
        } else {
            switch phase {
            case .idle:
                colors = [
                    Color(red: 0.38, green: 0.21, blue: 0.18),
                    Color(red: 0.58, green: 0.33, blue: 0.29),
                ]
            case .work:
                colors = [
                    Color(red: 0.44, green: 0.10, blue: 0.13),
                    Color(red: 0.74, green: 0.21, blue: 0.18),
                ]
            case .rest:
                colors = [
                    Color(red: 0.06, green: 0.28, blue: 0.40),
                    Color(red: 0.08, green: 0.43, blue: 0.41),
                ]
            }
        }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

func L(_ key: String) -> String {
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

enum PopoverTab: String, CaseIterable, Identifiable, Equatable {
    case intervals, sounds, stats, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .intervals:
            return L("TBPopoverView.intervals.label")
        case .stats:
            return L("TBPopoverView.stats.label")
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
        case .stats:
            return "chart.bar.fill"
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
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @Namespace private var tabNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var stats = TBStatsStore()
    @State private var isShowingGuide = false

    private static let contentHeight: CGFloat = 212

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
        if timer.isPaused {
            return L("TBPopoverView.phase.paused")
        }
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
        .overlay {
            if isShowingGuide || !hasSeenOnboarding {
                TBGuideView(onDismiss: dismissGuide)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: timer.phase)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isShowingGuide || !hasSeenOnboarding)
        .onAppear {
            if activeTab == .stats {
                stats.reload()
            }
        }
        .onChange(of: activeTab) { _, tab in
            if tab == .stats {
                stats.reload()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .tbSessionsDidChange)) { _ in
            if activeTab == .stats {
                stats.reload()
            }
        }
    }

    // MARK: Header card

    private var timerCard: some View {
        VStack(spacing: 10) {
            cardHeader
            dialRow
            dialSubtitleText
            sessionDots
            actionButtons
        }
        .padding(16)
        // A plain radial gradient gives the same soft phase glow as the old
        // blurred circle without allocating an offscreen blur buffer.
        .background(alignment: .top) {
            RadialGradient(
                colors: [accent.opacity(0.24), accent.opacity(0.06), .clear],
                center: .top,
                startRadius: 0,
                endRadius: 150
            )
            .frame(width: 260, height: 230)
            .offset(y: -60)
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

    /// The +/- 5 minute controls sit like two round ears on top of the dial,
    /// echoing the classic three-circle silhouette. Each ear rests right
    /// against the 152 pt dial (center distance ≈ 94.6 pt vs. 76 + 19 = 95),
    /// 42° off vertical, so the rendered borders meet without overlapping.
    private var dialRow: some View {
        let earX: CGFloat = 63.3
        let earY: CGFloat = -66.3

        return ZStack {
            dial
                .offset(y: 4)

            TimeAdjustButton(
                title: "−5",
                unit: L("TBPopoverView.minutes.short"),
                label: L("TBPopoverView.shorten.label"),
                help: timer.phase == .idle
                    ? L("TBPopoverView.adjust.help")
                    : L("TBPopoverView.shorten.label"),
                accent: accent,
                isDisabled: timer.phase == .idle
            ) {
                timer.shortenTime()
            }
            .offset(x: -earX, y: earY)

            TimeAdjustButton(
                title: "+5",
                unit: L("TBPopoverView.minutes.short"),
                label: L("TBPopoverView.extend.label"),
                help: timer.phase == .idle
                    ? L("TBPopoverView.adjust.help")
                    : L("TBPopoverView.extend.label"),
                accent: accent,
                isDisabled: timer.phase == .idle
            ) {
                timer.extendTime()
            }
            .offset(x: earX, y: earY)
        }
        .frame(width: 166, height: 176)
    }

    private var dial: some View {
        CountdownDial(
            timer: timer,
            clock: timer.clock,
            phaseTitle: phaseTitle,
            dialSubtitle: dialSubtitle,
            accent: accent,
            deepAccent: deepAccent,
            colorScheme: colorScheme
        )
    }

    private var dialSubtitleText: some View {
        Text(dialSubtitle)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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
                    Button(action: togglePause) {
                        Label(
                            timer.isPaused
                                ? L("TBPopoverView.resume.label")
                                : L("TBPopoverView.pause.label"),
                            systemImage: timer.isPaused ? "play.fill" : "pause.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TBPalette.focus)
                    .keyboardShortcut(.defaultAction)

                    Button(action: startStop) {
                        Image(systemName: "stop.fill")
                            .frame(width: 18)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(L("TBPopoverView.stop.label")))

                case .rest:
                    Button(action: skipRest) {
                        Label(L("TBPopoverView.skipRest.label"), systemImage: "forward.end.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(TBPalette.rest)
                    .keyboardShortcut(.defaultAction)

                    Button(action: togglePause) {
                        Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                            .frame(width: 18)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel(
                        Text(
                            timer.isPaused
                                ? L("TBPopoverView.resume.label")
                                : L("TBPopoverView.pause.label")
                        )
                    )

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
            case .stats:
                StatsView(store: stats)
            case .settings:
                SettingsView(timer: timer) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        isShowingGuide = true
                    }
                }
            case .sounds:
                SoundsView(player: timer.player)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.contentHeight)
    }

    // MARK: Footer

    /// Version stays as a quiet marker on the left; the two actions sit on
    /// the right where macOS popovers conventionally place them.
    private var footer: some View {
        HStack(spacing: 4) {
            if let version = Self.appVersion {
                Text("v\(version)")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 4)
            }

            Spacer(minLength: 8)

            FooterButton(
                title: L("TBPopoverView.about.label"),
                symbol: "info.circle",
                shortcut: "a"
            ) {
                showAbout()
            }

            FooterButton(
                title: L("TBPopoverView.quit.label"),
                symbol: "power",
                shortcut: "q"
            ) {
                quit()
            }
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .frame(height: 26)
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

    private func togglePause() {
        timer.togglePause()
    }

    private func dismissGuide() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            hasSeenOnboarding = true
            isShowingGuide = false
        }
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

// MARK: - Countdown dial

/// The only part of the popover that follows the once-per-second clock. By
/// observing `TBTimerClock` instead of `TBTimer`, a running countdown
/// refreshes just this small subtree rather than every tab and control.
private struct CountdownDial: View {
    let timer: TBTimer
    @ObservedObject var clock: TBTimerClock
    let phaseTitle: String
    let dialSubtitle: String
    let accent: Color
    let deepAccent: Color
    let colorScheme: ColorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lineWidth: CGFloat = 11
        let progress = min(max(timer.progress, 0), 1)
        // Round caps soften both ends of the arc. Because a round cap adds
        // half a line width beyond the trimmed path, fade the arc in over
        // the first couple of percent instead of showing a full-size dot
        // during the very first second.
        let fadeIn = progress > 0 ? min(1, progress / 0.02) : 0

        return ZStack {
            // Both rings use the same inset and stroke width so the progress
            // arc sits exactly on the track instead of being 5.5 pt larger.
            Circle()
                .inset(by: lineWidth / 2)
                .stroke(Color.primary.opacity(0.085), lineWidth: lineWidth)

            // Elapsed time fills the ring clockwise from 12 o'clock. The
            // full-circle gradient keeps the colour continuous as the arc
            // grows, and the rounded caps match the rounded numerals.
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(
                        colors: [accent, deepAccent, accent],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .opacity(fadeIn)

            // Lock-screen style clock: large rounded numerals with a subtle
            // phase-tinted gradient and tight tracking.
            Text(timer.timeString)
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .monospacedDigit()
                .kerning(-1)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 126)
                .foregroundStyle(
                    TBPalette.clockGradient(for: timer.phase, colorScheme: colorScheme)
                )
                .shadow(color: accent.opacity(0.22), radius: 2, y: 1)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: timer.timeString)
        }
        .frame(width: 152, height: 152)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(phaseTitle))
        .accessibilityValue(Text("\(phaseTitle), \(timer.timeString), \(dialSubtitle)"))
    }
}

// MARK: - Intervals

private struct IntervalsView: View {
    @ObservedObject var timer: TBTimer
    @FocusState private var goalFocused: Bool

    private var presetBinding: Binding<TBTimerPreset> {
        Binding(
            get: { timer.selectedPreset },
            set: { preset in
                if preset != .custom {
                    timer.selectPreset(preset)
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TBPalette.focus)
                    .frame(width: 17)

                Text(L("IntervalsView.preset.label"))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .layoutPriority(1)

                Spacer(minLength: 0)

                Picker("", selection: presetBinding) {
                    ForEach(TBTimerPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 200)
                .accessibilityLabel(Text(L("IntervalsView.preset.label")))
            }
            .frame(height: 38)
            .help(L("IntervalsView.preset.help"))

            RowDivider()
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
            RowDivider()

            HStack(spacing: 8) {
                Image(systemName: "target")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TBPalette.focus)
                    .frame(width: 17)

                Text(L("IntervalsView.goal.label"))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                TextField(
                    "",
                    text: $timer.sessionGoal,
                    prompt: Text(L("IntervalsView.goal.placeholder"))
                        .foregroundStyle(.tertiary)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .multilineTextAlignment(.trailing)
                .focused($goalFocused)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(goalFocused ? TBPalette.focus.opacity(0.12) : Color.primary.opacity(0.055))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(TBPalette.focus.opacity(goalFocused ? 0.7 : 0), lineWidth: 1)
                }
                .onSubmit {
                    goalFocused = false
                }
                .onChange(of: timer.sessionGoal) { _, newValue in
                    if newValue.count > 80 {
                        timer.sessionGoal = String(newValue.prefix(80))
                    }
                }
                .accessibilityLabel(Text(L("IntervalsView.goal.label")))
            }
            .frame(height: 38)
            .help(L("IntervalsView.goal.help"))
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
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment:
                            adjust(by: 1)
                        case .decrement:
                            adjust(by: -1)
                        @unknown default:
                            break
                        }
                    }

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
    var onShowGuide: () -> Void
    @ObservedObject private var launchAtLogin = LaunchAtLogin.observable
    @State private var showResetAlert = false

    var body: some View {
        TBThinScrollView(trailingGutter: 18) {
            VStack(spacing: 0) {
                ShortcutRow(
                    symbol: "command",
                    title: L("SettingsView.shortcut.startStop"),
                    name: .startStopTimer
                )
                RowDivider()
                ShortcutRow(
                    symbol: "pause.circle",
                    title: L("SettingsView.shortcut.pauseResume"),
                    name: .pauseResumeTimer
                )
                RowDivider()
                ShortcutRow(
                    symbol: "forward.end",
                    title: L("SettingsView.shortcut.skipRest"),
                    name: .skipRestTimer
                )
                RowDivider()
                ShortcutRow(
                    symbol: "plus.circle",
                    title: L("SettingsView.shortcut.extend"),
                    name: .extendTimer
                )
                RowDivider()
                ShortcutRow(
                    symbol: "minus.circle",
                    title: L("SettingsView.shortcut.shorten"),
                    name: .shortenTimer
                )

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

                RowDivider()

                Button {
                    onShowGuide()
                } label: {
                    SettingsActionRow(
                        symbol: "questionmark.circle",
                        title: L("SettingsView.guide.label"),
                        tint: TBPalette.focus
                    )
                }
                .buttonStyle(.plain)
                .help(L("SettingsView.guide.help"))

                RowDivider()

                Button {
                    showResetAlert = true
                } label: {
                    SettingsActionRow(
                        symbol: "arrow.counterclockwise",
                        title: L("SettingsView.reset.label"),
                        tint: .red
                    )
                }
                .buttonStyle(.plain)
                .help(L("SettingsView.reset.help"))
            }
            .padding(.vertical, 4)
        }
        .tbContentCard()
        .alert(L("SettingsView.reset.title"), isPresented: $showResetAlert) {
            Button(L("SettingsView.reset.cancel"), role: .cancel) {}
            Button(L("SettingsView.reset.confirm"), role: .destructive) {
                resetAll()
            }
        } message: {
            Text(L("SettingsView.reset.message"))
        }
    }

    private func resetAll() {
        timer.resetSettings()
        launchAtLogin.isEnabled = false
    }
}

private struct ShortcutRow: View {
    let symbol: String
    let title: String
    let name: KeyboardShortcuts.Name

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(TBPalette.focus)
                .frame(width: 17)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 6)

            ShortcutRecorderField(name: name, label: title)
                .frame(width: 100, height: 22)
        }
        .frame(height: 34)
        .help(L("SettingsView.shortcut.help"))
    }
}

/// Shared session that pauses TomatoBar's global shortcuts while any
/// shortcut field is recording. They are unregistered through the key
/// release that ends the recording too, so assigning a combination can
/// never trigger the running timer or another action.
private final class ShortcutRecordingSession {
    static let shared = ShortcutRecordingSession()

    static let shortcutNames: [KeyboardShortcuts.Name] = [
        .startStopTimer,
        .pauseResumeTimer,
        .skipRestTimer,
        .extendTimer,
        .shortenTimer
    ]

    private weak var activeRecorder: ShortcutRecorderView?
    private var shortcutsSuspended = false
    private var resumeWorkItem: DispatchWorkItem?

    func begin(_ recorder: ShortcutRecorderView) {
        if let active = activeRecorder, active !== recorder {
            active.cancelRecording()
        }
        activeRecorder = recorder
        resumeWorkItem?.cancel()
        resumeWorkItem = nil
        KeyboardShortcuts.disable(Self.shortcutNames)
        shortcutsSuspended = true
    }

    func end(_ recorder: ShortcutRecorderView) {
        guard activeRecorder === recorder else {
            return
        }
        activeRecorder = nil
        // A newly captured shortcut was registered by `setShortcut` while
        // the key was still down. Unregister everything again and restore the
        // global shortcuts shortly after the keys have been released.
        KeyboardShortcuts.disable(Self.shortcutNames)
        shortcutsSuspended = true
        resumeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.activeRecorder == nil, self.shortcutsSuspended else {
                return
            }
            self.resumeWorkItem = nil
            self.shortcutsSuspended = false
            KeyboardShortcuts.enable(Self.shortcutNames)
        }
        resumeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    func restoreImmediatelyIfIdle() {
        guard activeRecorder == nil, shortcutsSuspended else {
            return
        }
        resumeWorkItem?.cancel()
        resumeWorkItem = nil
        shortcutsSuspended = false
        KeyboardShortcuts.enable(Self.shortcutNames)
    }
}

/// A compact shortcut recorder styled like the rest of the settings card.
/// Recording is driven by local event monitors instead of `NSSearchField`,
/// so the first click always starts capturing, the hint disappears while
/// waiting for a new combination, and existing shortcuts stay inactive.
private struct ShortcutRecorderField: NSViewRepresentable {
    let name: KeyboardShortcuts.Name
    let label: String

    func makeNSView(context: Context) -> ShortcutRecorderView {
        ShortcutRecorderView(
            name: name,
            label: label,
            placeholder: L("SettingsView.shortcut.placeholder")
        )
    }

    func updateNSView(_ nsView: ShortcutRecorderView, context: Context) {
        nsView.update(name: name, label: label)
    }
}

private final class ShortcutRecorderView: NSView {
    private enum RecordingResult {
        case cancel
        case commit(KeyboardShortcuts.Shortcut?)
    }

    private var name: KeyboardShortcuts.Name
    private var placeholderText: String
    private var shortcut: KeyboardShortcuts.Shortcut?
    private var isRecording = false
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var clickMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var changeObserver: NSObjectProtocol?
    private var pendingModifiersText = ""

    private static let focusColor = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.27, alpha: 1)

    private static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    private static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90
    ]

    private static let fillColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.10, alpha: 1)
            : NSColor(white: 1.0, alpha: 0.65)
    }

    private static let borderColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.16)
            : NSColor(white: 0.0, alpha: 0.12)
    }

    init(name: KeyboardShortcuts.Name, label: String, placeholder: String) {
        self.name = name
        self.placeholderText = placeholder
        self.shortcut = KeyboardShortcuts.getShortcut(for: name)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        updateAccessibilityValue()

        changeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("KeyboardShortcuts_shortcutByNameDidChange"),
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self,
                  let changedName = notification.userInfo?["name"] as? KeyboardShortcuts.Name,
                  changedName == self.name
            else {
                return
            }
            self.shortcut = KeyboardShortcuts.getShortcut(for: self.name)
            self.updateAccessibilityValue()
            self.needsDisplay = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeMonitors()
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
        if isRecording {
            ShortcutRecordingSession.shared.end(self)
        }
        ShortcutRecordingSession.shared.restoreImmediatelyIfIdle()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 100, height: 22)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, isRecording {
            finishRecording(.cancel)
        }
    }

    func update(name: KeyboardShortcuts.Name, label: String) {
        setAccessibilityLabel(label)
        guard name != self.name else {
            return
        }
        if isRecording {
            finishRecording(.cancel)
        }
        self.name = name
        shortcut = KeyboardShortcuts.getShortcut(for: name)
        updateAccessibilityValue()
        needsDisplay = true
    }

    func cancelRecording() {
        if isRecording {
            finishRecording(.cancel)
        }
    }

    // MARK: Recording

    override func mouseDown(with event: NSEvent) {
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        if let window, !window.isKeyWindow {
            window.makeKey()
        }
        guard !isRecording else {
            return
        }
        startRecording()
    }

    private func startRecording() {
        isRecording = true
        ShortcutRecordingSession.shared.begin(self)
        needsDisplay = true
        updateAccessibilityValue()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else {
                return event
            }
            return self.handleKeyDown(event)
        }

        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.updatePendingModifiers(event.modifierFlags)
            return event
        }

        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else {
                return event
            }
            if let window = self.window, event.window === window {
                let point = self.convert(event.locationInWindow, from: nil)
                if self.bounds.contains(point) {
                    return nil
                }
                self.finishRecording(.cancel)
            }
            return event
        }

        if let window {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: nil
            ) { [weak self] _ in
                self?.finishRecording(.cancel)
            }
        }
    }

    private func updatePendingModifiers(_ flags: NSEvent.ModifierFlags) {
        guard isRecording else {
            return
        }
        let active = flags.intersection([.control, .option, .shift, .command])
        let text = active.ks_symbolicRepresentation
        guard text != pendingModifiersText else {
            return
        }
        pendingModifiersText = text
        needsDisplay = true
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        let actionModifiers = modifiers.intersection([.command, .control, .option])

        // Pressing a modifier alone is normal while building a 2-3 key
        // combination; ignore it here (flagsChanged draws the live preview).
        if Self.modifierKeyCodes.contains(event.keyCode) {
            return nil
        }

        if actionModifiers.isEmpty, modifiers.subtracting([.shift]).isEmpty {
            switch event.keyCode {
            case 53: // Escape
                finishRecording(.cancel)
                return nil
            case 51, 117: // Delete / forward delete
                finishRecording(.commit(nil))
                return nil
            case 48: // Tab
                finishRecording(.cancel)
                return nil
            default:
                break
            }
        }

        let isFunctionKey = Self.functionKeyCodes.contains(event.keyCode)
        guard !actionModifiers.isEmpty || isFunctionKey,
              let shortcut = KeyboardShortcuts.Shortcut(event: event)
        else {
            NSSound.beep()
            return nil
        }

        finishRecording(.commit(shortcut))
        return nil
    }

    private func finishRecording(_ result: RecordingResult) {
        guard isRecording else {
            return
        }
        isRecording = false
        pendingModifiersText = ""
        removeMonitors()

        switch result {
        case .cancel:
            break
        case .commit(let newShortcut):
            // A combination can only drive one action: if another row already
            // uses it, clear that row so pressing the keys never triggers two
            // things at once.
            if let newShortcut {
                for other in ShortcutRecordingSession.shortcutNames where other != name {
                    if KeyboardShortcuts.getShortcut(for: other) == newShortcut {
                        KeyboardShortcuts.setShortcut(nil, for: other)
                    }
                }
            }
            KeyboardShortcuts.setShortcut(newShortcut, for: name)
            shortcut = newShortcut
        }
        // Do this after saving: `setShortcut` registers the new combination
        // immediately, so the session must unregister it again before the
        // matching key release can fire it.
        ShortcutRecordingSession.shared.end(self)
        updateAccessibilityValue()
        needsDisplay = true
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
        }
        flagsMonitor = nil
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
        clickMonitor = nil
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        resignObserver = nil
    }

    private func updateAccessibilityValue() {
        if isRecording {
            setAccessibilityValue("")
        } else if let shortcut {
            setAccessibilityValue("\(shortcut)")
        } else {
            setAccessibilityValue("")
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)

        Self.fillColor.setFill()
        path.fill()

        if isRecording {
            Self.focusColor.setStroke()
            path.lineWidth = 1.4
        } else {
            Self.borderColor.setStroke()
            path.lineWidth = 0.75
        }
        path.stroke()

        let text: String
        if isRecording {
            // Hide the idle hint while waiting for a new combination. As
            // modifier keys go down, preview them (e.g. "⌃⌥") so it is clear
            // that 2-3 key combinations are being captured.
            text = pendingModifiersText.isEmpty
                ? (shortcut.map { "\($0)" } ?? "")
                : pendingModifiersText
        } else if let shortcut {
            text = "\(shortcut)"
        } else {
            text = placeholderText
        }
        guard !text.isEmpty else {
            return
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let hasShortcut = shortcut != nil
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: hasShortcut ? NSColor.labelColor : NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
        )
        let textHeight = attributed.size().height
        let textRect = NSRect(
            x: 5,
            y: (bounds.height - textHeight) / 2,
            width: bounds.width - 10,
            height: textHeight
        )
        attributed.draw(in: textRect)
    }
}

private struct SettingsActionRow: View {
    let symbol: String
    let title: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 17)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .frame(height: 34)
        .contentShape(Rectangle())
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
        case .stream:
            return L("SoundsView.backgroundSound.stream")
        case .forest:
            return L("SoundsView.backgroundSound.forest")
        case .fire:
            return L("SoundsView.backgroundSound.fire")
        case .storm:
            return L("SoundsView.backgroundSound.storm")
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
    let isPreviewing: Bool
    let isPreviewDisabled: Bool
    let preview: () -> Void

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
        .frame(height: 38)
        .help(help)
    }
}

private struct BackgroundSoundControl: View {
    @ObservedObject var player: TBPlayer

    private var isPreviewDisabled: Bool {
        player.isBackgroundActivelyPlaying
            || !player.isBackgroundSoundEnabled
            || player.backgroundVolume <= 0
    }

    var body: some View {
        VStack(spacing: 5) {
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
            .frame(height: 38)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 5),
                    count: 4
                ),
                spacing: 5
            ) {
                ForEach(TBBackgroundSound.allCases) { sound in
                    SoundChip(
                        title: sound.title,
                        isSelected: player.backgroundSound == sound
                    ) {
                        selectSound(sound)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(L("SoundsView.backgroundSound.label")))
        }
        .padding(.bottom, 8)
        .help(L("SoundsView.backgroundSound.help"))
    }

    private func selectSound(_ sound: TBBackgroundSound) {
        if player.backgroundSound == sound {
            // Tapping the selected chip replays a short preview while idle or
            // paused; during an active focus it simply keeps playing.
            player.previewSelectedBackgroundIfIdle()
            return
        }
        player.backgroundSound = sound
        // Switching while a preview is already running is resumed by the
        // player itself; otherwise start a preview for the new choice.
        if !player.isPreviewingBackground {
            player.previewSelectedBackgroundIfIdle()
        }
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

// MARK: - Time adjust

private struct TimeAdjustButton: View {
    let title: String
    let unit: String
    let label: String
    let help: String
    let accent: Color
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button {
            guard !isDisabled else {
                return
            }
            action()
        } label: {
            VStack(spacing: -1) {
                Text(title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 6.5, weight: .semibold, design: .rounded))
                    .opacity(0.78)
            }
            .foregroundStyle(
                isHovering && !isDisabled ? Color.white : Color.primary.opacity(0.88)
            )
            .frame(width: 38, height: 38)
            .contentShape(Circle())
            .background {
                // A softly blurred rim and a slightly feathered fill give the
                // ear buttons a diffused outer contour instead of a crisp
                // ring that competes with the dial underneath.
                ZStack {
                    Circle()
                        .fill(
                            isHovering && !isDisabled
                                ? accent
                                : accent.opacity(isDisabled ? 0.12 : 0.20)
                        )
                        .blur(radius: isHovering && !isDisabled ? 0.4 : 0.9)

                    Circle()
                        .stroke(
                            isHovering && !isDisabled
                                ? accent
                                : accent.opacity(isDisabled ? 0.32 : 0.52),
                            lineWidth: isHovering && !isDisabled ? 2.0 : 1.4
                        )
                        .blur(radius: isHovering && !isDisabled ? 1.2 : 1.6)
                }
            }
            .shadow(
                color: accent.opacity(isHovering && !isDisabled ? 0.42 : 0.14),
                radius: isHovering && !isDisabled ? 6 : 2.5,
                y: 1
            )
        }
        .buttonStyle(.plain)
        // Keep the button interactive so hover feedback works even while the
        // timer is idle; the action itself is guarded above.
        .opacity(isDisabled ? 0.8 : 1)
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.snappy(duration: 0.16), value: isHovering)
        .help(help)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Sound chip

private struct SoundChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.78))
                .background {
                    Capsule(style: .continuous)
                        .fill(isSelected ? TBPalette.focus : Color.primary.opacity(0.07))
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.clear : Color.primary.opacity(0.08),
                            lineWidth: 0.5
                        )
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Stats

private struct StatsView: View {
    @ObservedObject var store: TBStatsStore

    private var summary: TBStatsSummary {
        store.summary
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                StatTile(
                    title: L("Stats.today"),
                    value: String(format: L("Stats.count"), summary.todayCount),
                    detail: durationText(summary.todaySeconds)
                )
                StatTile(
                    title: L("Stats.week"),
                    value: String(format: L("Stats.count"), summary.weekCount),
                    detail: durationText(summary.weekSeconds)
                )
                StatTile(
                    title: L("Stats.streak"),
                    value: String(format: L("Stats.days"), summary.streakDays),
                    detail: L("Stats.streak.detail")
                )
            }
            .padding(.vertical, 8)

            RowDivider()

            if summary.recent.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text(L("Stats.empty"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TBThinScrollView(trailingGutter: 14, indicatorInset: 10) {
                    VStack(spacing: 0) {
                        ForEach(Array(summary.recent.enumerated()), id: \.element.id) { index, session in
                            if index > 0 {
                                RowDivider()
                            }
                            RecentSessionRow(session: session)
                        }
                    }
                }
            }
        }
        .tbContentCard()
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 {
            return String(format: L("Stats.minutes"), minutes)
        }
        let hours = minutes / 60
        let remainder = minutes % 60
        if remainder == 0 {
            return String(format: L("Stats.hours"), hours)
        }
        return String(format: L("Stats.hoursMinutes"), hours, remainder)
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(detail)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(TBPalette.focus.opacity(0.08))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(TBPalette.focus.opacity(0.12), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RecentSessionRow: View {
    let session: TBRecentSession

    private var dateText: String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(session.date) {
            day = L("Stats.date.today")
        } else if calendar.isDateInYesterday(session.date) {
            day = L("Stats.date.yesterday")
        } else {
            day = session.date.formatted(.dateTime.month().day())
        }
        let time = session.date.formatted(date: .omitted, time: .shortened)
        return "\(day) \(time)"
    }

    private var durationText: String {
        let minutes = Int((session.duration / 60).rounded())
        if minutes < 60 {
            return String(format: L("Stats.minutes"), minutes)
        }
        let hours = minutes / 60
        let remainder = minutes % 60
        if remainder == 0 {
            return String(format: L("Stats.hours"), hours)
        }
        return String(format: L("Stats.hoursMinutes"), hours, remainder)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(TBPalette.focus.opacity(0.85))

            VStack(alignment: .leading, spacing: 1) {
                Text(session.goal ?? L("Stats.defaultGoal"))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .lineLimit(1)
                Text(dateText)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(durationText)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(height: 30)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Welcome guide

private struct TBGuideView: View {
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(TBPalette.focus)
                Text(L("Guide.title"))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Text(L("Guide.subtitle"))
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                GuideStep(symbol: "slider.horizontal.3", text: L("Guide.step1"))
                GuideStep(symbol: "play.circle.fill", text: L("Guide.step2"))
                GuideStep(symbol: "waveform", text: L("Guide.step3"))
                GuideStep(symbol: "command", text: L("Guide.step4"))
            }

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Label(L("Guide.start"), systemImage: "arrow.right.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(TBPalette.focus)
            .controlSize(.large)
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .keyboardShortcut(.defaultAction)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Rectangle()
                .fill(.regularMaterial)
                .overlay(TBPalette.focus.opacity(0.05))
        }
        .accessibilityElement(children: .contain)
    }
}

private struct GuideStep: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(TBPalette.focus)
                .frame(width: 20, height: 20)
                .background {
                    Circle()
                        .fill(TBPalette.focus.opacity(0.13))
                }

            Text(text)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.primary.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
        }
    }
}

// MARK: - Shared pieces

private struct FooterButton: View {
    let title: String
    let symbol: String
    let shortcut: KeyEquivalent
    let action: () -> Void

    @State private var isHovering = false

    private var shortcutText: String {
        "⌘\(String(shortcut.character).uppercased())"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .lineLimit(1)
                Text(verbatim: shortcutText)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .frame(height: 14)
                    .background {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(isHovering ? 0.10 : 0.06))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .fixedSize()
            }
            .foregroundStyle(isHovering ? Color.primary : Color.secondary)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(isHovering ? 0.08 : 0))
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut, modifiers: .command)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("\(title) (\(shortcutText))")
        .accessibilityLabel(Text("\(title), \(shortcutText)"))
    }
}

private struct RowDivider: View {
    var body: some View {
        Divider()
            .opacity(0.35)
            .padding(.leading, 26)
    }
}

// MARK: - Thin scroll view

private struct TBScrollGeometrySnapshot: Equatable {
    var offset: CGFloat = 0
    var contentHeight: CGFloat = 0
    var viewportHeight: CGFloat = 0
}

/// A vertical scroll view with a consistent, thin capsule indicator.
///
/// The system scroll indicator switches between the slim overlay style and
/// the wide legacy style (with a visible track/groove) depending on the
/// pointing device and the "Show scroll bars" preference. That made the
/// settings page change appearance while in use. This view hides the system
/// indicator and draws its own overlay capsule, so it always looks the same
/// and never covers the trailing controls.
private struct TBThinScrollView<Content: View>: View {
    var trailingGutter: CGFloat = 18
    var indicatorInset: CGFloat = 12
    @ViewBuilder var content: () -> Content

    // The indicator state lives in a small reference type observed only by
    // the indicator overlay. Scrolling therefore redraws just the capsule,
    // not the scroll view's content closure (settings / stats pages).
    @State private var indicatorModel = TBScrollIndicatorModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content()
        }
        .scrollIndicators(.hidden)
        .contentMargins(.trailing, trailingGutter, for: .scrollContent)
        .onScrollGeometryChange(for: TBScrollGeometrySnapshot.self) { geometry in
            TBScrollGeometrySnapshot(
                offset: max(0, geometry.contentOffset.y + geometry.contentInsets.top),
                contentHeight: geometry.contentSize.height,
                viewportHeight: geometry.containerSize.height
            )
        } action: { _, newValue in
            indicatorModel.update(
                offset: newValue.offset,
                contentHeight: newValue.contentHeight,
                viewportHeight: newValue.viewportHeight
            )
        }
        .overlay(alignment: .trailing) {
            TBScrollIndicator(model: indicatorModel, inset: indicatorInset)
        }
    }
}

private final class TBScrollIndicatorModel: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published var contentHeight: CGFloat = 0
    @Published var viewportHeight: CGFloat = 0
    @Published var isVisible = false

    private var hideGeneration = 0

    func update(offset newOffset: CGFloat, contentHeight newContentHeight: CGFloat, viewportHeight newViewportHeight: CGFloat) {
        if abs(contentHeight - newContentHeight) > 0.5 {
            contentHeight = newContentHeight
        }
        if abs(viewportHeight - newViewportHeight) > 0.5 {
            viewportHeight = newViewportHeight
        }
        guard abs(newOffset - offset) > 0.5 else {
            return
        }
        offset = newOffset
        reveal()
    }

    private func reveal() {
        hideGeneration &+= 1
        let generation = hideGeneration
        if !isVisible {
            isVisible = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            guard let self, generation == hideGeneration else {
                return
            }
            isVisible = false
        }
    }
}

private struct TBScrollIndicator: View {
    @ObservedObject var model: TBScrollIndicatorModel
    var inset: CGFloat

    private static let width: CGFloat = 6
    private static let edgeMargin: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let overflow = max(model.contentHeight - model.viewportHeight, 0)
            if overflow > 1, model.viewportHeight > 0 {
                let track = max(proxy.size.height - inset * 2, 1)
                let ratio = min(max(model.viewportHeight / max(model.contentHeight, 1), 0.08), 1)
                let thumbHeight = min(max(28, track * ratio), track)
                let progress = min(max(model.offset / overflow, 0), 1)
                let top = inset + (track - thumbHeight) * progress

                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.26))
                    .frame(width: Self.width, height: thumbHeight)
                    .position(
                        x: proxy.size.width - Self.edgeMargin - Self.width / 2,
                        y: top + thumbHeight / 2
                    )
                    .opacity(model.isVisible ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: model.isVisible)
            }
        }
        .allowsHitTesting(false)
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
