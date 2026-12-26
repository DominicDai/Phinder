import SwiftUI

@main struct PreferencesChecks {
    @MainActor static func main() {
        let suite = "PhinderChecks." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        @AppStorage(Preference.counts, store: defaults) var counts = true
        @AppStorage(Preference.hover, store: defaults) var hover = true
        @AppStorage(Preference.quality, store: defaults) var quality = CompressionQuality.balanced
        precondition(counts && hover && quality.rawValue == 1)
        counts = false
        precondition(!counts && hover)
        hover = false
        for level in CompressionQuality.allCases {
            quality = level
            precondition(defaults.integer(forKey: Preference.quality) == level.rawValue)
        }
        let currentTask = quality
        quality = .balanced
        precondition(currentTask == .high && !hover && !counts)
        print("PASS preference storage, independence and quality mapping")
    }
}
