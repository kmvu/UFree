//
//  ScheduleSnapshotStore.swift
//  UFree
//
//  A small local snapshot for the home-screen widget. It is your own week only, so it adds no Firestore reads.
//

import Foundation

enum ScheduleSnapshotStore {
    static let suiteName = "group.com.khangvu.UFree"
    static let snapshotKey = "weekSnapshot"
    static let pendingFreeKey = "pendingFreeToday"
    static let pendingTabKey = "ufree.pendingTab"

    struct Day: Codable {
        var weekday: String
        var status: String
    }

    static func write(_ days: [DayAvailability]) {
        let payload = days.prefix(7).map { day in
            Day(
                weekday: day.date.formatted(.dateTime.weekday(.abbreviated)),
                status: day.status.displayName
            )
        }
        guard let data = try? JSONEncoder().encode(payload) else { return }
        defaults.set(data, forKey: snapshotKey)
    }

    static func markPendingFreeToday() {
        defaults.set(true, forKey: pendingFreeKey)
    }

    static func consumePendingFreeToday() -> Bool {
        guard defaults.bool(forKey: pendingFreeKey) else { return false }
        defaults.set(false, forKey: pendingFreeKey)
        return true
    }

    static func read() -> [Day] {
        guard let data = defaults.data(forKey: snapshotKey),
              let days = try? JSONDecoder().decode([Day].self, from: data) else {
            return []
        }
        return days
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }
}
