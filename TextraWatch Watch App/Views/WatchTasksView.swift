//
//  WatchTasksView.swift
//  TextraWatch Watch App
//
//  Dedicated Apple Watch task checklist synced bidirectionally with iPhone.
//

import SwiftUI
import WatchKit

struct WatchTasksView: View {
    @Bindable var store: WatchStore
    @Bindable var sessionManager: WatchSessionManager

    var body: some View {
        List {
            let tasks = store.openTasks
            if tasks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("All caught up!", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                    Text("No open tasks found in synced notes.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(tasks) { task in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        sessionManager.sendTaskToggle(task, newCompleted: !task.isCompleted)
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                .font(.body)
                                .foregroundStyle(task.isCompleted ? Color.green : Color.accentColor)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.text)
                                    .font(.callout)
                                    .strikethrough(task.isCompleted)
                                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                                    .multilineTextAlignment(.leading)

                                HStack(spacing: 6) {
                                    Text(task.noteTitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if let due = task.dueDateText, !due.isEmpty {
                                        Text(due)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Tasks")
    }
}
