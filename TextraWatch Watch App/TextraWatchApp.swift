//
//  TextraWatchApp.swift
//  TextraWatch Watch App
//
//  Apple Watch companion entry point handling WatchConnectivity lifecycle
//  and deep links from Watch Complications (`textra-watch://`).
//

import SwiftUI

public enum WatchRoute: Hashable {
    case tasks
    case settings
    case note(String)
}

@main
struct TextraWatchApp: App {
    @State private var store = WatchStore()
    @State private var sessionManager = WatchSessionManager()
    @State private var navigationPath: [WatchRoute] = []
    @State private var isDictationPresented: Bool = false

    var body: some Scene {
        WindowGroup {
            WatchHomeView(
                store: store,
                sessionManager: sessionManager,
                navigationPath: $navigationPath,
                isDictationPresented: $isDictationPresented
            )
            .onAppear {
                sessionManager.configure(store: store)
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "textra-watch" else { return }
        let host = (url.host ?? "").lowercased()
        switch host {
        case "dictate":
            isDictationPresented = true
        case "tasks":
            navigationPath = [.tasks]
        case "daily":
            if let daily = store.dailyNote {
                navigationPath = [.note(daily.relativePath)]
            }
        default:
            break
        }
    }
}
