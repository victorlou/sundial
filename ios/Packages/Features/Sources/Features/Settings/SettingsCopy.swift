import Foundation

/// Settings' words (design §7), as pure functions so tests can check them.
enum SettingsCopy {
    /// A day start as a time of day in the user's format: "5:00 AM", "05:00".
    static func time(_ minutes: Int, locale: Locale = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let instant = Date(timeIntervalSince1970: TimeInterval(minutes * 60))
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt)
        style.calendar = calendar
        return instant.formatted(style)
    }

    /// "0.1.0 (1)"
    static func version(_ version: SettingsModel.AppVersion, locale: Locale = .current) -> String {
        String(localized: "\(version.version) (\(version.build))", bundle: .module, locale: locale)
    }

    /// The confirmation's message when removing a slot (DM-19).
    static func removeMessage(anytimeName: String?, locale: Locale = .current) -> String {
        let anytime = anytimeName ?? String(localized: "Anytime", bundle: .module, locale: locale)
        return String(localized: "Its tasks show under \(anytime) until you move them. Their history is kept.", bundle: .module, locale: locale)
    }
}
