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
    var duePlanCount: Int? = nil
    var reminders: [ReminderSnapshot]? = nil
}

struct NextBillSnapshot: Codable, Equatable {
    let name: String
    let date: String
    let amount: Int
}

struct ReminderSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let dueDate: String?
    let paid: Bool
    let amount: Int
    let monthly: Bool
}

/// Deep links used by the widget and Shortcuts (hati://tab/<section>).
enum HatiLink {
    static let scheme = "hati"
    /// Opens Hati and flips the widget privacy mask (used by the logo button on widgets).
    static let privacyToggle = URL(string: "hati://privacy/toggle")!

    static func tab(_ name: String) -> URL {
        URL(string: "\(scheme)://tab/\(name.lowercased())")!
    }
}

/// Per-reminder repeat settings kept on this device (payment_reminders has no repeat column).
struct ReminderRepeat: Codable, Equatable {
    var monthly: Bool
    var notifyTime: String?
    /// Due date before a monthly "mark paid" advanced it, so Undo payment can restore it.
    var previousDue: String? = nil
}

// MARK: - Offline storage (local cache + queued changes)

/// Minimal JSON value used to persist queued API changes.
enum HatiJSON: Codable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null
    case array([HatiJSON])
    case object([String: HatiJSON])

    init(any value: Any) {
        switch value {
        case let v as String: self = .string(v)
        case let v as NSNumber:
            if CFGetTypeID(v) == CFBooleanGetTypeID() {
                self = .bool(v.boolValue)
            } else if v.doubleValue == Double(v.intValue) {
                self = .int(v.intValue)
            } else {
                self = .double(v.doubleValue)
            }
        case let v as [Any]: self = .array(v.map { HatiJSON(any: $0) })
        case let v as [String: Any]: self = .object(v.mapValues { HatiJSON(any: $0) })
        default: self = .null
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([HatiJSON].self) { self = .array(v); return }
        if let v = try? c.decode([String: HatiJSON].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    var anyValue: Any {
        switch self {
        case .string(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .bool(let v): return v
        case .null: return NSNull()
        case .array(let v): return v.map { $0.anyValue }
        case .object(let v): return v.mapValues { $0.anyValue }
        }
    }

    var stringValue: String? { if case .string(let v) = self { return v }; return nil }
    var intValue: Int? {
        switch self {
        case .int(let v): return v
        case .double(let v): return Int(v)
        default: return nil
        }
    }
    var boolValue: Bool? { if case .bool(let v) = self { return v }; return nil }
    var arrayValue: [HatiJSON]? { if case .array(let v) = self { return v }; return nil }
    var objectValue: [String: HatiJSON]? { if case .object(let v) = self { return v }; return nil }
}

/// A change made on this device that still needs to be sent to Supabase.
struct PendingOp: Codable, Identifiable, Equatable {
    var id: String = HatiUUID.random()
    let kind: String
    let data: [String: HatiJSON]
    var createdAt: Date = Date()

    init(kind: String, data: [String: Any]) {
        self.kind = kind
        self.data = data.mapValues { HatiJSON(any: $0) }
    }
}

/// Full copy of the user's records stored on the phone so the app works offline.
struct HatiLocalCache: Codable, Equatable {
    var userId: String
    var transactions: [TxRow]
    var accounts: [AccountRow]
    var transfers: [TransferRow]
    var cards: [CardRow]
    var reminders: [ReminderRow]
    var allocations: [AllocationRow]
    var plans: [PlanRow]
    var hasRepeatColumn: Bool
    var savedAt: Date = Date()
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

    // MARK: Offline cache & pending changes (files in the App Group container)

    private static var containerURL: URL {
        let fm = FileManager.default
        if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: HatiConfig.appGroup) {
            try? fm.createDirectory(at: group, withIntermediateDirectories: true)
            if fm.isWritableFile(atPath: group.path) { return group }
        }
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        try? fm.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs
    }

    private static var cacheURL: URL { containerURL.appendingPathComponent("hati-local-cache.json") }
    private static var pendingURL: URL { containerURL.appendingPathComponent("hati-pending-ops.json") }
    private static var splitURL: URL { containerURL.appendingPathComponent("hati-split-cache.json") }
    private static var installmentURL: URL { containerURL.appendingPathComponent("hati-installments-cache.json") }

    static func localCache() -> HatiLocalCache? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? decoder.decode(HatiLocalCache.self, from: data)
    }

    static func saveLocalCache(_ cache: HatiLocalCache) {
        _ = containerURL
        if let data = try? encoder.encode(cache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    static func pendingOps() -> [PendingOp] {
        guard let data = try? Data(contentsOf: pendingURL) else { return [] }
        return (try? decoder.decode([PendingOp].self, from: data)) ?? []
    }

    static func savePendingOps(_ ops: [PendingOp]) {
        _ = containerURL
        if ops.isEmpty {
            try? FileManager.default.removeItem(at: pendingURL)
        } else if let data = try? encoder.encode(ops) {
            try? data.write(to: pendingURL, options: .atomic)
        }
    }

    static func splitCache() -> HatiSplitCache? {
        guard let data = try? Data(contentsOf: splitURL) else { return nil }
        return try? decoder.decode(HatiSplitCache.self, from: data)
    }

    static func saveSplitCache(_ cache: HatiSplitCache) {
        _ = containerURL
        if let data = try? encoder.encode(cache) {
            try? data.write(to: splitURL, options: .atomic)
        }
    }

    static func installmentCache() -> HatiInstallmentCache? {
        guard let data = try? Data(contentsOf: installmentURL) else { return nil }
        return try? decoder.decode(HatiInstallmentCache.self, from: data)
    }

    static func saveInstallmentCache(_ cache: HatiInstallmentCache) {
        _ = containerURL
        if let data = try? encoder.encode(cache) {
            try? data.write(to: installmentURL, options: .atomic)
        }
    }

    static func clearOfflineData() {
        try? FileManager.default.removeItem(at: cacheURL)
        try? FileManager.default.removeItem(at: pendingURL)
        try? FileManager.default.removeItem(at: splitURL)
        try? FileManager.default.removeItem(at: installmentURL)
    }

    // MARK: Widget privacy (hidden-amounts toggle lives in the App Group defaults)

    private static let privacyKey = "hati.privacy.hidden"

    static func privacyHidden() -> Bool {
        defaults.bool(forKey: privacyKey)
    }

    static func setPrivacyHidden(_ hidden: Bool) {
        defaults.set(hidden, forKey: privacyKey)
    }

    @discardableResult
    static func togglePrivacyHidden() -> Bool {
        let next = !privacyHidden()
        setPrivacyHidden(next)
        return next
    }

    // MARK: In-app privacy (eye button) — masks amounts inside the app only.

    private static let appPrivacyKey = "hati.privacy.appHidden"

    static func appPrivacyHidden() -> Bool {
        defaults.bool(forKey: appPrivacyKey)
    }

    static func setAppPrivacyHidden(_ hidden: Bool) {
        defaults.set(hidden, forKey: appPrivacyKey)
    }

    @discardableResult
    static func toggleAppPrivacyHidden() -> Bool {
        let next = !appPrivacyHidden()
        setAppPrivacyHidden(next)
        return next
    }

    /// Filesystem path of the cached records file (for diagnostics).
    static var offlineCachePath: String { cacheURL.path }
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

    /// Display formatter used across the app. Respects the in-app eye toggle
    /// (`HatiStore.appPrivacyHidden()`), returning "₱••••" while amounts are hidden.
    static func money(_ centavos: Int, decimals: Bool = true) -> String {
        HatiStore.appPrivacyHidden() ? "₱••••" : rawMoney(centavos, decimals: decimals)
    }

    static func signedMoney(_ centavos: Int, decimals: Bool = true) -> String {
        HatiStore.appPrivacyHidden() ? "₱••••" : rawSignedMoney(centavos, decimals: decimals)
    }

    /// Unmasked formatter (widgets use HatiPrivacy around these, tests/raw exports use them).
    static func rawMoney(_ centavos: Int, decimals: Bool = true) -> String {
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

    static func rawSignedMoney(_ centavos: Int, decimals: Bool = true) -> String {
        let body = rawMoney(abs(centavos), decimals: decimals)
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
