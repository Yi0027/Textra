//
//  CalendarSidebarView.swift
//  Textra
//
//  Mini-calendar with Daily Note activity indicators and Periodic Notes
//  quick-launch grid (Daily, Weekly, Monthly, Quarterly, Yearly).
//

import SwiftUI

public struct CalendarSidebarView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette

    @State private var displayedMonth = Date()

    private let weekdaySymbols = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        let entries = Array(workspace.vaultManager.linkIndex.entriesByPath.values)
        let activeDays = PeriodicNotesEngine.daysWithNotes(
            inMonth: displayedMonth,
            entries: entries,
            dailyFolder: workspace.settings.dailyNotesFolder
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                monthHeader
                calendarGrid(activeDays: activeDays)

                Divider()

                periodicNotesSection
            }
            .padding(12)
        }
    }

    private var monthHeader: some View {
        HStack {
            Text(monthTitle(for: displayedMonth))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryText)

            Spacer()

            Button {
                displayedMonth = Calendar.current.date(byAdding: .month, value: -1, to: displayedMonth) ?? displayedMonth
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.plain)

            Button("calendar.today") {
                displayedMonth = Date()
            }
            .font(.caption2)
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                displayedMonth = Calendar.current.date(byAdding: .month, value: 1, to: displayedMonth) ?? displayedMonth
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.plain)
        }
    }

    private func calendarGrid(activeDays: Set<Int>) -> some View {
        let cells = monthDayCells(for: displayedMonth)
        let cal = Calendar.current

        return VStack(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(weekdaySymbols, id: \.self) { sym in
                    Text(sym)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }

                ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                    if let date {
                        let dayNum = cal.component(.day, from: date)
                        let isToday = cal.isDateInToday(date)
                        let hasNote = activeDays.contains(dayNum)

                        Button {
                            workspace.openPeriodicNote(for: date, granularity: .daily)
                        } label: {
                            VStack(spacing: 2) {
                                Text(verbatim: "\(dayNum)")
                                    .font(.caption2.monospacedDigit().weight(isToday ? .bold : .regular))
                                    .foregroundStyle(isToday ? palette.accent : palette.primaryText)
                                Circle()
                                    .fill(hasNote ? palette.accent : Color.clear)
                                    .frame(width: 4, height: 4)
                            }
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .background(
                                isToday ? palette.accent.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 26)
                    }
                }
            }
        }
    }

    private var periodicNotesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("calendar.periodicNotes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryText)

            ForEach(PeriodicGranularity.allCases) { granularity in
                let spec = PeriodicNotesEngine.spec(
                    for: Date(),
                    granularity: granularity,
                    dailyFolder: workspace.settings.dailyNotesFolder
                )
                Button {
                    workspace.openPeriodicNote(for: Date(), granularity: granularity)
                } label: {
                    HStack {
                        Image(systemName: iconForGranularity(granularity))
                            .foregroundStyle(palette.accent)
                            .frame(width: 18)
                        Text(granularity.displayTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Text(spec.title)
                            .font(.caption2.monospaced())
                            .foregroundStyle(palette.secondaryText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func iconForGranularity(_ g: PeriodicGranularity) -> String {
        switch g {
        case .daily: return "sun.max"
        case .weekly: return "calendar.day.timeline.left"
        case .monthly: return "calendar"
        case .quarterly: return "square.grid.2x2"
        case .yearly: return "sparkles"
        }
    }

    private func monthTitle(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f.string(from: date)
    }

    private func monthDayCells(for monthDate: Date) -> [Date?] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        guard let monthInterval = cal.dateInterval(of: .month, for: monthDate),
              let dayRange = cal.range(of: .day, in: .month, for: monthDate) else {
            return []
        }

        let firstDay = monthInterval.start
        let weekday = cal.component(.weekday, from: firstDay)
        // Monday = 2 -> offset 0, Sunday = 1 -> offset 6
        let leadingBlanks = (weekday + 5) % 7

        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in dayRange {
            if let date = cal.date(byAdding: .day, value: day - 1, to: firstDay) {
                cells.append(date)
            }
        }
        return cells
    }
}
