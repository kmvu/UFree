import WidgetKit
import SwiftUI
import AppIntents

enum WidgetStore {
    static let suiteName = "group.com.khangvu.UFree"
    static let snapshotKey = "weekSnapshot"
    static let pendingFreeKey = "pendingFreeToday"

    struct Day: Codable {
        var weekday: String
        var status: String
    }

    static func days() -> [Day] {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        guard let data = defaults.data(forKey: snapshotKey),
              let days = try? JSONDecoder().decode([Day].self, from: data) else {
            return []
        }
        return days
    }

    static func markFreeToday() {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.set(true, forKey: pendingFreeKey)
    }
}

struct MarkFreeTodayWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Free today"
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        WidgetStore.markFreeToday()
        return .result()
    }
}

struct WeekEntry: TimelineEntry {
    let date: Date
    let days: [WidgetStore.Day]
}

struct WeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekEntry {
        WeekEntry(date: .now, days: [WidgetStore.Day(weekday: "Sun", status: "Free")])
    }

    func getSnapshot(in context: Context, completion: @escaping (WeekEntry) -> Void) {
        completion(WeekEntry(date: .now, days: WidgetStore.days()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekEntry>) -> Void) {
        let entry = WeekEntry(date: .now, days: WidgetStore.days())
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct UFreeWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UFreeWeek", provider: WeekProvider()) { entry in
            WeekWidgetView(entry: entry)
        }
        .configurationDisplayName("My week")
        .description("Your free days, on the Home Screen.")
        .supportedFamilies([.systemMedium])
    }
}

struct WeekWidgetView: View {
    let entry: WeekEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("My week")
                .font(.headline)
            if entry.days.isEmpty {
                Text("Open UFree to fill your week.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    ForEach(Array(entry.days.enumerated()), id: \.offset) { _, day in
                        VStack(spacing: 4) {
                            Text(day.weekday)
                                .font(.caption2)
                            Image(systemName: day.status == "Free" ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(day.status == "Free" ? .green : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            Button(intent: MarkFreeTodayWidgetIntent()) {
                Text("Free today")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct UFreeWidgetBundle: WidgetBundle {
    var body: some Widget {
        UFreeWeekWidget()
    }
}
