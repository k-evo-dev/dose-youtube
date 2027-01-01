import Foundation

enum ReelMode: String, Codable { case block, single, all }
enum Look: String, Codable { case light, dark, custom }
enum PhotoMode: String, Codable { case color, evening, always }

/// Tous les réglages. Les durées sont en minutes, 0 veut dire « aucune limite ».
struct Options: Codable, Equatable {
    /// Les Shorts.
    var reels = ReelMode.block
    var minutes = 30
    var videos = 10
    var extra = true
    var night = true
    var nightStart = 22 * 60 + 30
    var nightEnd = 7 * 60
    var hideAds = true
    var hideSuggestions = false
    var hideComments = true
    var skipSponsors = true
    /// Laisser finir la vidéo en cours quand le temps est écoulé.
    var finishVideo = true
    /// Prévenir quand la vidéo dépasse le temps restant.
    var warnLong = true
    var words: [String] = []
    var channels: [String] = []
    var look = Look.light
    var color = "#FFF1DC"
    var photos = PhotoMode.color
    var showRemaining = true
}

enum Preset: String, CaseIterable, Identifiable {
    case light, balanced, strict

    var id: String { rawValue }

    var name: String {
        switch self {
        case .light: return "Léger"
        case .balanced: return "Équilibré"
        case .strict: return "Strict"
        }
    }

    var summary: String {
        switch self {
        case .light: return "1 heure et 30 vidéos par jour, un Short à la fois, sans blocage la nuit."
        case .balanced: return "30 minutes et 10 vidéos par jour, aucun Short, bloqué de 22 h 30 à 7 h."
        case .strict: return "15 minutes et 5 vidéos par jour, aucun Short, bloqué de 21 h 30 à 7 h 30."
        }
    }

    /// Change les limites sans toucher à l'apparence ni aux suggestions.
    func apply(to options: Options) -> Options {
        var new = options
        new.hideAds = true
        switch self {
        case .light:
            (new.reels, new.minutes, new.videos, new.extra, new.night) = (ReelMode.single, 60, 30, true, false)
        case .balanced:
            (new.reels, new.minutes, new.videos, new.extra, new.night) = (ReelMode.block, 30, 10, true, true)
            (new.nightStart, new.nightEnd) = (22 * 60 + 30, 7 * 60)
        case .strict:
            (new.reels, new.minutes, new.videos, new.extra, new.night) = (ReelMode.block, 15, 5, false, true)
            (new.nightStart, new.nightEnd) = (21 * 60 + 30, 7 * 60 + 30)
        }
        return new
    }

    static func matching(_ options: Options) -> Preset? {
        allCases.first { $0.apply(to: options) == options }
    }
}

struct DayUse: Codable, Equatable {
    var seconds = 0
    var videos = 0
    var extra = false
}

struct Day: Identifiable {
    let date: Date
    let use: DayUse
    var id: Date { date }
}

/// Réglages et compteurs, gardés seulement sur le téléphone.
@MainActor
final class Store: ObservableObject {
    @Published var options: Options { didSet { save(options, "options") } }
    @Published private(set) var days: [String: DayUse] { didSet { save(days, "days") } }
    @Published var welcomed: Bool { didSet { UserDefaults.standard.set(welcomed, forKey: "welcomed") } }
    @Published private(set) var now = Date()

    init() {
        options = Store.load("options") ?? Options()
        days = Store.load("days") ?? [:]
        welcomed = UserDefaults.standard.bool(forKey: "welcomed")
        // On garde deux mois de bilan.
        if let limit = Calendar.current.date(byAdding: .day, value: -60, to: Date()) {
            let oldest = Store.key(limit)
            days = days.filter { $0.key >= oldest }
        }
    }

    // MARK: Compteurs

    var today: DayUse { days[Store.key(now)] ?? DayUse() }

    /// Secondes restantes aujourd'hui, ou nil sans limite.
    var remaining: Int? {
        guard options.minutes > 0 else { return nil }
        return max(0, options.minutes * 60 + (today.extra ? 300 : 0) - today.seconds)
    }

    var videosLeft: Bool { options.videos == 0 || today.videos < options.videos }

    func tick(counting: Bool) {
        now = Date()
        if counting { change { $0.seconds += 1 } }
    }

    func addVideo() { change { $0.videos += 1 } }

    func takeExtra() { change { $0.extra = true } }

    private func change(_ edit: (inout DayUse) -> Void) {
        var day = today
        edit(&day)
        days[Store.key(now)] = day
    }

    /// Les sept derniers jours, du plus ancien à aujourd'hui.
    var week: [Day] {
        (0..<7).reversed().compactMap { back in
            guard let date = Calendar.current.date(byAdding: .day, value: -back, to: now) else { return nil }
            return Day(date: date, use: days[Store.key(date)] ?? DayUse())
        }
    }

    // MARK: Heures

    private var minuteOfDay: Int {
        let time = Calendar.current.dateComponents([.hour, .minute], from: now)
        return (time.hour ?? 0) * 60 + (time.minute ?? 0)
    }

    var isNight: Bool {
        guard options.night, options.nightStart != options.nightEnd else { return false }
        let minute = minuteOfDay
        return options.nightStart < options.nightEnd
            ? (options.nightStart..<options.nightEnd).contains(minute)
            : minute >= options.nightStart || minute < options.nightEnd
    }

    var greyPhotos: Bool {
        switch options.photos {
        case .color: return false
        case .always: return true
        case .evening: return minuteOfDay >= 20 * 60 || minuteOfDay < 6 * 60
        }
    }

    /// Quand YouTube rouvre après la limite du jour.
    var reopening: String {
        options.night && options.nightStart > options.nightEnd
            ? "demain à \(Store.hour(options.nightEnd))" : "demain"
    }

    static func hour(_ minutes: Int) -> String {
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(String(format: "%02d", rest))"
    }

    // MARK: Enregistrement

    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()

    private static func key(_ date: Date) -> String { dayFormat.string(from: date) }

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
