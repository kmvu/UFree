//
//  UFreeAppIntents.swift
//  UFree
//
//  Shortcuts, Siri, and Spotlight. The widget repeats the free-today write so it can run without opening the app.
//

import AppIntents

struct MarkFreeTodayIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark me free today"
    static var description = IntentDescription("Marks today free the next time UFree opens, and shows it on the widget.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        ScheduleSnapshotStore.markPendingFreeToday()
        return .result()
    }
}

struct OpenWhosFreeIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Who's Free"
    static var description = IntentDescription("Opens the Who's Free tab.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("feed", forKey: ScheduleSnapshotStore.pendingTabKey)
        return .result()
    }
}

struct UFreeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MarkFreeTodayIntent(),
            phrases: ["Mark me free in \(.applicationName)"],
            shortTitle: "Free today",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: OpenWhosFreeIntent(),
            phrases: ["Who is free in \(.applicationName)"],
            shortTitle: "Who's Free",
            systemImageName: "person.2"
        )
    }
}
