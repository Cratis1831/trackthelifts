import Foundation

enum SubscriptionTier: String, CaseIterable, Identifiable {
    case free
    case pro

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .free: return "Free"
        case .pro: return "Pro"
        }
    }

    var features: [String] {
        switch self {
        case .free:
            return [
                "Unlimited workout logging",
                "Complete workout history",
                "Built-in exercise library",
                "Previous-session values",
                "Automatic rest timer",
                "Basic PR detection and celebrations",
                "Basic progress dashboard",
                "Apple Watch companion app & rest timer",
                "Pounds/kilograms, reminders, and CSV export",
            ]
        case .pro:
            return ["Everything in Free"] + ProFeature.allCases.map(\.title)
        }
    }
}

enum ProFeature: String, CaseIterable, Identifiable {
    case icloudSync
    case supplementTracking
    case weightTracking
    case hydrationTracking
    case unlimitedRoutines
    case advancedProgress
    case effortTracking
    case supersets
    case accentThemes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .icloudSync: return "iCloud Sync & Backup"
        case .supplementTracking: return "Supplement Tracking & Reminders"
        case .weightTracking: return "Body Weight Tracking"
        case .hydrationTracking: return "Hydration Tracking"
        case .unlimitedRoutines: return "Unlimited Routines"
        case .advancedProgress: return "Advanced Progress Analytics"
        case .effortTracking: return "RPE and RIR Tracking"
        case .supersets: return "Supersets"
        case .accentThemes: return "Every Accent Theme"
        }
    }

    var description: String {
        switch self {
        case .icloudSync:
            return "Keep every workout backed up to your iCloud and in sync across all your devices."
        case .supplementTracking:
            return "Organize your daily supplement stack by time of day with streaks and custom reminders."
        case .weightTracking:
            return "Log daily weigh-ins manually or sync with Apple Health, with weekly averages and trends."
        case .hydrationTracking:
            return "Hit your daily water target with quick-pour logging, 7-day charts, and hydration reminders."
        case .unlimitedRoutines:
            return "Create as many reusable workout routines as you need. Free includes three of your own, plus starter routines."
        case .advancedProgress:
            return "See detailed volume and estimated one-rep-max trends over time."
        case .effortTracking:
            return "Track how hard each set feels with optional RPE or reps-in-reserve ratings."
        case .supersets:
            return "Pair exercises into supersets while building routines or logging workouts."
        case .accentThemes:
            return "Personalize ForgeLyte Lift with every available accent color."
        }
    }

    var systemImage: String {
        switch self {
        case .icloudSync: return "icloud.fill"
        case .supplementTracking: return "pills.fill"
        case .weightTracking: return "scalemass.fill"
        case .hydrationTracking: return "drop.fill"
        case .unlimitedRoutines: return "list.bullet.rectangle.portrait"
        case .advancedProgress: return "chart.xyaxis.line"
        case .effortTracking: return "gauge.with.dots.needle.50percent"
        case .supersets: return "link"
        case .accentThemes: return "paintpalette.fill"
        }
    }

    /// iCloud uses a separate CloudKit store. If a trial user opted in and then cancelled,
    /// the next launch would open the empty local store and look like their log disappeared.
    var isIncludedInFreeTrial: Bool {
        self != .icloudSync
    }

    var onboardingCaption: String {
        switch self {
        case .icloudSync:
            return "After you subscribe"
        case .supplementTracking:
            return "Daily stack, streaks & reminders"
        case .weightTracking:
            return "Manual or Apple Health sync"
        case .hydrationTracking:
            return "Daily goal, quick pour & charts"
        case .unlimitedRoutines:
            return "More than three of your own"
        case .advancedProgress:
            return "Volume and estimated 1RM"
        case .effortTracking:
            return "Rate sets with RPE or RIR"
        case .supersets:
            return "Pair lifts in one session"
        case .accentThemes:
            return "Every accent color"
        }
    }

    static var trialIncluded: [ProFeature] {
        allCases.filter(\.isIncludedInFreeTrial)
    }
}

enum SubscriptionAccessPolicy {
    static let freeRoutineLimit = 3

    static func canAccess(
        _ feature: ProFeature,
        tier: SubscriptionTier,
        isInFreeTrial: Bool = false
    ) -> Bool {
        guard tier == .pro else { return false }
        if isInFreeTrial && !feature.isIncludedInFreeTrial {
            return false
        }
        return true
    }

    static func effectiveTier(
        entitlementTier: SubscriptionTier,
        debugOverride: SubscriptionTier?
    ) -> SubscriptionTier {
        debugOverride ?? entitlementTier
    }

    static func userCreatedRoutineCount(from templates: [WorkoutTemplate]) -> Int {
        templates.filter { !$0.isStarterRoutine }.count
    }

    static func canCreateRoutine(existingCount: Int, tier: SubscriptionTier) -> Bool {
        tier == .pro || existingCount < freeRoutineLimit
    }

    static func canCopyRoutineSource(
        existingCount: Int,
        sourceContainsSupersets: Bool,
        tier: SubscriptionTier
    ) -> Bool {
        canCreateRoutine(existingCount: existingCount, tier: tier)
            && (tier == .pro || !sourceContainsSupersets)
    }
}

enum RevenueCatError: Error, LocalizedError {
    case notConfigured
    case purchaseFailed(Error)
    case restoreFailed(Error)
    case invalidProduct
    case userCancelled
    case offeringsLoadFailed(Error)
    case noOfferingsAvailable

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "RevenueCat is not configured"
        case .purchaseFailed(let error):
            return "Purchase failed: \(error.localizedDescription)"
        case .restoreFailed(let error):
            return "Restore failed: \(error.localizedDescription)"
        case .invalidProduct:
            return "Invalid product"
        case .userCancelled:
            return "User cancelled the purchase"
        case .offeringsLoadFailed(let error):
            return "Couldn't load subscription plans: \(error.localizedDescription)"
        case .noOfferingsAvailable:
            return "No subscription plans are available right now."
        }
    }
}
