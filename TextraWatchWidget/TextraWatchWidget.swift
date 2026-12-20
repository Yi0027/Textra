//
//  TextraWatchWidget.swift
//  TextraWatchWidget
//
//  Watch face Complications and Smart Stack widgets for 1-tap voice dictation
//  and live open-task counts backed by TextraWatch's cached summary.
//

import WidgetKit
import SwiftUI

struct TextraWatchTimelineEntry: TimelineEntry {
    let date: Date
    let summary: WatchWidgetSummary
}

struct TextraWatchWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> TextraWatchTimelineEntry {
        TextraWatchTimelineEntry(
            date: Date(),
            summary: WatchWidgetSummary(vaultName: "Textra", openTaskCount: 3, topTaskTitle: "Review notes", noteCount: 12)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (TextraWatchTimelineEntry) -> Void) {
        completion(TextraWatchTimelineEntry(date: Date(), summary: loadSummary()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TextraWatchTimelineEntry>) -> Void) {
        let entry = TextraWatchTimelineEntry(date: Date(), summary: loadSummary())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadSummary() -> WatchWidgetSummary {
        let defaults = UserDefaults(suiteName: WatchSyncConstants.appGroupID) ?? .standard
        guard let data = defaults.data(forKey: WatchSyncConstants.widgetSummaryDefaultsKey) else {
            return WatchWidgetSummary()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(WatchWidgetSummary.self, from: data)) ?? WatchWidgetSummary()
    }
}

struct TextraQuickDictateWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: TextraWatchTimelineEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("Write Note", systemImage: "square.and.pencil")
            case .accessoryCorner:
                Image(systemName: "square.and.pencil")
                    .widgetLabel {
                        Text("Textra")
                    }
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: "square.and.pencil")
                            .font(.headline)
                        Text("Note")
                            .font(.system(size: 8, weight: .semibold))
                    }
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(URL(string: "textra-watch://dictate"))
    }
}

struct TextraTasksStatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: TextraWatchTimelineEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "checklist")
                            .foregroundStyle(Color.accentColor)
                        Text("Textra • \(entry.summary.openTaskCount)")
                            .font(.caption.weight(.semibold))
                    }
                    if let top = entry.summary.topTaskTitle, !top.isEmpty {
                        Text(top)
                            .font(.caption2)
                            .lineLimit(2)
                    } else {
                        Text("\(entry.summary.noteCount) notes synced")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

            default:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text("\(entry.summary.openTaskCount)")
                            .font(.headline.monospacedDigit())
                        Text("Tasks")
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(URL(string: "textra-watch://tasks"))
    }
}

struct QuickDictateWidget: Widget {
    let kind: String = "TextraQuickDictateWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TextraWatchWidgetProvider()) { entry in
            TextraQuickDictateWidgetView(entry: entry)
        }
        .configurationDisplayName("Write Note")
        .description("Write a quick note in Textra with one tap.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct TasksStatusWidget: Widget {
    let kind: String = "TextraTasksStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TextraWatchWidgetProvider()) { entry in
            TextraTasksStatusWidgetView(entry: entry)
        }
        .configurationDisplayName("Textra Tasks")
        .description("View open tasks synced from your Textra vault.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular])
    }
}
