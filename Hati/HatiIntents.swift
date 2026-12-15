import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Entities used as Shortcuts parameters

struct HatiReminderEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hati Reminder"
    static var defaultQuery = HatiReminderQuery()

    let id: String
    let title: String
    let dueDate: String?
    let paid: Bool

    var displayRepresentation: DisplayRepresentation {
        let due = dueDate.map { HatiFormat.dayLabel($0) } ?? "No date"
        let status = paid ? " · Paid" : ""
        return DisplayRepresentation(title: "\(title)", subtitle: "\(due)\(status)")
    }

    init(id: String, title: String, dueDate: String?, paid: Bool) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.paid = paid
    }

    init(row: ReminderRow) {
        self.init(id: row.id, title: row.title, dueDate: row.due_date, paid: row.paid)
    }
}

struct HatiReminderQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HatiReminderEntity] {
        allReminders().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [HatiReminderEntity] {
        allReminders().filter { !$0.paid }
    }

    func defaultResult() async -> HatiReminderEntity? {
        allReminders().first { !$0.paid }
    }

    private func allReminders() -> [HatiReminderEntity] {
        if let cache = HatiStore.localCache() {
            return cache.reminders
                .filter { $0.deleted_at == nil }
                .sorted { ($0.due_date ?? "") < ($1.due_date ?? "") }
                .map { HatiReminderEntity(row: $0) }
        }
        if let snapshot = HatiStore.snapshot(), let list = snapshot.reminders {
            return list
                .sorted { ($0.dueDate ?? "") < ($1.dueDate ?? "") }
                .map { HatiReminderEntity(id: $0.id, title: $0.title, dueDate: $0.dueDate, paid: $0.paid) }
        }
        return []
    }
}

struct HatiCategoryEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hati Category"
    static var defaultQuery = HatiCategoryQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(name: String) {
        self.id = name.lowercased()
        self.name = name
    }
}

struct HatiCategoryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HatiCategoryEntity] {
        allCategories().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [HatiCategoryEntity] {
        allCategories()
    }

    func defaultResult() async -> HatiCategoryEntity? {
        allCategories().first
    }

    private func allCategories() -> [HatiCategoryEntity] {
        var seen: [String: String] = [:]
        func add(_ raw: String) {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen[name.lowercased()] == nil else { return }
            seen[name.lowercased()] = name
        }
        if let cache = HatiStore.localCache() {
            for tx in cache.transactions where tx.deleted_at == nil {
                add(tx.category)
            }
        }
        if let snapshot = HatiStore.snapshot() {
            for tx in snapshot.recent { add(tx.category) }
            for top in snapshot.topCategories { add(top.name) }
        }
        for fallback in ["Groceries", "Dining", "Transport", "Bills", "Shopping", "Other"] {
            add(fallback)
        }
        return seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { HatiCategoryEntity(name: $0) }
    }
}

/// A place an expense is paid from: any account or any credit card.
struct HatiPaymentSourceEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Account or Card"
    static var defaultQuery = HatiPaymentSourceQuery()

    let id: String
    let name: String
    let isCard: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: isCard ? "Credit card" : "Account")
    }

    init(id: String, name: String, isCard: Bool) {
        self.id = id
        self.name = name
        self.isCard = isCard
    }
}

struct HatiPaymentSourceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HatiPaymentSourceEntity] {
        allSources().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [HatiPaymentSourceEntity] {
        allSources()
    }

    func defaultResult() async -> HatiPaymentSourceEntity? {
        allSources().first
    }

    private func allSources() -> [HatiPaymentSourceEntity] {
        if let cache = HatiStore.localCache() {
            let accounts = cache.accounts
                .filter { $0.deleted_at == nil }
                .sorted { $0.name < $1.name }
                .map { HatiPaymentSourceEntity(id: $0.id, name: $0.name, isCard: false) }
            let cards = cache.cards
                .filter { $0.deleted_at == nil }
                .sorted { $0.name < $1.name }
                .map { HatiPaymentSourceEntity(id: $0.id, name: $0.name, isCard: true) }
            return accounts + cards
        }
        if let snapshot = HatiStore.snapshot() {
            let accounts = snapshot.accounts.map { HatiPaymentSourceEntity(id: $0.id, name: $0.name, isCard: false) }
            let cards = snapshot.cards.map { HatiPaymentSourceEntity(id: $0.id, name: $0.name, isCard: true) }
            return accounts + cards
        }
        return []
    }
}

enum HatiTabOption: String, AppEnum {
    case overview, plan, accounts, transactions, cards, reminders

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hati Tab"
    static var caseDisplayRepresentations: [HatiTabOption: DisplayRepresentation] = [
        .overview: "Overview",
        .plan: "Plan",
        .accounts: "Accounts",
        .transactions: "Transactions",
        .cards: "Cards",
        .reminders: "Reminders",
    ]

    var title: String { rawValue.capitalized }
}

// MARK: - Runner (reuses the app's offline-first AppModel)

@MainActor
enum HatiIntentRunner {
    static func refresh() async -> String {
        let model = AppModel()
        await model.refresh()
        WidgetCenter.shared.reloadAllTimelines()
        if let error = model.error { return "Hati: \(error)" }
        return "Hati is up to date."
    }

    static func markPaid(reminderId: String) async -> String {
        let model = AppModel()
        if !model.didLoad { await model.refresh() }
        guard let reminder = model.reminders.first(where: { $0.id == reminderId }) else {
            return "That reminder is not on this phone anymore. Open Hati to refresh."
        }
        do {
            try await model.toggleReminderPaid(reminder)
            WidgetCenter.shared.reloadAllTimelines()
            let updated = model.reminders.first { $0.id == reminderId }
            let dueLabel = updated?.due_date.map { HatiFormat.dayLabel($0) } ?? ""
            if updated?.paid == true {
                let next = dueLabel.isEmpty ? "" : " Next due \(dueLabel)."
                return "\(reminder.title) is marked paid.\(next)"
            }
            return "\(reminder.title) is marked unpaid."
        } catch {
            return "Couldn't update \(reminder.title): \(error.localizedDescription)"
        }
    }

    static func addExpense(amount: Double, category: String, sourceId: String?, sourceIsCard: Bool, note: String) async -> String {
        let model = AppModel()
        if !model.didLoad { await model.refresh() }
        let centavos = Int((amount * 100).rounded())
        guard centavos > 0 else { return "Enter an amount greater than zero." }
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalCategory = cleanCategory.isEmpty ? "Other" : cleanCategory

        var account: AccountRow?
        var card: CardRow?
        var paidWith = ""
        if sourceIsCard {
            guard let picked = sourceId, let found = model.activeCards.first(where: { $0.id == picked }) else {
                return "That credit card is not available in Hati anymore. Pick another one."
            }
            card = found
            paidWith = " to \(found.name)"
        } else if let picked = sourceId {
            guard let found = model.activeAccounts.first(where: { $0.id == picked }) else {
                return "That account is not available in Hati anymore. Pick another one."
            }
            account = found
            paidWith = " from \(found.name)"
        } else {
            account = model.activeAccounts.first
            if let account { paidWith = " from \(account.name)" }
        }

        do {
            try await model.addTransaction(
                type: "expense",
                amountCentavos: centavos,
                category: finalCategory,
                date: HatiDate.today(),
                account: account,
                card: card,
                note: note
            )
            WidgetCenter.shared.reloadAllTimelines()
            return "Added \(HatiFormat.money(centavos)) for \(finalCategory)\(paidWith)."
        } catch {
            return "Couldn't add the expense: \(error.localizedDescription)"
        }
    }

    static func openTab(_ tab: HatiTabOption) async -> String {
        let url = URL(string: "\(HatiLink.scheme)://tab/\(tab.rawValue)")!
        await UIApplication.shared.open(url)
        return "Opening \(tab.title) in Hati."
    }
}

// MARK: - Intents

struct HatiRefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Hati"
    static var description = IntentDescription("Pull the latest Hati budget data and send any changes made offline.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await HatiIntentRunner.refresh()
        return .result(dialog: "\(message)")
    }
}

struct HatiMarkReminderPaidIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark Hati Reminder Paid"
    static var description = IntentDescription("Marks a Hati payment reminder as paid. Monthly reminders move to next month and reset when that month starts.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Reminder")
    var reminder: HatiReminderEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Mark \(\.$reminder) as paid")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await HatiIntentRunner.markPaid(reminderId: reminder.id)
        return .result(dialog: "\(message)")
    }
}

struct HatiAddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Hati Expense"
    static var description = IntentDescription("Logs a spending transaction in Hati, paid from an account or a credit card.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Amount (PHP)", description: "Amount in pesos, e.g. 250 or 89.50")
    var amount: Double

    @Parameter(title: "Category")
    var category: HatiCategoryEntity

    @Parameter(title: "Paid with", description: "Choose an account or a credit card")
    var source: HatiPaymentSourceEntity?

    @Parameter(title: "Note", default: "")
    var note: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) for \(\.$category)") {
            \.$source
            \.$note
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await HatiIntentRunner.addExpense(
            amount: amount,
            category: category.name,
            sourceId: source?.id,
            sourceIsCard: source?.isCard ?? false,
            note: note
        )
        return .result(dialog: "\(message)")
    }
}

struct HatiOpenTabIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Hati Tab"
    static var description = IntentDescription("Opens Hati on a specific tab: Overview, Plan, Accounts, Transactions, Cards or Reminders.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Tab")
    var tab: HatiTabOption

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$tab) in Hati")
    }

    func perform() async throws -> some IntentResult {
        _ = await HatiIntentRunner.openTab(tab)
        return .result()
    }
}

// MARK: - App Shortcuts (show up in the Shortcuts app & Siri)

struct HatiAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: HatiMarkReminderPaidIntent(),
            phrases: [
                "Mark a reminder paid in \(.applicationName)",
                "Pay a reminder in \(.applicationName)",
            ],
            shortTitle: "Mark Reminder Paid",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: HatiAddExpenseIntent(),
            phrases: [
                "Add an expense in \(.applicationName)",
                "Log an expense in \(.applicationName)",
            ],
            shortTitle: "Add Expense",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: HatiRefreshIntent(),
            phrases: [
                "Refresh \(.applicationName)",
                "Update my budget in \(.applicationName)",
            ],
            shortTitle: "Refresh",
            systemImageName: "arrow.clockwise"
        )
        AppShortcut(
            intent: HatiOpenTabIntent(),
            phrases: [
                "Open \(\.$tab) in \(.applicationName)",
            ],
            shortTitle: "Open Tab",
            systemImageName: "square.grid.2x2"
        )
    }
}
