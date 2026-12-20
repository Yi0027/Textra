//
//  WatchSettingsView.swift
//  TextraWatch Watch App
//
//  Watch-specific image cache/placeholder settings and sync diagnostics.
//

import SwiftUI
import WatchKit

struct WatchSettingsView: View {
    @Bindable var store: WatchStore
    @Bindable var sessionManager: WatchSessionManager

    private var formattedCacheSize: String {
        ByteCountFormatter.string(fromByteCount: store.cachedImageBytes, countStyle: .file)
    }

    var body: some View {
        Form {
            Section("Images in Notes") {
                Picker("Display Mode", selection: Binding(
                    get: { store.imageCacheMode },
                    set: { newMode in
                        store.imageCacheMode = newMode
                        if newMode == .cachedThumbnails {
                            sessionManager.requestSyncNow()
                        }
                    }
                )) {
                    Text("Placeholders Only").tag(WatchImageCacheMode.placeholdersOnly)
                    Text("Cache Thumbnails").tag(WatchImageCacheMode.cachedThumbnails)
                }

                Text(
                    store.imageCacheMode == .placeholdersOnly
                        ? "Images appear as compact placeholders to save Watch storage and battery."
                        : "Downloads compressed 400px thumbnails for offline viewing on your Watch."
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Section("Photo Cache") {
                HStack {
                    Text("Used Space")
                    Spacer()
                    Text(formattedCacheSize)
                        .foregroundStyle(.secondary)
                }

                Button("Clear Photo Cache", role: .destructive) {
                    WKInterfaceDevice.current().play(.click)
                    store.clearImageCache()
                }
                .disabled(store.cachedImageBytes == 0)
            }

            Section("Sync") {
                HStack {
                    Text("iPhone")
                    Spacer()
                    Text(sessionManager.isReachable ? "Connected" : "Background")
                        .foregroundStyle(sessionManager.isReachable ? .green : .secondary)
                }

                if let syncedAt = store.manifest?.syncedAt {
                    HStack {
                        Text("Last Sync")
                        Spacer()
                        Text(syncedAt, style: .relative)
                            .foregroundStyle(.secondary)
                    }
                }

                if !store.pendingActions.isEmpty {
                    HStack {
                        Text("Pending Uploads")
                        Spacer()
                        Text("\(store.pendingActions.count)")
                            .foregroundStyle(.orange)
                    }
                }

                Button {
                    sessionManager.requestSyncNow()
                } label: {
                    if sessionManager.isSyncing {
                        ProgressView()
                    } else {
                        Text("Sync Now")
                    }
                }
                .disabled(sessionManager.isSyncing)
            }
        }
        .navigationTitle("Watch Settings")
    }
}
