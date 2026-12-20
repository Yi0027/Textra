//
//  TasksDashboardView.swift
//  Textra
//
//  Global Tasks Manager dashboard and embedded ```tasks query block renderer.
//

import SwiftUI

/// Renders an embedded ```tasks query block inside ReadingView.
public struct TasksQueryBlockView: View {
    public let source: String
    public let entries: [IndexedNoteEntry]
    public let palette: TextraThemePalette
    public let onOpenNote: (String, Int) -> Void
    public let onToggleTask: (VaultTask) -> Void

    @State private var showSource = false

    public init(
        source: String,
        entries: [IndexedNoteEntry],
        palette: TextraThemePalette,
        onOpenNote: @escaping (String, Int) -> Void,
        onToggleTask: @escaping (VaultTask) -> Void
    ) {
        self.source = source
        self.entries = entries
        self.palette = palette
        self.onOpenNote = onOpenNote
        self.onToggleTask = onToggleTask
    }

    public var body: some View {
        let allTasks = TasksEngine.extractTasks(from: entries)
        let matching = TasksEngine.evaluateQuery(source, tasks: allTasks)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("TASKS (\(matching.count))", systemImage: "checklist")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.accent)
                Spacer()
                Button(showSource ? L10n.tr("dataview.results") : L10n.tr("dataview.query")) {
                    showSource.toggle()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.border.opacity(0.45))

            if showSource {
                Text(source)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
            } else if matching.isEmpty {
                Text("dataview.noMatchingTasks")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .padding(12)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(matching) { task in
                        TaskRowView(
                            task: task,
                            palette: palette,
                            onToggle: { onToggleTask(task) },
                            onOpenNote: { onOpenNote(task.relativePath, task.lineNumber) }
                        )
                    }
                }
                .padding(12)
            }
        }
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
    }
}

/// Full-pane Global Tasks Dashboard with filters, priorities, recurrence, and Quick Add.
public struct TasksDashboardView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette

    @State private var filterScope: TaskFilterScope = .allOpen
    @State private var priorityFilter: TaskPriority? = nil
    @State private var searchText = ""

    @State private var newTaskTitle = ""
    @State private var includeDueDate = false
    @State private var newTaskDue = Date()
    @State private var newTaskPriority: TaskPriority = .normal
    @State private var newTaskRecurrence = ""

    private enum TaskFilterScope: String, CaseIterable, Identifiable {
        case allOpen = "Open"
        case overdue = "Overdue"
        case today = "Today"
        case upcoming = "Upcoming"
        case completed = "Done"
        var id: String { rawValue }
    }

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        let allTasks = TasksEngine.extractTasks(from: Array(workspace.vaultManager.linkIndex.entriesByPath.values))
        let filtered = applyFilters(allTasks)

        VStack(spacing: 0) {
            headerBar(totalCount: filtered.count)
            Divider()
            quickAddBar
            Divider()

            if filtered.isEmpty {
                ContentUnavailableView(
                    "No Tasks Match Filter",
                    systemImage: "checklist",
                    description: Text("tasks.addATaskAbove")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(filtered) { task in
                            TaskRowView(
                                task: task,
                                palette: palette,
                                onToggle: { workspace.toggleVaultTask(task) },
                                onOpenNote: {
                                    workspace.openNote(relativePath: task.relativePath, atLine: task.lineNumber, highlightTarget: true)
                                    workspace.centerMode = .editor
                                }
                            )
                            .padding(10)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    #if os(iOS)
                    .padding(14)
                    .padding(.bottom, 86)
                    #else
                    .padding(18)
                    #endif
                }
            }
        }
        .background {
            palette.editorBackground.ignoresSafeArea()
        }
    }

    private func headerBar(totalCount: Int) -> some View {
        #if os(iOS)
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(TaskFilterScope.allCases) { scope in
                        let isSelected = filterScope == scope
                        Button {
                            filterScope = scope
                        } label: {
                            Text(scope.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .foregroundStyle(isSelected ? Color.white : palette.primaryText)
                                .background(
                                    isSelected ? palette.accent : palette.cardBackground,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
            }
            .textraHorizontalEdgeFade()

            HStack(spacing: 8) {
                TextField("tasks.filterTasks", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                Picker("tasks.priority", selection: $priorityFilter) {
                    Text("tasks.allPriorities").tag(Optional<TaskPriority>.none)
                    ForEach(TaskPriority.allCases, id: \.self) { pri in
                        Text(pri.displayTitle).tag(Optional(pri))
                    }
                }
                .labelsHidden()
                .fixedSize()

                Text(verbatim: "\(totalCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.85))
        #else
        HStack(spacing: 10) {
            Label("plugins.tasks.title", systemImage: "checklist")
                .font(.headline)

            Picker("tasks.scope", selection: $filterScope) {
                ForEach(TaskFilterScope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 320)

            Picker("tasks.priority", selection: $priorityFilter) {
                Text("tasks.allPriorities").tag(Optional<TaskPriority>.none)
                ForEach(TaskPriority.allCases, id: \.self) { pri in
                    Text(pri.displayTitle).tag(Optional(pri))
                }
            }
            .frame(width: 130)

            TextField("tasks.filterTasks", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)

            Text(verbatim: "\(totalCount)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.secondaryText)

            Spacer()

            Button {
                workspace.centerMode = .editor
            } label: {
                Label("common.close", systemImage: "xmark")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(palette.sidebarBackground.opacity(0.75))
        #endif
    }

    private var quickAddBar: some View {
        #if os(iOS)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("tasks.newTaskInToday", text: $newTaskTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addNewTask() }

                Button("tasks.addTask") {
                    addNewTask()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
                .disabled(newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Toggle("tasks.due", isOn: $includeDueDate)
                        .fixedSize()

                    if includeDueDate {
                        DatePicker("", selection: $newTaskDue, displayedComponents: [.date])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    }

                    Picker("tasks.priority", selection: $newTaskPriority) {
                        ForEach(TaskPriority.allCases, id: \.self) { pri in
                            Text(pri.displayTitle).tag(pri)
                        }
                    }
                    .labelsHidden()

                    Picker("tasks.repeat", selection: $newTaskRecurrence) {
                        Text("tasks.noRepeat").tag("")
                        Text("tasks.everyDay").tag("every day")
                        Text("tasks.everyWeek").tag("every week")
                        Text("tasks.everyMonth").tag("every month")
                    }
                    .labelsHidden()
                }
                .padding(.horizontal, 14)
            }
            .textraHorizontalEdgeFade()
        }
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.55))
        #else
        HStack(spacing: 10) {
            TextField("tasks.newTaskInToday", text: $newTaskTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit { addNewTask() }

            Toggle("tasks.due", isOn: $includeDueDate)
                .textraCheckboxToggleStyle()

            if includeDueDate {
                DatePicker("", selection: $newTaskDue, displayedComponents: [.date])
                    .labelsHidden()
                    .datePickerStyle(.compact)
            }

            Picker("tasks.priority", selection: $newTaskPriority) {
                ForEach(TaskPriority.allCases, id: \.self) { pri in
                    Text(pri.displayTitle).tag(pri)
                }
            }
            .frame(width: 105)

            Picker("tasks.repeat", selection: $newTaskRecurrence) {
                Text("tasks.noRepeat").tag("")
                Text("tasks.everyDay").tag("every day")
                Text("tasks.everyWeek").tag("every week")
                Text("tasks.everyMonth").tag("every month")
            }
            .frame(width: 120)

            Button("tasks.addTask") {
                addNewTask()
            }
            .buttonStyle(.borderedProminent)
            .disabled(newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.45))
        #endif
    }

    private func addNewTask() {
        let cleaned = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        workspace.quickAddTask(
            title: cleaned,
            dueDate: includeDueDate ? newTaskDue : nil,
            priority: newTaskPriority,
            recurrence: newTaskRecurrence.isEmpty ? nil : newTaskRecurrence
        )
        newTaskTitle = ""
    }

    private func applyFilters(_ tasks: [VaultTask]) -> [VaultTask] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())

        return tasks.filter { task in
            switch filterScope {
            case .allOpen:
                if task.isCompleted { return false }
            case .completed:
                if !task.isCompleted { return false }
            case .overdue:
                guard !task.isCompleted, let due = task.dueDate else { return false }
                if cal.startOfDay(for: due) >= todayStart { return false }
            case .today:
                guard !task.isCompleted, let due = task.dueDate else { return false }
                if !cal.isDate(due, inSameDayAs: todayStart) { return false }
            case .upcoming:
                guard !task.isCompleted, let due = task.dueDate else { return false }
                if cal.startOfDay(for: due) <= todayStart { return false }
            }

            if let priorityFilter, task.priority != priorityFilter {
                return false
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                let matches = task.cleanText.localizedCaseInsensitiveContains(q)
                    || task.noteTitle.localizedCaseInsensitiveContains(q)
                    || task.tags.contains { $0.localizedCaseInsensitiveContains(q) }
                if !matches { return false }
            }
            return true
        }
    }
}

private struct TaskRowView: View {
    let task: VaultTask
    let palette: TextraThemePalette
    let onToggle: () -> Void
    let onOpenNote: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                    .foregroundStyle(task.isCompleted ? palette.accent : palette.secondaryText)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(task.cleanText)
                    .font(.subheadline)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? palette.secondaryText : palette.primaryText)

                HStack(spacing: 8) {
                    if task.priority != .normal {
                        Text(task.priority.displayTitle)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(priorityColor(task.priority).opacity(0.18), in: Capsule())
                            .foregroundStyle(priorityColor(task.priority))
                    }

                    if let due = task.dueDate {
                        let isOverdue = !task.isCompleted && Calendar.current.startOfDay(for: due) < Calendar.current.startOfDay(for: Date())
                        Label(TasksEngine.formatDate(due), systemImage: "calendar")
                            .font(.caption2)
                            .foregroundStyle(isOverdue ? .red : palette.secondaryText)
                    }

                    if let rec = task.recurrence {
                        Label(rec.rawText, systemImage: "repeat")
                            .font(.caption2)
                            .foregroundStyle(palette.accent)
                    }

                    Button(task.noteTitle) {
                        onOpenNote()
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(palette.wikilink)
                }
            }

            Spacer()
        }
    }

    private func priorityColor(_ priority: TaskPriority) -> Color {
        switch priority {
        case .high: return .red
        case .medium: return .orange
        case .normal: return palette.secondaryText
        case .low: return .blue
        }
    }
}
