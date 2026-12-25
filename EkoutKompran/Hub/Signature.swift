import Foundation

/// Until when iOS lets the app open. Signed with a free Apple ID it lasts seven days: the date is in
/// the profile put in the app by Sideloadly or AltStore. Past it, iOS says « Mes Applis » is no longer
/// available; nothing is lost, and signing again (without deleting the app) brings everything back.
enum Signature {
    /// Nil when the app was signed another way (nothing to watch then).
    static let end: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return expiry(in: data)
    }()

    /// AltStore leaves this key in every app it signs. It then renews the app from outside, without
    /// touching it: the date in the app stays the first one, and the real one is only known by AltStore.
    static let byAltStore = ProcessInfo.processInfo.environment["LAB_ALTSTORE"] != nil || Bundle.main.object(forInfoDictionaryKey: "ALTBundleIdentifier") != nil

    enum Situation: Equatable {
        case until(Date)
        /// Renewed since or not, it opens at least until then.
        case atLeast(Date)
        /// It still opens after its date: AltStore renewed it.
        case renewed
    }

    static func situation(_ end: Date, byAltStore: Bool, now: Date = Date()) -> Situation {
        guard byAltStore else { return .until(end) }
        return end > now ? .atLeast(end) : .renewed
    }

    /// When to think of AltStore, whatever it did meanwhile: a day before the first end, then every six days.
    static func weekly(from end: Date, count: Int, now: Date = Date()) -> [Date] {
        let first = end.addingTimeInterval(-86_400), period = 6 * 86_400.0
        let gone = max(0, (now.timeIntervalSince(first) / period).rounded(.up))
        return (0..<count).map { first.addingTimeInterval((gone + Double($0)) * period) }
    }

    /// The profile is a signed envelope around a plain property list.
    static func expiry(in profile: Data) -> Date? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let stop = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex)
        else { return nil }
        let plist = Data(profile[start.lowerBound..<stop.upperBound])
        let content = try? PropertyListSerialization.propertyList(from: plist, format: nil)
        return (content as? [String: Any])?["ExpirationDate"] as? Date
    }

    enum Urgency { case calm, soon, now }

    static func urgency(_ end: Date, now: Date = Date()) -> Urgency {
        let left = end.timeIntervalSince(now)
        return left < 86_400 ? .now : left < 2.5 * 86_400 ? .soon : .calm
    }

    /// "encore 6 jours", "encore 1 jour", "encore 5 h", "encore 20 min"
    static func left(_ end: Date, now: Date = Date()) -> String {
        let seconds = Int(max(0, end.timeIntervalSince(now)))
        let days = seconds / 86_400
        if days >= 1 { return "encore \(days) jour\(days > 1 ? "s" : "")" }
        if seconds >= 3600 { return "encore \(seconds / 3600) h" }
        return "encore \(max(1, seconds / 60)) min"
    }

    /// "mardi 6 janvier à 07:58"
    static func day(_ date: Date) -> String { format(date, "EEEE d MMMM 'à' HH:mm") }

    /// "6 janvier"
    static func date(_ date: Date) -> String { format(date, "d MMMM") }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// Not in the middle of the night: between 9 h and 21 h, always earlier rather than later.
    static func daytime(_ date: Date, calendar: Calendar = .current) -> Date {
        let hour = calendar.component(.hour, from: date)
        if hour >= 21 { return calendar.date(bySettingHour: 20, minute: 30, second: 0, of: date) ?? date }
        if hour < 9, let eve = calendar.date(byAdding: .day, value: -1, to: date) {
            return calendar.date(bySettingHour: 20, minute: 30, second: 0, of: eve) ?? date
        }
        return date
    }
}
