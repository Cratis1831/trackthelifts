//
//  AppSupport.swift
//  TrackTheLifts
//

import Foundation

enum AppLinks {
    static let manageSubscription = URL(string: "https://apps.apple.com/account/subscriptions")!
    static let website = URL(string: "https://forgelyte-lift.vercel.app/")!
    static let feedback = URL(string: "https://forgelyte-lift.vercel.app/feedback/")!
    static let termsOfService = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyPolicy = URL(string: "https://forgelyte-lift.vercel.app/privacy-policy/")!

    /// Opens the review composer directly once the App Store listing is available publicly.
    static let appStoreReview = URL(string: "https://apps.apple.com/app/id6751346666?action=write-review")

    static let shareMessage = "Build strength and track every lift with ForgeLyte Lift: \(website.absoluteString)"

    /// Opens Apple's companion Watch app on iPhone so users with a paired Apple Watch can
    /// install ForgeLyte Lift on their wrist in one tap.
    static let appleWatchApp = URL(string: "itms-watchs://")!
}

enum AppVersion {
    static var marketingVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    static var displayName: String {
        "Version \(marketingVersion)"
    }
}

struct AppRelease: Identifiable {
    let version: String
    let notes: [String]

    var id: String { version }
}

enum ReleaseCatalog {
    static var current: AppRelease? {
        releases.first { $0.version == AppVersion.marketingVersion }
    }

    static let releases = [
        AppRelease(
            version: "2.1.0",
            notes: [
                "New Apple Watch app: start from your routines or mirror an active iPhone workout, enter weight & reps with the Digital Crown or numeric keypad, edit or remove sets, run automatic rest timers, and track live Heart Rate & Calories with Apple Health.",
                "Watch Face Complications & Smart Stack widget: quick-launch ForgeLyte Lift, follow active set progress, or glance at your live rest countdown right from your watch face.",
                "Pro on Apple Watch: your chosen accent theme, RPE/RIR effort logging, supersets, plus 1-tap Hydration quick-pours and Supplement check-offs.",
                "Hydration upgrades on iPhone & Watch: quick-subtract buttons to undo accidental pours, plus a new rising-wave celebration when you hit your daily water goal.",
            ]
        ),
        AppRelease(
            version: "2.0.0",
            notes: [
                "New Daily tab (Pro): track your supplements with daily schedules and custom reminders, body weight (manual or Apple Health sync) with weekly averages, and daily hydration with quick-pour logging and 7-day charts.",
                "Shareable workout and PR cards: generate polished summary cards for Instagram and TikTok right from workout completion or history.",
                "Settings now lives behind the gear button on your Profile tab to make room for the new Daily tab.",
            ]
        ),
        AppRelease(
            version: "1.0.9",
            notes: [
                "Bug Fixes & UI Improvements"
            ]
        ),
        AppRelease(
            version: "1.0.8",
            notes: [
                "Try Pro free for 1 week on Monthly: unlimited routines, RPE and RIR, charts, supersets, and every accent theme.",
                "Save completed workouts to Apple Health as Strength Training when you turn that on in Settings.",
                "Start from free Push, Pull, Legs, and Full Body routines.",
            ]
        ),
        AppRelease(
            version: "1.0.6",
            notes: [
                "iCloud Sync & Backup (Pro): keep every workout backed up to your iCloud and in sync across your devices. Turn it on in Settings.",
                "The rest timer now lives in the Dynamic Island and on your Lock Screen, so you can watch the countdown without reopening the app.",
                "Choose from Weekly, Monthly, Annual, or Lifetime Pro access in the refreshed plan selector."
            ]
        ),
        AppRelease(
            version: "1.0.4",
            notes: [
                "Fixed minor bug for lbs/kg conversion."
            ]
        ),
        AppRelease(
            version: "1.0.3",
            notes: [
                "A new Support section makes it easy to manage your subscription, send feedback, share ForgeLyte Lift, review the app, and find legal information."
            ]
        )
    ]
}

/// Remembers which marketing version's What's New sheet the user has already dismissed.
/// Clearing app data or reinstalling resets this, so the current notes show again.
@Observable
final class WhatsNewPreference {
    static let shared = WhatsNewPreference()

    @ObservationIgnored
    private let userDefaults: UserDefaults

    @ObservationIgnored
    private let seenVersionKey = "lastSeenWhatsNewVersion"

    private(set) var lastSeenVersion: String {
        didSet { userDefaults.set(lastSeenVersion, forKey: seenVersionKey) }
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.lastSeenVersion = userDefaults.string(forKey: seenVersionKey) ?? ""
    }

    func shouldPresent(
        currentVersion: String = AppVersion.marketingVersion,
        hasCompletedOnboarding: Bool
    ) -> Bool {
        guard hasCompletedOnboarding, !currentVersion.isEmpty, currentVersion != "—" else { return false }
        guard let current = ReleaseCatalog.releases.first(where: { $0.version == currentVersion }),
              !current.notes.isEmpty else { return false }
        return lastSeenVersion != currentVersion
    }

    func markCurrentVersionSeen(_ version: String = AppVersion.marketingVersion) {
        lastSeenVersion = version
    }
}

extension Optional {
    /// CloudKit requires to-many relationships to be optional. These helpers keep append/remove
    /// working when the stored array is `nil` (a record that arrived before its children).
    mutating func append<Element>(_ element: Element) where Wrapped == [Element] {
        var items = self ?? []
        items.append(element)
        self = items
    }

    mutating func removeAll<Element>(
        where shouldBeRemoved: (Element) -> Bool
    ) where Wrapped == [Element] {
        var items = self ?? []
        items.removeAll(where: shouldBeRemoved)
        self = items
    }
}
