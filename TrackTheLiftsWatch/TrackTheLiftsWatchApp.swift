//
//  TrackTheLiftsWatchApp.swift
//  TrackTheLiftsWatch
//

import SwiftUI

@main
struct TrackTheLiftsWatchApp: App {
    @State private var store = WatchStore.shared
    @State private var healthManager = WatchWorkoutHealthManager.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(store)
                .environment(healthManager)
                .tint(store.accentColor)
                .onOpenURL { url in
                    handleDeepLink(url)
                }
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == WatchSyncConstants.deepLinkScheme else { return }
        switch url.host {
        case "daily":
            store.requestedTab = .daily
        case "rest":
            if store.restTimer?.isRunning == true {
                store.isRestTimerOverlayPresented = true
            }
        default:
            store.requestedTab = .lift
        }
    }
}
