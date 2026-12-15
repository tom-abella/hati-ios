import Foundation
import SwiftUI

// MARK: - Session

struct HatiSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: String
    var email: String
}

// MARK: - Snapshot models

struct AccountSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let balance: Int
    let target: Int?
}

struct CardSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let available: Int
    let limit: Int
}

struct TxSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let type: String
    let amount: Int
    let category: String
    let date: String
    let account: String
    let note: String
    let cardId: String
}

struct CategorySnapshot: Codable, Identifiable, Equatable {
    var id: String { name }
    let name: String
    let amount: Int
}

struct HatiSnapshot: Codable, Equatable {
    var generatedAt: Date
    var month: String
    var monthTitle: String
    var income: Int
    var expenses: Int
    var net: Int
    var savingsRate: Int
    var accountsTotal: Int
    var accounts: [AccountSnapshot]
    var cards: [CardSnapshot]
    var topCategories: [CategorySnapshot]
    var recent: [TxSnapshot]
    var txCount: Int
    var dueCount: Int? = nil
    var nextBill: NextBillSnapshot? = nil
}

struct NextBillSnapshot: Codable, Equatable {
    let name: String
    let date: String
    let amount: Int
}

/// Per-reminder repeat settings kept on this device (payment_reminders has no repeat column).
struct ReminderRepeat: Codable, Equatable {
    var monthly: Bool
    var notifyTime: String?
    /// Due date before a monthly "mark paid" advanced it, so Undo payment can restore it.
    var previousDue: String? = nil
}

// MARK: - Shared storage (App Group)

enum HatiStore {
    private static let snapshotKey = "hati.snapshot.v1"
    private static let sessionKey = "hati.session.v1"
    private static let repeatsKey = "hati.reminderRepeats.v1"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: HatiConfig.appGroup) ?? .standard
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static func snapshot() -> HatiSnapshot? {
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? decoder.decode(HatiSnapshot.self, from: data)
    }

    static func save(_ snapshot: HatiSnapshot) {
        if let data = try? encoder.encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        }
    }

    static func session() -> HatiSession? {
        guard let data = defaults.data(forKey: sessionKey) else { return nil }
        return try? decoder.decode(HatiSession.self, from: data)
    }

    static func save(session: HatiSession?) {
        if let session, let data = try? encoder.encode(session) {
            defaults.set(data, forKey: sessionKey)
        } else {
            defaults.removeObject(forKey: sessionKey)
        }
    }

    static func clearSession() {
        defaults.removeObject(forKey: sessionKey)
    }

    static func clearSnapshot() {
        defaults.removeObject(forKey: snapshotKey)
    }

    // MARK: Monthly reminder settings (on-device; the reminders table has no repeat column)

    static func reminderRepeats() -> [String: ReminderRepeat] {
        guard let data = defaults.data(forKey: repeatsKey) else { return [:] }
        return (try? decoder.decode([String: ReminderRepeat].self, from: data)) ?? [:]
    }

    static func saveReminderRepeats(_ repeats: [String: ReminderRepeat]) {
        if let data = try? encoder.encode(repeats) {
            defaults.set(data, forKey: repeatsKey)
        }
    }

    static func clearReminderRepeats() {
        defaults.removeObject(forKey: repeatsKey)
    }
}

// MARK: - Formatting

enum HatiFormat {
    static let green = Color(red: 0x29 / 255.0, green: 0x4d / 255.0, blue: 0x3b / 255.0)
    static let deepInk = Color(red: 0x26 / 255.0, green: 0x3c / 255.0, blue: 0x31 / 255.0)
    static let cream = Color(red: 0xf8 / 255.0, green: 0xf7 / 255.0, blue: 0xf2 / 255.0)
    static let sage = Color(red: 0x7e / 255.0, green: 0xa8 / 255.0, blue: 0x8b / 255.0)
    static let amber = Color(red: 0xd8 / 255.0, green: 0xa0 / 255.0, blue: 0x5a / 255.0)
    static let muted = Color(red: 0x71 / 255.0, green: 0x80 / 255.0, blue: 0x76 / 255.0)
    static let line = Color(red: 0xe5 / 255.0, green: 0xe9 / 255.0, blue: 0xe1 / 255.0)
    static let lightSage = Color(red: 0xbf / 255.0, green: 0xd0 / 255.0, blue: 0xc1 / 255.0)
    static let paleGreen = Color(red: 0xef / 255.0, green: 0xf4 / 255.0, blue: 0xe8 / 255.0)

    static func money(_ centavos: Int, decimals: Bool = true) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "PHP"
        f.currencySymbol = "₱"
        f.locale = Locale(identifier: "en_PH")
        f.maximumFractionDigits = decimals ? 2 : 0
        f.minimumFractionDigits = decimals ? 2 : 0
        let value = Decimal(centavos) / 100
        return f.string(from: value as NSDecimalNumber) ?? "₱0"
    }

    static func signedMoney(_ centavos: Int, decimals: Bool = true) -> String {
        let body = money(abs(centavos), decimals: decimals)
        return centavos < 0 ? "-\(body)" : body
    }

    static func monthKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: date)
    }

    static func monthTitle(_ key: String) -> String {
        let inF = DateFormatter()
        inF.locale = Locale(identifier: "en_US_POSIX")
        inF.dateFormat = "yyyy-MM"
        guard let date = inF.date(from: key) else { return key }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_US_POSIX")
        out.dateFormat = "MMMM yyyy"
        return out.string(from: date)
    }

    static func shortMonth(_ key: String) -> String {
        let inF = DateFormatter()
        inF.locale = Locale(identifier: "en_US_POSIX")
        inF.dateFormat = "yyyy-MM"
        guard let date = inF.date(from: key) else { return key }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_US_POSIX")
        out.dateFormat = "MMM"
        return out.string(from: date).uppercased()
    }

    static func dayLabel(_ iso: String) -> String {
        let inF = DateFormatter()
        inF.locale = Locale(identifier: "en_US_POSIX")
        inF.dateFormat = "yyyy-MM-dd"
        guard let date = inF.date(from: iso) else { return iso }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_PH")
        out.dateFormat = "MMM d"
        return out.string(from: date)
    }

    static func timeLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_PH")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}
