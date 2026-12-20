//
//  WatchStore.swift
//  TextraWatch Watch App
//
//  Offline Watch vault snapshot cache, image thumbnail LRU store, and
//  optimistic local state manager backed by Application Support & App Group.
//

import Foundation
import Observation
import WatchKit
import WidgetKit
import UIKit

@MainActor
@Observable
public final class WatchStore {
    private enum Keys {
        static let imageCacheMode = "textra.watch.local.imageCacheMode"
        static let imageHashesByPath = "textra.watch.local.imageHashesByPath"
    }

    public private(set) var manifest: WatchVaultManifest?
    public var pendingActions: [WatchToPhoneAction] = []
    public private(set) var cachedImagesByPath: [String: String] = [:]
    public private(set) var cachedImageBytes: Int64 = 0

    public var imageCacheMode: WatchImageCacheMode {
        didSet {
            UserDefaults.standard.set(imageCacheMode.rawValue, forKey: Keys.imageCacheMode)
        }
    }

    @ObservationIgnored
    private let baseDirectory: URL
    @ObservationIgnored
    private let imagesDirectory: URL
    @ObservationIgnored
    private let manifestURL: URL
    @ObservationIgnored
    private let pendingActionsURL: URL

    public init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        self.baseDirectory = appSupport.appendingPathComponent("TextraWatch", isDirectory: true)
        self.imagesDirectory = baseDirectory.appendingPathComponent("images", isDirectory: true)
        self.manifestURL = baseDirectory.appendingPathComponent("manifest.json")
        self.pendingActionsURL = baseDirectory.appendingPathComponent("pending_actions.json")

        try? fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)

        if let rawMode = UserDefaults.standard.string(forKey: Keys.imageCacheMode),
           let parsedMode = WatchImageCacheMode(rawValue: rawMode) {
            self.imageCacheMode = parsedMode
        } else {
            self.imageCacheMode = .placeholdersOnly
        }

        if let dict = UserDefaults.standard.dictionary(forKey: Keys.imageHashesByPath) as? [String: String] {
            self.cachedImagesByPath = dict
        }

        loadFromDisk()
        recalculateCachedImageBytes()
    }

    public var notes: [WatchNoteSnapshot] {
        manifest?.notes ?? []
    }

    public var pinnedNotes: [WatchNoteSnapshot] {
        notes.filter { $0.isBookmarked || $0.isDailyNote }
    }

    public var regularNotes: [WatchNoteSnapshot] {
        notes.filter { !$0.isBookmarked && !$0.isDailyNote }
    }

    public var dailyNote: WatchNoteSnapshot? {
        if let dailyPath = manifest?.dailyNoteRelativePath,
           let match = notes.first(where: { $0.relativePath == dailyPath }) {
            return match
        }
        return notes.first(where: \.isDailyNote)
    }

    public var openTasks: [WatchTaskSnapshot] {
        manifest?.tasks.filter { !$0.isCompleted } ?? []
    }

    public func note(at relativePath: String) -> WatchNoteSnapshot? {
        notes.first { $0.relativePath == relativePath }
    }

    public func cachedImageURL(for relativePath: String) -> URL? {
        guard let hash = cachedImagesByPath[relativePath] else { return nil }
        let url = imagesDirectory.appendingPathComponent("\(hash).jpg")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    public func storeManifest(_ incoming: WatchVaultManifest) {
        var updated = incoming
        reapplyPendingActions(to: &updated)
        self.manifest = updated

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(updated) {
            try? data.write(to: manifestURL, options: [.atomic])
        }

        pruneOrphanedImages(referencedBy: updated)
        publishWidgetSummary(from: updated)
    }

    public func storeThumbnailData(_ data: Data, relativePath: String, sha256: String) {
        let targetURL = imagesDirectory.appendingPathComponent("\(sha256).jpg")
        do {
            try data.write(to: targetURL, options: [.atomic])
            cachedImagesByPath[relativePath] = sha256
            UserDefaults.standard.set(cachedImagesByPath, forKey: Keys.imageHashesByPath)
            enforceCacheBudget()
            recalculateCachedImageBytes()
        } catch {
            // Keep UI resilient; fallback placeholder remains available.
        }
    }

    public func clearImageCache() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        cachedImagesByPath.removeAll()
        UserDefaults.standard.set(cachedImagesByPath, forKey: Keys.imageHashesByPath)
        cachedImageBytes = 0
    }

    public func enqueuePendingAction(_ action: WatchToPhoneAction) {
        guard action.kind != .requestSync else { return }
        pendingActions.append(action)
        persistPendingActions()
    }

    public func markActionDelivered(id: UUID) {
        pendingActions.removeAll { $0.id == id }
        persistPendingActions()
    }

    public func optimisticallyToggleTask(_ task: WatchTaskSnapshot, newCompleted: Bool) {
        guard var current = manifest else { return }

        if let taskIdx = current.tasks.firstIndex(where: {
            $0.noteRelativePath == task.noteRelativePath && $0.lineNumber == task.lineNumber
        }) {
            let item = current.tasks[taskIdx]
            current.tasks[taskIdx] = WatchTaskSnapshot(
                id: item.id,
                noteRelativePath: item.noteRelativePath,
                noteTitle: item.noteTitle,
                lineNumber: item.lineNumber,
                text: item.text,
                isCompleted: newCompleted,
                dueDateText: item.dueDateText
            )
        }

        if let noteIdx = current.notes.firstIndex(where: { $0.relativePath == task.noteRelativePath }),
           let body = current.notes[noteIdx].bodyMarkdown {
            var lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            let idx = task.lineNumber - 1
            if lines.indices.contains(idx) {
                if newCompleted {
                    lines[idx] = lines[idx]
                        .replacingOccurrences(of: "- [ ]", with: "- [x]")
                        .replacingOccurrences(of: "* [ ]", with: "* [x]")
                } else {
                    lines[idx] = lines[idx]
                        .replacingOccurrences(of: "- [x]", with: "- [ ]")
                        .replacingOccurrences(of: "- [X]", with: "- [ ]")
                        .replacingOccurrences(of: "* [x]", with: "* [ ]")
                        .replacingOccurrences(of: "* [X]", with: "* [ ]")
                }
                let updatedNote = current.notes[noteIdx]
                current.notes[noteIdx] = WatchNoteSnapshot(
                    relativePath: updatedNote.relativePath,
                    title: updatedNote.title,
                    folderPath: updatedNote.folderPath,
                    modifiedAt: Date(),
                    isBookmarked: updatedNote.isBookmarked,
                    isEncrypted: false,
                    isDailyNote: updatedNote.isDailyNote,
                    bodyMarkdown: lines.joined(separator: "\n"),
                    imageAssetPaths: updatedNote.imageAssetPaths,
                    openTaskCount: max(0, updatedNote.openTaskCount + (newCompleted ? -1 : 1)),
                    contentHash: updatedNote.contentHash
                )
            }
        }

        manifest = current
        persistManifestOnly(current)
        publishWidgetSummary(from: current)
    }

    public func optimisticallySaveDictation(
        destination: WatchCaptureDestination,
        suggestedTitle: String,
        markdownBody: String
    ) {
        var current = manifest ?? WatchVaultManifest(vaultName: "Textra", notes: [], tasks: [])
        switch destination {
        case .newNote:
            let relPath = "Watch Notes/\(suggestedTitle).md"
            let snapshot = WatchNoteSnapshot(
                relativePath: relPath,
                title: suggestedTitle,
                folderPath: "Watch Notes",
                modifiedAt: Date(),
                isBookmarked: false,
                isEncrypted: false,
                isDailyNote: false,
                bodyMarkdown: "# \(suggestedTitle)\n\n\(markdownBody)",
                imageAssetPaths: [],
                openTaskCount: 0,
                contentHash: UUID().uuidString
            )
            current.notes.insert(snapshot, at: 0)

        case .appendDailyNote:
            if let dailyIdx = current.notes.firstIndex(where: { $0.relativePath == current.dailyNoteRelativePath || $0.isDailyNote }),
               let existingBody = current.notes[dailyIdx].bodyMarkdown {
                let d = current.notes[dailyIdx]
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = "HH:mm"
                let updatedBody = existingBody + "\n\n### \(f.string(from: Date()))\n\(markdownBody)\n"
                current.notes[dailyIdx] = WatchNoteSnapshot(
                    relativePath: d.relativePath,
                    title: d.title,
                    folderPath: d.folderPath,
                    modifiedAt: Date(),
                    isBookmarked: d.isBookmarked,
                    isEncrypted: false,
                    isDailyNote: true,
                    bodyMarkdown: updatedBody,
                    imageAssetPaths: d.imageAssetPaths,
                    openTaskCount: d.openTaskCount,
                    contentHash: d.contentHash
                )
            }
        }
        manifest = current
        persistManifestOnly(current)
        publishWidgetSummary(from: current)
    }

    public func updateSummaryFromContext(_ summary: WatchWidgetSummary) {
        saveWidgetSummary(summary)
    }

    // MARK: - Private Helpers

    private func loadFromDisk() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: manifestURL),
           let decoded = try? decoder.decode(WatchVaultManifest.self, from: data) {
            self.manifest = decoded
            publishWidgetSummary(from: decoded)
        }
        if let pendingData = try? Data(contentsOf: pendingActionsURL),
           let decodedPending = try? decoder.decode([WatchToPhoneAction].self, from: pendingData) {
            self.pendingActions = decodedPending
        }
    }

    private func persistManifestOnly(_ current: WatchVaultManifest) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(current) {
            try? data.write(to: manifestURL, options: [.atomic])
        }
    }

    private func persistPendingActions() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(pendingActions) {
            try? data.write(to: pendingActionsURL, options: [.atomic])
        }
    }

    private func reapplyPendingActions(to target: inout WatchVaultManifest) {
        for action in pendingActions where action.kind == .toggleTask {
            guard let path = action.noteRelativePath,
                  let line = action.lineNumber,
                  let completed = action.newCompleted else { continue }
            if let idx = target.tasks.firstIndex(where: { $0.noteRelativePath == path && $0.lineNumber == line }) {
                let item = target.tasks[idx]
                target.tasks[idx] = WatchTaskSnapshot(
                    id: item.id,
                    noteRelativePath: item.noteRelativePath,
                    noteTitle: item.noteTitle,
                    lineNumber: item.lineNumber,
                    text: item.text,
                    isCompleted: completed,
                    dueDateText: item.dueDateText
                )
            }
        }
    }

    private func pruneOrphanedImages(referencedBy manifest: WatchVaultManifest) {
        let activePaths = Set(manifest.notes.flatMap(\.imageAssetPaths))
        var changed = false
        for path in Array(cachedImagesByPath.keys) where !activePaths.contains(path) {
            if let hash = cachedImagesByPath.removeValue(forKey: path) {
                let url = imagesDirectory.appendingPathComponent("\(hash).jpg")
                try? FileManager.default.removeItem(at: url)
                changed = true
            }
        }
        if changed {
            UserDefaults.standard.set(cachedImagesByPath, forKey: Keys.imageHashesByPath)
            recalculateCachedImageBytes()
        }
    }

    private func enforceCacheBudget() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: imagesDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }

        struct Entry { let url: URL; let size: Int64; let date: Date }
        var entries: [Entry] = urls.compactMap { url in
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(vals?.fileSize ?? 0)
            let date = vals?.contentModificationDate ?? Date.distantPast
            return Entry(url: url, size: size, date: date)
        }
        var total = entries.reduce(Int64(0)) { $0 + $1.size }
        guard total > WatchSyncConstants.defaultImageCacheBudgetBytes else { return }

        entries.sort { $0.date < $1.date }
        for entry in entries where total > WatchSyncConstants.defaultImageCacheBudgetBytes {
            try? fm.removeItem(at: entry.url)
            total -= entry.size
            let hash = entry.url.deletingPathExtension().lastPathComponent
            for (path, h) in cachedImagesByPath where h == hash {
                cachedImagesByPath.removeValue(forKey: path)
            }
        }
        UserDefaults.standard.set(cachedImagesByPath, forKey: Keys.imageHashesByPath)
    }

    private func recalculateCachedImageBytes() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: [.fileSizeKey]) else {
            cachedImageBytes = 0
            return
        }
        cachedImageBytes = urls.reduce(Int64(0)) { acc, url in
            let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return acc + Int64(sz)
        }
    }

    private func publishWidgetSummary(from manifest: WatchVaultManifest) {
        let open = manifest.tasks.filter { !$0.isCompleted }
        let summary = WatchWidgetSummary(
            vaultName: manifest.vaultName,
            openTaskCount: open.count,
            topTaskTitle: open.first?.text,
            noteCount: manifest.notes.count,
            lastSyncedAt: manifest.syncedAt
        )
        saveWidgetSummary(summary)
    }

    private func saveWidgetSummary(_ summary: WatchWidgetSummary) {
        let defaults = UserDefaults(suiteName: WatchSyncConstants.appGroupID) ?? .standard
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(summary) {
            defaults.set(data, forKey: WatchSyncConstants.widgetSummaryDefaultsKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
