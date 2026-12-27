//
//  WatchRootView.swift
//  TrackTheLiftsWatch
//

import SwiftUI

struct WatchRootView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var bindableStore = store

        ZStack {
            WatchDesign.canvas.ignoresSafeArea()

            if store.activeWorkout != nil {
                WatchActiveWorkoutView()
            } else if let summary = store.completionSummary {
                WatchWorkoutSummaryView(summary: summary) {
                    store.dismissCompletionSummary()
                }
            } else {
                TabView(selection: $bindableStore.requestedTab) {
                    NavigationStack {
                        WatchHomeView()
                    }
                    .tag(WatchStore.WatchHomeTab.lift)

                    NavigationStack {
                        WatchDailyView()
                    }
                    .tag(WatchStore.WatchHomeTab.daily)
                }
                .tabViewStyle(.page)
            }

            if let celebration = store.hydrationGoalCelebration {
                WatchHydrationCelebrationOverlay(celebration: celebration) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        store.dismissHydrationGoalCelebration()
                    }
                }
                .transition(.opacity)
                .zIndex(20)
            }
        }
        .animation(.easeOut(duration: 0.22), value: store.hydrationGoalCelebration != nil)
        .onAppear {
            store.requestSyncFromPhone()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                store.requestSyncFromPhone()
            }
        }
    }
}
