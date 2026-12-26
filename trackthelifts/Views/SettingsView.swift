//
//  SettingsView.swift
//  TrackTheLifts
//
//  Created by Ashkan Sotoudeh on 2025-07-02.
//

import SwiftUI
import SwiftData
import StoreKit
import CloudKit

struct SettingsView: View {
    var embeddedInNavigationStack: Bool = true

    @EnvironmentObject var revenueCatService: RevenueCatService
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @State private var isPaywallPresented = false
    @State private var isProBenefitsPresented = false
    @State private var selectedProFeature: ProFeature?
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true
    private let notificationService = NotificationService.shared
    @State private var showNotificationDeniedAlert = false
    @State private var showHealthKitDeniedAlert = false
    @State private var showRestoreErrorAlert = false
    @State private var showRestoreResultAlert = false
    @State private var restoreResultMessage = ""

    private let weightUnitPreference = WeightUnitPreference.shared
    @State private var selectedUnit: WeightUnit = WeightUnitPreference.shared.unit
    @State private var previousUnit: WeightUnit?
    @State private var pendingUnit: WeightUnit?
    @State private var showUnitChangeConfirmation = false

    private var themePreference = ThemePreference.shared
    private var restTimerDurationPreference = RestTimerDurationPreference.shared
    private var intensityPreference = IntensityPreference.shared
    private var cloudSyncPreference = CloudSyncPreference.shared
    private var healthKitPreference = HealthKitPreference.shared
    private var dailyPreferences = DailyTrackerPreferences.shared
    private var watchCompanionStatus = WatchCompanionStatus.shared
    @State private var iCloudAccountAvailable = true
    @State private var didJustSyncWatch = false

    // Shared card/typography constants so every section reads as one system.
    private let cardBorder = Color.appBorder
    private let secondaryText = Color.appTextSecondary

    private var remindersToggleBinding: Binding<Bool> {
        Binding(
            get: { notificationService.remindersEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await notificationService.requestAuthorizationIfNeeded()
                        await MainActor.run {
                            if granted {
                                notificationService.remindersEnabled = true
                                notificationService.scheduleDailyReminder()
                            } else {
                                notificationService.remindersEnabled = false
                                showNotificationDeniedAlert = true
                            }
                        }
                    }
                } else {
                    notificationService.remindersEnabled = false
                    notificationService.cancelReminder()
                }
            }
        )
    }

    private var timerSoundBinding: Binding<Bool> {
        Binding(
            get: { TimerSoundPreference.shared.isEnabled },
            set: { TimerSoundPreference.shared.isEnabled = $0 }
        )
    }

    private var restTimerDurationBinding: Binding<TimeInterval> {
        Binding(
            get: { restTimerDurationPreference.duration },
            set: { restTimerDurationPreference.duration = $0 }
        )
    }

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: { notificationService.reminderTime },
            set: { newDate in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                notificationService.setReminderTime(hour: components.hour ?? 18, minute: components.minute ?? 0)
            }
        )
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                NavigationStack {
                    settingsContent
                }
            } else {
                settingsContent
            }
        }
        .fullScreenCover(isPresented: $isPaywallPresented) {
            PaywallView()
        }
        .fullScreenCover(isPresented: $isProBenefitsPresented) {
            ProBenefitsView()
        }
        .proPaywall(feature: $selectedProFeature)
        .alert("Notifications Disabled", isPresented: $showNotificationDeniedAlert) {
            Button("OK") { }
        } message: {
            Text("Enable notifications for ForgeLyte Lift in iOS Settings to turn on reminders.")
        }
        .alert("Apple Health Access Off", isPresented: $showHealthKitDeniedAlert) {
            Button("OK") { }
        } message: {
            Text("Enable Health access for ForgeLyte Lift in iOS Settings to sync with Apple Health.")
        }
        .alert("Restore Failed", isPresented: $showRestoreErrorAlert) {
            Button("OK") { }
        } message: {
            Text(revenueCatService.lastError?.localizedDescription ?? "Couldn't restore your purchases. Please try again.")
        }
        .alert("Restore Purchases", isPresented: $showRestoreResultAlert) {
            Button("OK") { }
        } message: {
            Text(restoreResultMessage)
        }
        .alert("Change Weight Unit?", isPresented: $showUnitChangeConfirmation) {
            Button("Cancel", role: .cancel) {
                cancelPendingWeightUnitChange()
            }
            Button("Convert") {
                confirmPendingWeightUnitChange()
            }
        } message: {
            Text("Switching to \(pendingUnit?.label ?? "") will convert all your logged weights. Continue?")
        }
    }

    private var settingsContent: some View {
        ZStack {
            Color.appCanvas
                .ignoresSafeArea()

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    subscriptionSection
                    appSettingsSection
                    supportSection
                    legalLinksFooter
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerRelativeFrame(.horizontal, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .navigationTitle("Settings")
    }

    // MARK: - Subscription

    @ViewBuilder
    private var subscriptionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Subscription")

            if revenueCatService.currentTier == .pro {
                proMemberRow
            } else {
                freeTierCard
                restorePurchasesButton
            }
        }
    }

    // Subscribed: a compact row is all that's needed here — the full feature list and
    // subscription-management actions live in ProBenefitsView, a tap away.
    private var proMemberRow: some View {
        Button {
            isProBenefitsPresented = true
        } label: {
            HStack(spacing: 12) {
                IconTile(color: .appAccent) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("ForgeLyte Lift Pro")
                        .font(.system(size: 16))
                        .foregroundColor(.appTextPrimary)
                    Text("Tap to view your benefits")
                        .font(.system(size: 13))
                        .foregroundColor(secondaryText)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(secondaryText)
            }
        }
        .buttonStyle(.plain)
        .settingsCard()
    }

    private var freeTierCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Current Plan")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(secondaryText)

                Text(revenueCatService.currentTier.displayName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(revenueCatService.currentTier.features, id: \.self) { feature in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .foregroundColor(.appAccent)
                            .font(.system(size: 12, weight: .bold))

                        Text(feature)
                            .font(.system(size: 13))
                            .foregroundColor(secondaryText)
                    }
                }
            }

            Button {
                isPaywallPresented = true
            } label: {
                HStack {
                    Text(SubscriptionOfferPresentation.settingsUpgradeTitle(
                        isMonthlyTrialEligible: revenueCatService.hasEligibleMonthlyTrial
                    ))
                        .font(.system(size: 16, weight: .semibold))

                    Spacer()

                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Color.onAppAction)
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.top, 8)
        }
        .settingsCard()
    }

    private var restorePurchasesButton: some View {
        Button {
            Task {
                let success = await revenueCatService.restorePurchases()
                if success {
                    restoreResultMessage = revenueCatService.currentTier == .pro
                        ? "Your Pro subscription has been restored."
                        : "No active purchases were found to restore."
                    showRestoreResultAlert = true
                } else {
                    showRestoreErrorAlert = true
                }
            }
        } label: {
            HStack {
                Text("Restore Purchases")
                    .font(.system(size: 16))

                if revenueCatService.isLoading {
                    Spacer()
                    ProgressView()
                        .scaleEffect(0.8)
                }
            }
        }
        .buttonStyle(AppSecondaryButtonStyle())
        .disabled(revenueCatService.isLoading)
    }

    // MARK: - App Settings

    // Every general preference lives in one card, one row per setting, so the page isn't a long
    // scroll of one-row sections each paying for its own header and border.
    private var appSettingsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("App Settings")

            VStack(alignment: .leading, spacing: 16) {
                remindersRow
                rowDivider
                restTimerDurationRow
                rowDivider
                timerSoundRow
                rowDivider
                intensityRow
                rowDivider
                accentColorRow
                rowDivider
                weightUnitRow
                rowDivider
                exportRow
                rowDivider
                icloudSyncRow
                if HealthKitWorkoutService.shared.isHealthDataAvailable {
                    rowDivider
                    appleHealthRow
                }
                if watchCompanionStatus.isSupported {
                    rowDivider
                    appleWatchRow
                }
                rowDivider
                resetOnboardingRow
                #if DEBUG
                rowDivider
                debugSubscriptionRow
                #endif
            }
            .settingsCard()
        }
    }

    private var remindersRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: remindersToggleBinding) {
                HStack(spacing: 12) {
                    IconTile(color: Color(red: 0.90, green: 0.30, blue: 0.24)) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                    }
                    Text("Daily Workout Reminder")
                        .font(.system(size: 16))
                        .foregroundColor(.appTextPrimary)
                }
            }
            .tint(.appToggleTint)

            if notificationService.remindersEnabled {
                DatePicker(
                    "Reminder Time",
                    selection: reminderTimeBinding,
                    displayedComponents: .hourAndMinute
                )
                .tint(.appAccent)
                .foregroundColor(.appTextPrimary)
            }
        }
    }

    private var restTimerDurationRow: some View {
        HStack(spacing: 12) {
            IconTile(color: Color(red: 0.95, green: 0.55, blue: 0.19)) {
                Image(systemName: "timer")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }
            Text("Rest Timer Duration")
                .font(.system(size: 16))
                .foregroundColor(.appTextPrimary)
            Spacer()

            Picker("Rest Timer Duration", selection: restTimerDurationBinding) {
                ForEach(RestTimerDurationPreference.options, id: \.self) { option in
                    Text(RestTimerDurationPreference.label(for: option)).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(.appAccent)
        }
    }

    private var timerSoundRow: some View {
        Toggle(isOn: timerSoundBinding) {
            HStack(spacing: 12) {
                IconTile(color: Color(red: 0.58, green: 0.36, blue: 0.90)) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                }
                Text("Set Timer Sound")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)
            }
        }
        .tint(.appToggleTint)
    }

    private var intensityRow: some View {
        HStack(spacing: 12) {
            IconTile(color: Color(red: 0.88, green: 0.38, blue: 0.50)) {
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Set Effort")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)
                Text("Optional effort rating for each set")
                    .font(.system(size: 10))
                    .foregroundColor(secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer()

            if revenueCatService.canAccess(.effortTracking) {
                Picker("Set Effort", selection: Binding(
                    get: { intensityPreference.mode },
                    set: { intensityPreference.mode = $0 }
                )) {
                    ForEach(IntensityPreferenceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(.appAccent)
            } else {
                Button {
                    selectedProFeature = .effortTracking
                } label: {
                    HStack(spacing: 7) {
                        Text(IntensityAccessPolicy.effectiveMode(
                            selectedMode: intensityPreference.mode,
                            hasProAccess: false
                        ).label)
                            .foregroundColor(secondaryText)
                        ProBadge()
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundColor(secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var accentColorRow: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                IconTile(color: themePreference.accentColor) {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                }
                Text("Accent Color")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)
                Spacer()
                if !revenueCatService.canAccess(.accentThemes) {
                    ProBadge()
                }
            }

            HStack(spacing: 0) {
                ForEach(AppTheme.allCases) { theme in
                    Button {
                        if theme == .indigo || revenueCatService.canAccess(.accentThemes) {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.15)) {
                                themePreference.select(theme)
                            }
                        } else {
                            selectedProFeature = .accentThemes
                        }
                    } label: {
                        accentSwatch(for: theme)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func accentSwatch(for theme: AppTheme) -> some View {
        ZStack {
            Circle()
                .fill(theme.color)
                .frame(width: 30, height: 30)
                .overlay(
                    Circle().strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                )
            if themePreference.theme == theme {
                Circle()
                    .stroke(Color.white, lineWidth: 2)
                    .frame(width: 38, height: 38)
            }
            if theme != .indigo && !revenueCatService.canAccess(.accentThemes) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(theme.contrastingForeground)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .contentShape(Rectangle())
    }

    private var weightUnitRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconTile(color: Color(red: 0.20, green: 0.48, blue: 0.96)) {
                    Image(systemName: "scalemass.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                }
                Text("Weight Unit")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)
                Spacer()
            }

            Picker("Weight Unit", selection: weightUnitSelectionBinding) {
                ForEach(WeightUnit.allCases, id: \.self) { unit in
                    Text(unit.label).tag(unit)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var exportRow: some View {
        ShareLink(
            item: WorkoutCSVDocument(text: WorkoutExportService.buildCSV(in: modelContext)),
            preview: SharePreview("Workout History.csv")
        ) {
            HStack(spacing: 12) {
                IconTile(color: Color(red: 0.30, green: 0.72, blue: 0.40)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                }
                Text("Export Workout History (CSV)")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)

                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    private var icloudSyncBinding: Binding<Bool> {
        Binding(
            get: { cloudSyncPreference.isEnabled },
            set: { cloudSyncPreference.isEnabled = $0 }
        )
    }

    private var icloudSyncRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            if revenueCatService.canAccess(.icloudSync) {
                Toggle(isOn: icloudSyncBinding) {
                    icloudSyncLabel
                }
                .tint(.appToggleTint)

                if cloudSyncPreference.isEnabled {
                    Text(icloudStatusText)
                        .font(.system(size: 13))
                        .foregroundColor(secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if revenueCatService.isInFreeTrial {
                HStack(spacing: 12) {
                    icloudSyncLabel
                    Spacer()
                    ProBadge()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundColor(secondaryText)
                }

                Text("Available after your trial so your workouts stay on this device if you cancel.")
                    .font(.system(size: 13))
                    .foregroundColor(secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button {
                    selectedProFeature = .icloudSync
                } label: {
                    HStack(spacing: 12) {
                        icloudSyncLabel
                        Spacer()
                        ProBadge()
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundColor(secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .task {
            let status = try? await CKContainer(
                identifier: CloudSyncPreference.containerIdentifier
            ).accountStatus()
            iCloudAccountAvailable = status == .available
        }
    }

    /// Honest status for the live store. Success copy is shown only when CloudKit actually
    /// opened (`isStoreMirrored`); otherwise Settings surfaces the last store-open message.
    private var icloudStatusText: String {
        if cloudSyncPreference.isStoreMirrored {
            if let message = cloudSyncPreference.lastStoreOpenMessage, !message.isEmpty {
                return message
            }
            return iCloudAccountAvailable
                ? "Your workouts, routines, and exercises back up to your iCloud and stay in sync across your devices."
                : "Sign in to iCloud in iOS Settings to start syncing. Your data stays safe on this device until then."
        }
        if let message = cloudSyncPreference.lastStoreOpenMessage, !message.isEmpty {
            return message
        }
        if !iCloudAccountAvailable {
            return "Sign in to iCloud in iOS Settings to start syncing. Your data stays safe on this device until then."
        }
        return "iCloud is not mirroring this device yet."
    }

    private var icloudSyncLabel: some View {
        HStack(spacing: 12) {
            IconTile(color: Color(red: 0.25, green: 0.51, blue: 0.95)) {
                Image(systemName: "icloud.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }
            Text("iCloud Sync")
                .font(.system(size: 16))
                .foregroundColor(.appTextPrimary)
        }
    }

    private var appleHealthBinding: Binding<Bool> {
        Binding(
            get: { healthKitPreference.isEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await HealthKitWorkoutService.shared.enableIfAuthorized()
                        await MainActor.run {
                            if !granted {
                                showHealthKitDeniedAlert = true
                            }
                        }
                    }
                } else {
                    healthKitPreference.isEnabled = false
                }
            }
        )
    }

    private var appleHealthRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: appleHealthBinding) {
                HStack(spacing: 12) {
                    IconTile(color: Color(red: 1.00, green: 0.27, blue: 0.35)) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                    }
                    Text("Apple Health")
                        .font(.system(size: 16))
                        .foregroundColor(.appTextPrimary)
                }
            }
            .tint(.appToggleTint)

            if healthKitPreference.isEnabled {
                Text("Completed workouts are saved to Apple Health as Strength Training. Your log in ForgeLyte Lift is unchanged if you turn this off.")
                    .font(.system(size: 13))
                    .foregroundColor(secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if HealthKitWeightService.shared.isHealthDataAvailable {
                Divider()
                    .background(cardBorder)
                    .padding(.vertical, 2)

                if revenueCatService.canAccess(.weightTracking) {
                    Toggle(isOn: appleHealthWeightBinding) {
                        HStack(spacing: 12) {
                            IconTile(color: ProFeature.weightTracking.iconColor) {
                                Image(systemName: "scalemass.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sync Body Weight")
                                    .font(.system(size: 15))
                                    .foregroundColor(.appTextPrimary)
                                Text("Read & save weigh-ins with Apple Health")
                                    .font(.system(size: 11))
                                    .foregroundColor(secondaryText)
                            }
                        }
                    }
                    .tint(.appToggleTint)
                } else {
                    Button {
                        selectedProFeature = .weightTracking
                    } label: {
                        HStack(spacing: 12) {
                            IconTile(color: ProFeature.weightTracking.iconColor) {
                                Image(systemName: "scalemass.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sync Body Weight")
                                    .font(.system(size: 15))
                                    .foregroundColor(.appTextPrimary)
                                Text("Apple Health weight sync")
                                    .font(.system(size: 11))
                                    .foregroundColor(secondaryText)
                            }
                            Spacer()
                            ProBadge()
                            Image(systemName: "lock.fill")
                                .font(.system(size: 10))
                                .foregroundColor(secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var appleWatchRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                IconTile(color: .appAccent) {
                    Image(systemName: "applewatch")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.onAppAccent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Watch")
                        .font(.system(size: 16))
                        .foregroundColor(.appTextPrimary)

                    Text(appleWatchStatusSubtitle)
                        .font(.system(size: 12))
                        .foregroundColor(secondaryText)
                }

                Spacer(minLength: 8)

                if watchCompanionStatus.isPaired {
                    if watchCompanionStatus.isWatchAppInstalled {
                        Button {
                            Haptics.selection()
                            WatchConnectivityManager.shared.syncToWatch(immediate: true)
                            didJustSyncWatch = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                didJustSyncWatch = false
                            }
                        } label: {
                            Text(didJustSyncWatch ? "Synced" : "Sync Now")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.appAccent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.appElevatedSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(Color.appBorder, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            Haptics.selection()
                            watchCompanionStatus.hasSeenAnnouncement = true
                            openURL(AppLinks.appleWatchApp)
                        } label: {
                            Text("Install")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.onAppAccent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.appAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Text(appleWatchDetailCopy)
                .font(.system(size: 13))
                .foregroundColor(secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var appleWatchStatusSubtitle: String {
        if !watchCompanionStatus.isPaired {
            return "Companion app included"
        }
        if !watchCompanionStatus.isWatchAppInstalled {
            return "Ready to install"
        }
        return watchCompanionStatus.isReachable ? "Connected" : "Installed"
    }

    private var appleWatchDetailCopy: String {
        if !watchCompanionStatus.isPaired {
            return "Pair an Apple Watch to log sets, run automatic rest timers, and track live heart rate from your wrist."
        }
        if !watchCompanionStatus.isWatchAppInstalled {
            return "Tap Install to open the Watch app on your iPhone and add ForgeLyte Lift to your Apple Watch."
        }
        return "Routines, active workouts, rest timers, and Pro quick-loggers sync automatically with your Apple Watch."
    }

    private var appleHealthWeightBinding: Binding<Bool> {
        Binding(
            get: { dailyPreferences.healthKitWeightSyncEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await HealthKitWeightService.shared.enableSync()
                        if granted {
                            AnalyticsService.track(.bodyWeightHealthSyncToggled(enabled: true))
                            let importedCount = await HealthKitWeightService.shared.syncFromAppleHealth(
                                in: modelContext,
                                hasProAccess: revenueCatService.canAccess(.weightTracking)
                            )
                            if importedCount > 0 {
                                AnalyticsService.track(.bodyWeightHealthSynced(importedCount: importedCount))
                            }
                        } else {
                            await MainActor.run {
                                showHealthKitDeniedAlert = true
                            }
                        }
                    }
                } else {
                    HealthKitWeightService.shared.disableSync()
                    AnalyticsService.track(.bodyWeightHealthSyncToggled(enabled: false))
                }
            }
        )
    }

    private var resetOnboardingRow: some View {
        Button {
            hasCompletedOnboarding = false
        } label: {
            HStack(spacing: 12) {
                IconTile(color: Color(red: 0.40, green: 0.40, blue: 0.43)) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                }
                Text("Reset Onboarding")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)

                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    #if DEBUG
    private var debugSubscriptionRow: some View {
        HStack(spacing: 12) {
            IconTile(color: Color(red: 0.40, green: 0.40, blue: 0.43)) {
                Image(systemName: "hammer.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Debug Subscription Tier")
                    .font(.system(size: 16))
                    .foregroundColor(.appTextPrimary)
                Text("Overrides RevenueCat in Debug builds only")
                    .font(.system(size: 10))
                    .foregroundColor(secondaryText)
            }

            Spacer()

            Picker("Debug Subscription Tier", selection: $revenueCatService.debugTierOverride) {
                Text("Auto").tag(Optional<SubscriptionTier>.none)
                Text("Free").tag(Optional(SubscriptionTier.free))
                Text("Pro").tag(Optional(SubscriptionTier.pro))
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(.appAccent)
        }
    }
    #endif

    // MARK: - Support

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Support")

            VStack(alignment: .leading, spacing: 16) {
                supportLinkRow(
                    title: "Manage Subscription",
                    systemImage: "creditcard.fill",
                    color: Color(red: 0.20, green: 0.48, blue: 0.96),
                    destination: AppLinks.manageSubscription
                )
                rowDivider
                supportLinkRow(
                    title: "ForgeLyte Lift Website",
                    systemImage: "globe",
                    color: Color(red: 0.58, green: 0.36, blue: 0.90),
                    destination: AppLinks.website
                )
                rowDivider
                supportLinkRow(
                    title: "Send Feedback",
                    systemImage: "bubble.left.and.bubble.right.fill",
                    color: Color(red: 0.90, green: 0.30, blue: 0.24),
                    destination: AppLinks.feedback
                )
                rowDivider
                shareAppRow
                rowDivider
                reviewAppRow
                rowDivider
                whatsNewRow
                rowDivider
                versionRow
            }
            .settingsCard()
        }
    }

    private func supportLinkRow(
        title: String,
        systemImage: String,
        color: Color,
        destination: URL
    ) -> some View {
        Link(destination: destination) {
            supportRowLabel(
                title: title,
                systemImage: systemImage,
                color: color,
                trailingImage: "arrow.up.right"
            )
        }
        .buttonStyle(.plain)
    }

    private var shareAppRow: some View {
        ShareLink(item: AppLinks.shareMessage) {
            supportRowLabel(
                title: "Share ForgeLyte Lift",
                systemImage: "square.and.arrow.up.fill",
                color: Color(red: 0.30, green: 0.72, blue: 0.40)
            )
        }
        .buttonStyle(.plain)
    }

    private var reviewAppRow: some View {
        Button {
            if let reviewURL = AppLinks.appStoreReview {
                openURL(reviewURL)
            } else {
                requestReview()
            }
        } label: {
            supportRowLabel(
                title: "Review ForgeLyte Lift",
                systemImage: "star.fill",
                color: Color(red: 0.95, green: 0.55, blue: 0.19)
            )
        }
        .buttonStyle(.plain)
    }

    private var whatsNewRow: some View {
        NavigationLink {
            WhatsNewView()
        } label: {
            supportRowLabel(
                title: "What's New",
                systemImage: "sparkles",
                color: Color(red: 0.88, green: 0.38, blue: 0.50),
                trailingImage: "chevron.right"
            )
        }
        .buttonStyle(.plain)
    }

    private var versionRow: some View {
        HStack(spacing: 12) {
            IconTile(color: Color(red: 0.40, green: 0.40, blue: 0.43)) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }

            Text(AppVersion.displayName)
                .font(.system(size: 16))
                .foregroundColor(.appTextPrimary)

            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private func supportRowLabel(
        title: String,
        systemImage: String,
        color: Color,
        trailingImage: String? = nil
    ) -> some View {
        HStack(spacing: 12) {
            IconTile(color: color) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
            }

            Text(title)
                .font(.system(size: 16))
                .foregroundColor(.appTextPrimary)

            Spacer()

            if let trailingImage {
                Image(systemName: trailingImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(secondaryText)
            }
        }
        .contentShape(Rectangle())
    }

    private var legalLinksFooter: some View {
        HStack(spacing: 10) {
            Spacer()

            Link("Terms of Service", destination: AppLinks.termsOfService)

            Text("•")
                .accessibilityHidden(true)

            Link("Privacy Policy", destination: AppLinks.privacyPolicy)

            Spacer()
        }
        .font(.system(size: 13))
        .foregroundColor(secondaryText)
        .tint(secondaryText)
    }

    // MARK: - Shared building blocks

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.appUtility)
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundColor(.appTextSecondary)
    }

    private var rowDivider: some View {
        Divider()
            .background(cardBorder)
    }

    private var weightUnitSelectionBinding: Binding<WeightUnit> {
        Binding(
            get: { selectedUnit },
            set: { requestedUnit in
                guard requestedUnit != selectedUnit else { return }
                previousUnit = selectedUnit
                pendingUnit = requestedUnit
                showUnitChangeConfirmation = true
            }
        )
    }

    private func cancelPendingWeightUnitChange() {
        previousUnit = nil
        pendingUnit = nil
    }

    private func confirmPendingWeightUnitChange() {
        guard let previousUnit, let pendingUnit else { return }

        convertAllStoredWeights(from: previousUnit, to: pendingUnit)
        weightUnitPreference.unit = pendingUnit
        selectedUnit = pendingUnit
        self.previousUnit = nil
        self.pendingUnit = nil
    }

    private func convertAllStoredWeights(from oldUnit: WeightUnit, to newUnit: WeightUnit) {
        do {
            let sets = try modelContext.fetch(FetchDescriptor<ExerciseSet>())
            for set in sets where set.weight != 0 {
                set.weight = oldUnit.convertForStorage(set.weight, to: newUnit)
            }

            let templateExercises = try modelContext.fetch(FetchDescriptor<WorkoutTemplateExercise>())
            for templateExercise in templateExercises where templateExercise.targetWeight != 0 {
                templateExercise.targetWeight = oldUnit.convertForStorage(templateExercise.targetWeight, to: newUnit)
            }

            try modelContext.save()
        } catch {
            print("Failed to convert stored weights: \(error)")
        }
    }
}

private extension View {
    /// The dark rounded card chrome (fill + border + inset padding) shared by every Settings card.
    func settingsCard() -> some View {
        self
            .padding(16)
            .background(Color.appSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppDesign.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppDesign.cardRadius, style: .continuous)
                    .strokeBorder(Color.appBorder, lineWidth: 1)
            }
    }
}

#Preview {
    SettingsView()
        .environmentObject(RevenueCatService.shared)
        .modelContainer(for: [Workout.self, Exercise.self, ExerciseSet.self, WorkoutTemplateExercise.self])
}
