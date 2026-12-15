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

struct HatiAccountEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hati Account"
    static var defaultQuery = HatiAccountQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

struct HatiAccountQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HatiAccountEntity] {
        allAccounts().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [HatiAccountEntity] {
        allAccounts()
    }

    func defaultResult() async -> HatiAccountEntity? {
        allAccounts().first
    }

    private func allAccounts() -> [HatiAccountEntity] {
        if let cache = HatiStore.localCache() {
            return cache.accounts
                .filter { $0.deleted_at == nil }
                .sorted { $0.name < $1.name }
                .map { HatiAccountEntity(id: $0.id, name: $0.name) }
        }
        if let snapshot = HatiStore.snapshot() {
            return snapshot.accounts.map { HatiAccountEntity(id: $0.id, name: $0.name) }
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

    static func addExpense(amount: Double, category: String, accountId: String?, note: String) async -> String {
        let model = AppModel()
        if !model.didLoad { await model.refresh() }
        let centavos = Int((amount * 100).rounded())
        guard centavos > 0 else { return "Enter an amount greater than zero." }
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalCategory = cleanCategory.isEmpty ? "Other" : cleanCategory
        let account = accountId.flatMap { id in model.activeAccounts.first { $0.id == id } } ?? model.activeAccounts.first
        do {
            try await model.addTransaction(
                type: "expense",
                amountCentavos: centavos,
                category: finalCategory,
                date: HatiDate.today(),
                account: account,
                card: nil,
                note: note
            )
            WidgetCenter.shared.reloadAllTimelines()
            let from = account.map { " from \($0.name)" } ?? ""
            return "Added \(HatiFormat.money(centavos)) for \(finalCategory)\(from)."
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
    static var description = IntentDescription("Logs a spending transaction in Hati.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Amount (PHP)", description: "Amount in pesos, e.g. 250 or 89.50")
    var amount: Double

    @Parameter(title: "Category")
    var category: String

    @Parameter(title: "Account")
    var account: HatiAccountEntity?

    @Parameter(title: "Note", default: "")
    var note: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) for \(\.$category)") {
            \.$account
            \.$note
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await HatiIntentRunner.addExpense(amount: amount, category: category, accountId: account?.id, note: note)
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
