import AppIntents
import Foundation

private func tbPerformTimerAction(_ action: @escaping @MainActor (TBTimer) -> Void) async -> String {
    await MainActor.run {
        guard let timer = TBTimer.shared else {
            return L("Intent.notRunning")
        }
        action(timer)
        return timer.statusSummary
    }
}

struct TBStartStopIntent: AppIntent {
    static var title: LocalizedStringResource = "Intent.startStop.title"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let status = await tbPerformTimerAction { $0.startStop() }
        return .result(dialog: IntentDialog("\(status)"))
    }
}

struct TBPauseResumeIntent: AppIntent {
    static var title: LocalizedStringResource = "Intent.pauseResume.title"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let status = await tbPerformTimerAction { $0.togglePause() }
        return .result(dialog: IntentDialog("\(status)"))
    }
}

struct TBSkipRestIntent: AppIntent {
    static var title: LocalizedStringResource = "Intent.skipRest.title"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let status = await tbPerformTimerAction { $0.skipRest() }
        return .result(dialog: IntentDialog("\(status)"))
    }
}

struct TBExtendIntent: AppIntent {
    static var title: LocalizedStringResource = "Intent.extend.title"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let status = await tbPerformTimerAction { $0.extendTime() }
        return .result(dialog: IntentDialog("\(status)"))
    }
}

struct TBShortenIntent: AppIntent {
    static var title: LocalizedStringResource = "Intent.shorten.title"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let status = await tbPerformTimerAction { $0.shortenTime() }
        return .result(dialog: IntentDialog("\(status)"))
    }
}

struct TBTimerStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Intent.status.title"

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let status = await MainActor.run { () -> String in
            TBTimer.shared?.statusSummary ?? L("Intent.notRunning")
        }
        return .result(value: status, dialog: IntentDialog("\(status)"))
    }
}

struct TomatoBarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TBStartStopIntent(),
            phrases: [
                "Start or stop focus in \(.applicationName)",
                "Toggle \(.applicationName) timer",
            ],
            shortTitle: "Start / Stop",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: TBPauseResumeIntent(),
            phrases: [
                "Pause or resume \(.applicationName)",
            ],
            shortTitle: "Pause / Resume",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: TBSkipRestIntent(),
            phrases: [
                "Skip break in \(.applicationName)",
            ],
            shortTitle: "Skip Break",
            systemImageName: "forward.end"
        )
        AppShortcut(
            intent: TBExtendIntent(),
            phrases: [
                "Extend \(.applicationName) by 5 minutes",
            ],
            shortTitle: "Extend 5 Minutes",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: TBShortenIntent(),
            phrases: [
                "Shorten \(.applicationName) by 5 minutes",
            ],
            shortTitle: "Shorten 5 Minutes",
            systemImageName: "minus.circle"
        )
        AppShortcut(
            intent: TBTimerStatusIntent(),
            phrases: [
                "Check \(.applicationName) timer",
                "\(.applicationName) status",
            ],
            shortTitle: "Timer Status",
            systemImageName: "info.circle"
        )
    }
}
