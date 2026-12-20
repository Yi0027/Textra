//
//  PropertiesEditorView.swift
//  Textra
//
//  Full visual YAML Properties inspector supporting typed controls (checkbox, date,
//  list chips, number, text), type switching, and quick-add property presets.
//

import SwiftUI

public struct PropertiesEditorView: View {
    public let properties: [YAMLProperty]
    public let palette: TextraThemePalette
    public let onSaveProperty: (String, String, PropertyValueKind) -> Void
    public let onDeleteProperty: (String) -> Void

    @State private var newKey = ""
    @State private var newValue = ""
    @State private var newKind: PropertyValueKind = .text
    @State private var listDrafts: [String: String] = [:]

    public init(
        properties: [YAMLProperty],
        palette: TextraThemePalette,
        onSaveProperty: @escaping (String, String, PropertyValueKind) -> Void,
        onDeleteProperty: @escaping (String) -> Void
    ) {
        self.properties = properties
        self.palette = palette
        self.onSaveProperty = onSaveProperty
        self.onDeleteProperty = onDeleteProperty
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("sidebar.properties")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Menu {
                    Button("properties.tagsList") { onSaveProperty("tags", "", .list) }
                    Button("properties.aliasesList") { onSaveProperty("aliases", "", .list) }
                    Button("properties.statusText") { onSaveProperty("status", "draft", .text) }
                    Button("properties.createdDate") { onSaveProperty("created", todayISO(), .date) }
                    Button("properties.publishedCheckbox") { onSaveProperty("published", "false", .checkbox) }
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.caption)
                }
                .textraBorderlessMenuStyle()
                .help("properties.quickAddProperty")
            }

            if properties.isEmpty {
                Text("properties.noYAMLPropertiesYet")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                ForEach(properties) { prop in
                    propertyRow(prop)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("properties.addCustomProperty")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                HStack(spacing: 6) {
                    TextField("properties.key", text: $newKey)
                        .textFieldStyle(.roundedBorder)
                    Picker("wysiwyg.type", selection: $newKind) {
                        Text("properties.text").tag(PropertyValueKind.text)
                        Text("properties.list").tag(PropertyValueKind.list)
                        Text("properties.date").tag(PropertyValueKind.date)
                        Text("properties.number").tag(PropertyValueKind.number)
                        Text("properties.checkbox").tag(PropertyValueKind.checkbox)
                    }
                    .labelsHidden()
                    .frame(width: 92)
                }
                if newKind != .checkbox {
                    TextField(newKind == .date ? "YYYY-MM-DD" : "Value", text: $newValue)
                        .textFieldStyle(.roundedBorder)
                }
                Button("properties.addProperty") {
                    let k = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !k.isEmpty else { return }
                    let initialVal: String
                    if newKind == .checkbox && newValue.isEmpty {
                        initialVal = "false"
                    } else if newKind == .date && newValue.isEmpty {
                        initialVal = todayISO()
                    } else {
                        initialVal = newValue
                    }
                    onSaveProperty(k, initialVal, newKind)
                    newKey = ""
                    newValue = ""
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private func propertyRow(_ prop: YAMLProperty) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Menu {
                    Button("properties.text") { onSaveProperty(prop.key, prop.value, .text) }
                    Button("properties.list") { onSaveProperty(prop.key, prop.value, .list) }
                    Button("properties.date") { onSaveProperty(prop.key, prop.value.isEmpty ? todayISO() : prop.value, .date) }
                    Button("properties.number") { onSaveProperty(prop.key, prop.value, .number) }
                    Button("properties.checkbox") { onSaveProperty(prop.key, prop.value.lowercased() == "true" ? "true" : "false", .checkbox) }
                } label: {
                    Image(systemName: iconForKind(prop.kind))
                        .font(.caption2)
                        .foregroundStyle(palette.accent)
                }
                .textraBorderlessMenuStyle()

                Text(prop.key)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)

                Spacer()

                Button {
                    onDeleteProperty(prop.key)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption2)
                        .foregroundStyle(.red.opacity(0.75))
                }
                .buttonStyle(.plain)
            }

            switch prop.kind {
            case .checkbox:
                Toggle("properties.enabled", isOn: Binding(
                    get: { prop.value.trimmingCharacters(in: .whitespaces).lowercased() == "true" },
                    set: { onSaveProperty(prop.key, $0 ? "true" : "false", .checkbox) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()

            case .date:
                DatePicker("", selection: Binding(
                    get: { parseISODate(prop.value) ?? Date() },
                    set: { onSaveProperty(prop.key, formatISODate($0), .date) }
                ), displayedComponents: [.date])
                .labelsHidden()
                .datePickerStyle(.compact)

            case .list:
                listChipsEditor(for: prop)

            case .number, .text:
                TextField("properties.value", text: Binding(
                    get: { prop.value },
                    set: { onSaveProperty(prop.key, $0, prop.kind) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            }
        }
        .padding(8)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    private func listChipsEditor(for prop: YAMLProperty) -> some View {
        let items = prop.value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return VStack(alignment: .leading, spacing: 6) {
            if !items.isEmpty {
                FlowTagsWrap(items: items) { item in
                    HStack(spacing: 4) {
                        Text(item)
                            .font(.caption2)
                        Button {
                            let remaining = items.filter { $0 != item }
                            onSaveProperty(prop.key, remaining.joined(separator: ", "), .list)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(palette.accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(palette.accent)
                }
            }

            HStack(spacing: 4) {
                TextField("properties.addItem", text: Binding(
                    get: { listDrafts[prop.key] ?? "" },
                    set: { listDrafts[prop.key] = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.caption2)
                .onSubmit {
                    appendListItem(to: prop, existing: items)
                }

                Button {
                    appendListItem(to: prop, existing: items)
                } label: {
                    Text(verbatim: "+")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
    }

    private func appendListItem(to prop: YAMLProperty, existing: [String]) {
        let draft = (listDrafts[prop.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else { return }
        var updated = existing
        if !updated.contains(draft) {
            updated.append(draft)
        }
        onSaveProperty(prop.key, updated.joined(separator: ", "), .list)
        listDrafts[prop.key] = ""
    }

    private func iconForKind(_ kind: PropertyValueKind) -> String {
        switch kind {
        case .text: return "textformat"
        case .number: return "number"
        case .checkbox: return "checkmark.square"
        case .date: return "calendar"
        case .list: return "list.bullet"
        }
    }

    private func todayISO() -> String {
        formatISODate(Date())
    }

    private func formatISODate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func parseISODate(_ raw: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct FlowTagsWrap<Content: View>: View {
    let items: [String]
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        // Compact wrapping grid for property pills inside the narrow inspector.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(items, id: \.self) { item in
                content(item)
            }
        }
    }
}
