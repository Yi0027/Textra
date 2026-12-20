//
//  WatchSessionManager.swift
//  TextraWatch Watch App
//
//  watchOS WatchConnectivity client receiving offline vault snapshots & thumbnails
//  and reliably sending dictated notes & task updates back to iPhone.
//

import Foundation
import Observation
import WatchConnectivity

@MainActor
@Observable
public final class WatchSessionManager: NSObject {
    public private(set) var isActivated: Bool = false
    public private(set) var isReachable: Bool = false
    public private(set) var isSyncing: Bool = false
    public private(set) var lastErrorMessage: String?

    @ObservationIgnored
    private weak var store: WatchStore?

    public func configure(store: WatchStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        isReachable = session.isReachable
    }

    public func requestSyncNow() {
        guard let store else { return }
        isSyncing = true
        lastErrorMessage = nil
        let action = WatchToPhoneAction.requestSync(
            includeImages: store.imageCacheMode == .cachedThumbnails,
            knownImageHashes: store.cachedImagesByPath
        )
        sendAction(action)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            self?.isSyncing = false
        }
    }

    public func sendDictatedNote(
        destination: WatchCaptureDestination,
        suggestedTitle: String,
        markdownBody: String
    ) {
        guard let store else { return }
        store.optimisticallySaveDictation(
            destination: destination,
            suggestedTitle: suggestedTitle,
            markdownBody: markdownBody
        )
        let action = WatchToPhoneAction.createOrAppendNote(
            destination: destination,
            suggestedTitle: suggestedTitle,
            markdownBody: markdownBody
        )
        store.enqueuePendingAction(action)
        sendAction(action)
    }

    public func sendTaskToggle(_ task: WatchTaskSnapshot, newCompleted: Bool) {
        guard let store else { return }
        store.optimisticallyToggleTask(task, newCompleted: newCompleted)
        let action = WatchToPhoneAction.toggleTask(
            noteRelativePath: task.noteRelativePath,
            lineNumber: task.lineNumber,
            expectedTaskText: task.text,
            newCompleted: newCompleted
        )
        store.enqueuePendingAction(action)
        sendAction(action)
    }

    private func sendAction(_ action: WatchToPhoneAction) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(action) else { return }

        let payload: [String: Any] = [WatchSyncConstants.wcActionPayloadKey: data]
        _ = session.transferUserInfo(payload)

        if session.isReachable {
            session.sendMessage(payload, replyHandler: { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.store?.markActionDelivered(id: action.id)
                }
            }, errorHandler: nil)
        }
    }

    private func processReceivedFileData(
        _ data: Data,
        kind: String,
        relativePath: String?,
        sha256: String?
    ) {
        guard let store else { return }

        switch kind {
        case WatchSyncConstants.wcManifestKind:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let manifest = try? decoder.decode(WatchVaultManifest.self, from: data) {
                store.storeManifest(manifest)
                isSyncing = false
                lastErrorMessage = nil
            }

        case WatchSyncConstants.wcImageKind:
            if let relPath = relativePath, let sha256 {
                store.storeThumbnailData(data, relativePath: relPath, sha256: sha256)
            }

        default:
            break
        }
    }
}

// MARK: - WCSessionDelegate

extension WatchSessionManager: WCSessionDelegate {
    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let reachable = session.isReachable
        let activated = (activationState == .activated)
        let errText = error?.localizedDescription
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isActivated = activated
            self.isReachable = reachable
            if let errText {
                self.lastErrorMessage = errText
            } else if activated && self.store?.manifest == nil {
                self.requestSyncNow()
            }
        }
    }

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isReachable = reachable
        }
    }

    nonisolated public func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // Read file & Sendable metadata synchronously before WatchConnectivity cleans up temporary files.
        guard let data = try? Data(contentsOf: file.fileURL) else { return }
        let metadata = file.metadata ?? [:]
        guard let kind = metadata[WatchSyncConstants.wcPayloadKindKey] as? String else { return }
        let relPath = metadata[WatchSyncConstants.wcRelativePathKey] as? String
        let sha256 = metadata[WatchSyncConstants.wcSHA256Key] as? String
        Task { @MainActor [weak self] in
            self?.processReceivedFileData(data, kind: kind, relativePath: relPath, sha256: sha256)
        }
    }

    nonisolated public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WatchSyncConstants.wcContextSummaryKey] as? Data else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let summary = try? decoder.decode(WatchWidgetSummary.self, from: data) else { return }
        Task { @MainActor [weak self] in
            self?.store?.updateSummaryFromContext(summary)
        }
    }

    nonisolated public func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error == nil,
              let data = userInfoTransfer.userInfo[WatchSyncConstants.wcActionPayloadKey] as? Data else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let action = try? decoder.decode(WatchToPhoneAction.self, from: data) else { return }
        let actionID = action.id
        Task { @MainActor [weak self] in
            self?.store?.markActionDelivered(id: actionID)
        }
    }
}
