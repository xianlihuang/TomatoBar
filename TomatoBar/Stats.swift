import Combine
import Foundation

extension Notification.Name {
    static let tbSessionsDidChange = Notification.Name("TBSessionsDidChange")
}

struct TBRecentSession: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    let duration: TimeInterval
    let goal: String?
}

struct TBStatsSummary: Equatable {
    var todayCount = 0
    var todaySeconds: TimeInterval = 0
    var weekCount = 0
    var weekSeconds: TimeInterval = 0
    var streakDays = 0
    var recent: [TBRecentSession] = []

    static let empty = TBStatsSummary()
}

/// Computes local focus statistics from TomatoBar's JSON event log.
/// Only completed focus intervals count toward the totals; older logs that
/// contain transition events but no `worksession` events remain supported.
final class TBStatsStore: ObservableObject {
    @Published private(set) var summary = TBStatsSummary.empty

    private let queue = DispatchQueue(label: "com.github.ivorotonin.TomatoBar.stats", qos: .utility)
    private var loadGeneration = 0

    func reload() {
        loadGeneration += 1
        let generation = loadGeneration
        queue.async { [weak self] in
            let result = Self.loadSummary()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.summary = result
            }
        }
    }

    // MARK: - Log parsing

    private struct RawEvent {
        let timestamp: Date
        let type: String
        let fromState: String?
        let toState: String?
        let duration: TimeInterval?
        let completed: Bool?
        let goal: String?
    }

    private static func logURLs() -> [URL] {
        guard let caches = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first
        else {
            return []
        }
        let current = caches.appendingPathComponent("TomatoBar.log")
        let rotated = current.appendingPathExtension("1")
        // The rotated file is older, so parse it first.
        return [rotated, current]
    }

    private static func parseEvents() -> [RawEvent] {
        var events: [RawEvent] = []
        for url in logURLs() {
            guard let data = try? Data(contentsOf: url) else {
                continue
            }
            for line in data.split(separator: 0x0A) {
                guard !line.isEmpty,
                      let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      let type = object["type"] as? String,
                      let timestamp = object["timestamp"] as? Double
                else {
                    continue
                }
                events.append(
                    RawEvent(
                        timestamp: Date(timeIntervalSince1970: timestamp),
                        type: type,
                        fromState: object["fromState"] as? String,
                        toState: object["toState"] as? String,
                        duration: object["duration"] as? Double,
                        completed: object["completed"] as? Bool,
                        goal: object["goal"] as? String
                    )
                )
            }
        }
        return events.sorted { $0.timestamp < $1.timestamp }
    }

    static func loadSummary(now: Date = Date(), calendar: Calendar = .current) -> TBStatsSummary {
        let events = parseEvents()
        let workSessionEvents = events.filter { $0.type == "worksession" }
        let workSessionTimes = workSessionEvents.map(\.timestamp)

        var sessions: [TBRecentSession] = []

        for event in workSessionEvents where event.completed == true {
            let duration = max(event.duration ?? 0, 0)
            guard duration > 0 else { continue }
            let goal = event.goal?.trimmingCharacters(in: .whitespacesAndNewlines)
            sessions.append(
                TBRecentSession(
                    date: event.timestamp,
                    duration: duration,
                    goal: (goal?.isEmpty ?? true) ? nil : goal
                )
            )
        }

        // Backward compatibility: derive completed intervals from
        // idle/rest -> work -> rest transitions in logs written by older builds.
        var pendingWorkStart: Date?
        for event in events where event.type == "transition" {
            if event.toState == "work" {
                pendingWorkStart = event.timestamp
            } else if event.toState == "rest", event.fromState == "work", let start = pendingWorkStart {
                let end = event.timestamp
                let duration = end.timeIntervalSince(start)
                let alreadyRecorded = workSessionTimes.contains { abs($0.timeIntervalSince(end)) < 3 }
                if duration >= 30, !alreadyRecorded {
                    sessions.append(TBRecentSession(date: end, duration: duration, goal: nil))
                }
                pendingWorkStart = nil
            } else if event.toState == "idle" {
                pendingWorkStart = nil
            }
        }

        sessions.sort { $0.date > $1.date }

        let startOfToday = calendar.startOfDay(for: now)
        let weekInterval = calendar.dateInterval(of: .weekOfYear, for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)

        var summary = TBStatsSummary()
        var activeDays = Set<Date>()

        for session in sessions {
            if session.date >= startOfToday {
                summary.todayCount += 1
                summary.todaySeconds += session.duration
            }
            if let weekInterval, weekInterval.contains(session.date) {
                summary.weekCount += 1
                summary.weekSeconds += session.duration
            }
            let day = calendar.startOfDay(for: session.date)
            if day <= startOfToday {
                activeDays.insert(day)
            }
        }

        summary.recent = Array(sessions.prefix(3))

        var cursor: Date?
        if activeDays.contains(startOfToday) {
            cursor = startOfToday
        } else if let yesterday, activeDays.contains(yesterday) {
            cursor = yesterday
        }
        while let day = cursor, activeDays.contains(day) {
            summary.streakDays += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: day)
        }

        return summary
    }
}
