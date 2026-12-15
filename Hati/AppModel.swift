import Foundation
import SwiftUI
import WidgetKit

struct PlanValues {
    var kind: String = "bill"
    var name: String = ""
    var amountCentavos: Int = 0
    var category: String = "Bill"
    var frequency: String = "monthly"
    var dayOne: Int = 1
    var dayTwo: Int = 0
    var weekday: Int? = nil
    var startDate: String = HatiDate.today()
    var endDate: String = ""
    var sendTime: String = ""
    var autoPost: Bool = false
    var accountId: String = ""
    var cardId: String = ""
}

@MainActor
final class AppModel: ObservableObject {
    @Published var session: HatiSession?
    @Published var snapshot: HatiSnapshot?
    @Published var transactions: [TxRow] = []
    @Published var accounts: [AccountRow] = []
    @Published var transfers: [TransferRow] = []
    @Published var cards: [CardRow] = []
    @Published var reminders: [ReminderRow] = []
    @Published var allocations: [AllocationRow] = []
    @Published var plans: [PlanRow] = []
    @Published var selectedMonth: String = HatiDate.monthKey()
    @Published var isLoading = false
    @Published var authBusy = false
    @Published var error: String?
    @Published var info: String?
    @Published var didLoad = false
    @Published var isDemo = false
    @Published var notificationsEnabled = false
    @Published var reminderRepeats: [String: ReminderRepeat] = [:]
    private var hasServerRepeatColumn = false

    let api = HatiAPI()

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            seedDemo()
            return
        }
        #endif
        session = HatiStore.session()
        snapshot = HatiStore.snapshot()
        reminderRepeats = HatiStore.reminderRepeats()
        notificationsEnabled = UserDefaults.standard.bool(forKey: "hati.notifications.enabled")
    }

    #if DEBUG
    private func seedDemo() {
        isDemo = true
        didLoad = true
        notificationsEnabled = false
        snapshot = .preview
        selectedMonth = "2026-12"
        accounts = [
            AccountRow(id: "a1", name: "Maya", type: "ewallet", opening_balance: 5230000, target_amount: nil, deleted_at: nil),
            AccountRow(id: "a2", name: "Emergency fund", type: "savings", opening_balance: 10000000, target_amount: 20000000, deleted_at: nil),
        ]
        cards = [
            CardRow(id: "c1", name: "Rewards Visa", credit_limit: 8000000, deleted_at: nil),
        ]
        transactions = [
            TxRow(id: "t2", type: "income", amount: 4200000, category: "Salary", date: "2026-12-15", account: "Maya", note: "Cutoff", card_id: "", account_id: "a1", deleted_at: nil),
            TxRow(id: "t1", type: "expense", amount: 38500, category: "Dining", date: "2026-12-14", account: "", note: "Lunch", card_id: "c1", account_id: nil, deleted_at: nil),
            TxRow(id: "t3", type: "expense", amount: 265000, category: "Groceries", date: "2026-12-13", account: "Maya", note: "Weekly market", card_id: "", account_id: "a1", deleted_at: nil),
            TxRow(id: "t4", type: "expense", amount: 15000, category: "Transport", date: "2026-12-12", account: "", note: "Grab", card_id: "c1", account_id: nil, deleted_at: nil),
        ]
        transfers = [
            TransferRow(id: "tr1", from_account_id: "a1", to_account_id: "a2", amount: 200000, date: "2026-12-10", note: "Savings top-up", deleted_at: nil),
        ]
        reminders = [
            ReminderRow(id: "r1", title: "Internet bill", due_date: "2026-12-16", paid: false, card_id: "", amount: 0, send_at: nil, version: "v1", deleted_at: nil, statement_closing_date: nil, repeat_monthly: true),
            ReminderRow(id: "r2", title: "Rewards Visa statement", due_date: "2026-12-28", paid: false, card_id: "c1", amount: 350000, send_at: nil, version: "v2", deleted_at: nil, statement_closing_date: "2026-12-20", repeat_monthly: false),
        ]
        reminderRepeats = ["r1": ReminderRepeat(monthly: true, notifyTime: "09:00")]
        plans = [
            PlanRow(id: "p1", kind: "bill", name: "Rent", amount: 1500000, category: "Housing", account_id: "a1", card_id: "", frequency: "monthly", day_one: 1, day_two: 0, weekday: nil, start_date: "2026-01-01", end_date: nil, next_date: "2026-12-18", send_time: "09:00", auto_post: false, paused: false, deleted_at: nil),
            PlanRow(id: "p2", kind: "income", name: "Salary", amount: 4200000, category: "Salary", account_id: "a1", card_id: "", frequency: "semimonthly", day_one: 15, day_two: 31, weekday: nil, start_date: "2026-01-01", end_date: nil, next_date: "2026-12-31", send_time: "", auto_post: true, paused: false, deleted_at: nil),
        ]
    }
    #endif

    // MARK: Derived data

    var activeAccounts: [AccountRow] { accounts.filter { $0.deleted_at == nil } }
    var activeCards: [CardRow] { cards.filter { $0.deleted_at == nil } }
    var activePlans: [PlanRow] { plans.filter { $0.deleted_at == nil } }
    var activeReminders: [ReminderRow] { reminders.filter { $0.deleted_at == nil } }
    var recentTransfers: [TransferRow] { transfers.filter { $0.deleted_at == nil }.sorted { $0.date > $1.date } }

    var dueReminderCount: Int {
        let today = HatiDate.today()
        return activeReminders.filter { !$0.paid && ($0.due_date ?? "") <= today }.count
    }

    var duePlanCount: Int {
        let today = HatiDate.today()
        return activePlans.filter { $0.kind == "bill" && !$0.paused && $0.next_date <= today }.count
    }

    func transactions(forMonth month: String) -> [TxRow] {
        transactions
            .filter { $0.date.hasPrefix(month) }
            .sorted { left, right in
                left.date == right.date ? left.id > right.id : left.date > right.date
            }
    }

    func accountBalance(_ account: AccountRow) -> Int {
        var balance = account.opening_balance
        for tx in transactions where tx.deleted_at == nil && tx.account_id == account.id && (tx.card_id ?? "").isEmpty {
            if tx.type == "income" { balance += tx.amount }
            else if tx.type == "expense" { balance -= tx.amount }
        }
        for transfer in transfers where transfer.deleted_at == nil {
            if transfer.from_account_id == account.id { balance -= transfer.amount }
            if transfer.to_account_id == account.id { balance += transfer.amount }
        }
        return balance
    }

    func accountName(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "Removed account" }
        return accounts.first { $0.id == id }?.name ?? "Removed account"
    }

    func cardName(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "Credit card" }
        return cards.first { $0.id == id }?.name ?? "Removed card"
    }

    func availableCredit(_ card: CardRow) -> Int {
        let spent = transactions
            .filter { $0.deleted_at == nil && $0.card_id == card.id && $0.type == "expense" }
            .reduce(0) { $0 + $1.amount }
        var paid = 0
        for reminder in activeReminders where reminder.card_id == card.id && reminder.paid {
            if reminder.statement_closing_date == nil {
                paid += reminder.amount ?? 0
            } else {
                paid += allocations.filter { $0.reminder_id == reminder.id }.reduce(0) { $0 + $1.amount }
            }
        }
        return card.credit_limit - spent + paid
    }

    func reminderStatus(_ reminder: ReminderRow) -> String {
        if reminder.paid { return "Paid" }
        let today = HatiDate.today()
        let due = reminder.due_date ?? ""
        if due < today { return "Overdue" }
        if due == today { return "Due today" }
        return "Upcoming"
    }

    func isMonthlyReminder(_ reminder: ReminderRow) -> Bool {
        // On-device choice (also the fallback when the repeat_monthly column isn't writable);
        // otherwise use the value stored in Supabase.
        if let local = reminderRepeats[reminder.id] { return local.monthly }
        return reminder.repeat_monthly ?? false
    }

    private func setReminderRepeat(id: String, monthly: Bool, notifyTime: String) async {
        let time = notifyTime.trimmingCharacters(in: .whitespacesAndNewlines)
        var repeats = reminderRepeats
        repeats[id] = ReminderRepeat(monthly: monthly, notifyTime: time.isEmpty ? nil : time)
        reminderRepeats = repeats
        HatiStore.saveReminderRepeats(repeats)
        // When the repeat_monthly column exists and is writable (SQL update applied), store it in Supabase too.
        if hasServerRepeatColumn {
            do {
                try await apply { session in
                    try await self.api.setReminderRepeatMonthly(session: session, id: id, monthly: monthly)
                }
            } catch {
                // Keep the on-device setting when the server update isn't available.
            }
        }
    }

    private func clearReminderRepeat(id: String) {
        var repeats = reminderRepeats
        repeats[id] = nil
        reminderRepeats = repeats
        HatiStore.saveReminderRepeats(repeats)
    }

    private func setPreviousDue(id: String, previous: String?) {
        var repeats = reminderRepeats
        var entry = repeats[id] ?? ReminderRepeat(monthly: true, notifyTime: nil)
        entry.previousDue = previous
        repeats[id] = entry
        reminderRepeats = repeats
        HatiStore.saveReminderRepeats(repeats)
    }

    var categorySuggestions: [String] {
        var seen: [String: String] = [:]
        for tx in transactions {
            let trimmed = tx.category.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen[trimmed.lowercased()] == nil { seen[trimmed.lowercased()] = trimmed }
        }
        var list = seen.values.sorted()
        for fallback in ["Groceries", "Dining", "Transport", "Bills", "Shopping", "Salary", "Other"] {
            if seen[fallback.lowercased()] == nil { list.append(fallback) }
        }
        return list
    }

    // MARK: Auth

    func signIn(email: String, password: String) async {
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard e.contains("@"), !password.isEmpty else {
            error = "Enter your email and password."
            return
        }
        authBusy = true
        error = nil
        info = nil
        defer { authBusy = false }
        do {
            let fresh = try await api.signIn(email: e, password: password)
            session = fresh
            HatiStore.save(session: fresh)
            await refresh()
        } catch {
            recordFriendly(error)
        }
    }

    func signUp(email: String, password: String) async {
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard e.contains("@"), password.count >= 6 else {
            error = "Enter a valid email and a password of at least 6 characters."
            return
        }
        authBusy = true
        error = nil
        info = nil
        defer { authBusy = false }
        do {
            let result = try await api.signUp(email: e, password: password)
            if let fresh = result.session {
                session = fresh
                HatiStore.save(session: fresh)
                await refresh()
            } else {
                info = result.message
            }
        } catch {
            recordFriendly(error)
        }
    }

    func signOut() async {
        if let current = session {
            await api.signOut(current)
        }
        session = nil
        snapshot = nil
        transactions = []
        accounts = []
        transfers = []
        cards = []
        reminders = []
        allocations = []
        plans = []
        selectedMonth = HatiDate.monthKey()
        didLoad = false
        error = nil
        info = nil
        HatiStore.clearSession()
        HatiStore.clearSnapshot()
        reminderRepeats = [:]
        HatiStore.clearReminderRepeats()
        hasServerRepeatColumn = false
        await HatiNotifications.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Loading

    @discardableResult
    private func latestSession() -> HatiSession? {
        if isDemo { return session }
        if let stored = HatiStore.session() {
            if session == nil || stored.accessToken != session?.accessToken || stored.expiresAt > (session?.expiresAt ?? .distantPast) {
                session = stored
            }
        }
        return session
    }

    func refresh() async {
        if isDemo { return }
        guard let current = latestSession() else { return }
        if isLoading { return }
        isLoading = true
        defer { isLoading = false }
        do {
            var (data, active) = try await api.loadAll(session: current)
            let posted = try await postDueIncomeIfNeeded(data: data, session: active)
            if posted {
                let reloaded = try await api.loadAll(session: active)
                data = reloaded.0
                active = reloaded.1
            }
            let rolled = try await rolloverMonthlyReminders(session: active, list: data.reminders.filter { $0.deleted_at == nil }, month: HatiDate.monthKey())
            active = rolled.0
            if rolled.1 {
                let reloaded = try await api.loadAll(session: active)
                data = reloaded.0
                active = reloaded.1
            }
            session = active
            HatiStore.save(session: active)
            apply(data)
            error = nil
            WidgetCenter.shared.reloadAllTimelines()
            await HatiNotifications.reschedule(reminders: activeReminders, plans: activePlans)
        } catch let apiError as HatiAPIError where apiError.message.lowercased().contains("sign in again") {
            session = nil
            HatiStore.clearSession()
            self.error = apiError.message
        } catch is CancellationError {
            // The view task or the app lifecycle cancelled this refresh; not an error.
        } catch let urlError as URLError where urlError.code == .cancelled {
            // An in-flight request was cancelled by the system (section change / app backgrounded).
        } catch {
            recordFriendly(error)
        }
    }

    private func apply(_ data: HatiData) {
        transactions = data.transactions
        accounts = data.accounts.filter { $0.deleted_at == nil }
        transfers = data.transfers.filter { $0.deleted_at == nil }
        cards = data.cards.filter { $0.deleted_at == nil }
        reminders = data.reminders.filter { $0.deleted_at == nil }
        allocations = data.allocations
        plans = data.plans.filter { $0.deleted_at == nil }
        hasServerRepeatColumn = data.hasRepeatColumn
        let fresh = HatiBuilder.snapshot(from: data)
        snapshot = fresh
        HatiStore.save(fresh)
        didLoad = true
    }

    private func apply(_ call: @escaping (HatiSession) async throws -> HatiSession) async throws {
        guard let current = latestSession() else { throw HatiAPIError(message: "Sign in first.") }
        let active = try await call(current)
        session = active
        HatiStore.save(session: active)
        await refresh()
        if session == nil, let message = error { throw HatiAPIError(message: message) }
    }

    /// Posts salary plan occurrences that are due on or before today (deterministic IDs, same as the web app).
    private func postDueIncomeIfNeeded(data: HatiData, session: HatiSession) async throws -> Bool {
        let today = HatiDate.today()
        let existingIds = Set(data.transactions.map { $0.id })
        var posted = false
        for plan in data.plans where plan.deleted_at == nil && plan.kind == "income" && plan.auto_post && !plan.paused {
            let schedule = PlanSchedule(plan: plan)
            let dates = HatiRecurrence.dueOccurrences(schedule, nextDate: plan.next_date, throughDate: today, limit: 12)
            guard let lastDate = dates.last else { continue }
            guard let account = data.accounts.first(where: { $0.id == plan.account_id && $0.deleted_at == nil }) else { continue }
            for date in dates {
                let id = HatiUUID.v5("income:\(plan.id):\(date)")
                if existingIds.contains(id) { continue }
                _ = try await api.createTransaction(
                    session: session,
                    id: id,
                    type: "income",
                    amountCentavos: plan.amount,
                    category: plan.category,
                    date: date,
                    accountName: account.name,
                    accountId: account.id,
                    cardId: "",
                    note: "Auto-posted salary",
                    ignoreDuplicates: true
                )
                posted = true
            }
            let nextDate = HatiRecurrence.nextOnOrAfter(schedule, from: HatiDate.addDays(lastDate, 1))
            var changes: [String: Any] = ["next_date": nextDate ?? plan.next_date]
            if nextDate == nil { changes["paused"] = true }
            _ = try await api.updatePlan(session: session, id: plan.id, changes: changes)
        }
        return posted
    }

    // MARK: Transactions

    func addTransaction(
        type: String,
        amountCentavos: Int,
        category: String,
        date: String,
        account: AccountRow?,
        card: CardRow?,
        note: String
    ) async throws {
        try await apply { session in
            try await self.api.createTransaction(
                session: session,
                id: HatiUUID.random(),
                type: type,
                amountCentavos: amountCentavos,
                category: category,
                date: date,
                accountName: account?.name ?? "",
                accountId: account?.id,
                cardId: card?.id ?? "",
                note: note
            )
        }
    }

    func updateTransaction(
        _ tx: TxRow,
        type: String,
        amountCentavos: Int,
        category: String,
        date: String,
        account: AccountRow?,
        note: String
    ) async throws {
        var changes: [String: Any] = ["category": category, "note": note]
        if (tx.card_id ?? "").isEmpty {
            changes["type"] = type
            changes["amount"] = amountCentavos
            changes["date"] = date
            changes["account"] = account?.name ?? ""
            changes["account_id"] = account?.id ?? NSNull()
            changes["card_id"] = ""
        }
        try await apply { session in
            try await self.api.updateTransaction(session: session, id: tx.id, changes: changes)
        }
    }

    func deleteTransaction(_ tx: TxRow) async {
        do {
            try await apply { session in
                try await self.api.deleteTransaction(session: session, id: tx.id)
            }
        } catch {
            recordFriendly(error)
        }
    }

    // MARK: Accounts, transfers, money movements

    func addAccount(name: String, type: String, openingBalance: Int, target: Int?) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter an account name.") }
        guard cleanName.count <= 80 else { throw HatiAPIError(message: "Keep the account name to 80 characters or fewer.") }
        let cleanTarget = type == "savings" ? target : nil
        try await apply { session in
            try await self.api.createAccount(session: session, name: cleanName, type: type, openingBalance: openingBalance, target: cleanTarget)
        }
    }

    func updateAccount(_ account: AccountRow, name: String, type: String, openingBalance: Int, target: Int?) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter an account name.") }
        guard cleanName.count <= 80 else { throw HatiAPIError(message: "Keep the account name to 80 characters or fewer.") }
        let cleanTarget = type == "savings" ? target : nil
        try await apply { session in
            try await self.api.updateAccount(session: session, id: account.id, name: cleanName, type: type, openingBalance: openingBalance, target: cleanTarget, deletedAt: nil)
        }
    }

    func removeAccount(_ account: AccountRow) async {
        do {
            try await apply { session in
                try await self.api.updateAccount(
                    session: session,
                    id: account.id,
                    name: account.name,
                    type: account.type,
                    openingBalance: account.opening_balance,
                    target: account.target_amount,
                    deletedAt: HatiDate.isoString(Date())
                )
            }
        } catch {
            recordFriendly(error)
        }
    }

    func addMoney(to account: AccountRow, amountCentavos: Int, date: String, category: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCategory.isEmpty else { throw HatiAPIError(message: "Enter a category.") }
        try await apply { session in
            try await self.api.createTransaction(
                session: session,
                id: HatiUUID.random(),
                type: "income",
                amountCentavos: amountCentavos,
                category: cleanCategory,
                date: date,
                accountName: account.name,
                accountId: account.id,
                cardId: "",
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    func withdraw(from account: AccountRow, amountCentavos: Int, date: String, category: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCategory.isEmpty else { throw HatiAPIError(message: "Enter a category.") }
        try await apply { session in
            try await self.api.createTransaction(
                session: session,
                id: HatiUUID.random(),
                type: "expense",
                amountCentavos: amountCentavos,
                category: cleanCategory,
                date: date,
                accountName: account.name,
                accountId: account.id,
                cardId: "",
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    func addTransfer(from: AccountRow, to: AccountRow, amountCentavos: Int, date: String, note: String) async throws {
        guard from.id != to.id else { throw HatiAPIError(message: "Choose two different accounts.") }
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        try await apply { session in
            try await self.api.createTransfer(
                session: session,
                from: from.id,
                to: to.id,
                amount: amountCentavos,
                date: date,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    func deleteTransfer(_ transfer: TransferRow) async {
        do {
            try await apply { session in
                try await self.api.deleteTransfer(session: session, id: transfer.id)
            }
        } catch {
            recordFriendly(error)
        }
    }

    // MARK: Cards

    func addCard(name: String, limit: Int) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter a card name.") }
        guard cleanName.count <= 80 else { throw HatiAPIError(message: "Keep the card name to 80 characters or fewer.") }
        guard limit > 0 else { throw HatiAPIError(message: "Enter a credit limit greater than zero.") }
        try await apply { session in
            try await self.api.createCard(session: session, name: cleanName, limit: limit)
        }
    }

    func updateCard(_ card: CardRow, name: String, limit: Int) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter a card name.") }
        guard limit > 0 else { throw HatiAPIError(message: "Enter a credit limit greater than zero.") }
        try await apply { session in
            try await self.api.updateCard(session: session, id: card.id, name: cleanName, limit: limit)
        }
    }

    func removeCard(_ card: CardRow) async {
        do {
            try await apply { session in
                try await self.api.deleteCard(session: session, id: card.id)
            }
        } catch {
            recordFriendly(error)
        }
    }

    // MARK: Recurring plans

    private func planPayload(from values: PlanValues, existing: PlanRow?) throws -> [String: Any] {
        let kind = values.kind
        guard kind == "bill" || kind == "income" else { throw HatiAPIError(message: "Choose a bill or salary plan.") }
        let name = values.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw HatiAPIError(message: "Enter a plan name.") }
        guard name.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        guard values.amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let category = values.category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !category.isEmpty else { throw HatiAPIError(message: "Enter a category.") }
        guard category.count <= 80 else { throw HatiAPIError(message: "Keep the category to 80 characters or fewer.") }
        guard ["monthly", "semimonthly", "weekly"].contains(values.frequency) else { throw HatiAPIError(message: "Choose how often this repeats.") }
        guard HatiDate.date(from: values.startDate) != nil else { throw HatiAPIError(message: "Choose a start date.") }
        if !values.endDate.isEmpty {
            guard HatiDate.date(from: values.endDate) != nil, values.endDate >= values.startDate else {
                throw HatiAPIError(message: "Choose an end date after the start date.")
            }
        }
        let dayOne = values.frequency == "weekly" ? 1 : values.dayOne
        if values.frequency != "weekly" && !(1...31).contains(dayOne) { throw HatiAPIError(message: "Choose a day between 1 and 31.") }
        let dayTwo = values.frequency == "semimonthly" ? values.dayTwo : 0
        if values.frequency == "semimonthly" && !(1...31).contains(dayTwo) { throw HatiAPIError(message: "Choose a second day between 1 and 31.") }
        let weekday = values.frequency == "weekly" ? (values.weekday ?? 0) : nil
        if values.frequency == "weekly" && !(0...6).contains(weekday ?? -1) { throw HatiAPIError(message: "Choose a weekday.") }
        if !values.sendTime.isEmpty && values.sendTime.range(of: "^([01]\\d|2[0-3]):[0-5]\\d$", options: .regularExpression) == nil {
            throw HatiAPIError(message: "Enter a valid notification time.")
        }

        let account = activeAccounts.first { $0.id == values.accountId }
        let card = activeCards.first { $0.id == values.cardId }
        if kind == "income" {
            if !values.cardId.isEmpty { throw HatiAPIError(message: "Salary cannot be posted to a credit card.") }
            guard account != nil else { throw HatiAPIError(message: "Choose an account for this salary.") }
        } else {
            if values.accountId.isEmpty == !values.cardId.isEmpty { throw HatiAPIError(message: "Choose either an account or a credit card.") }
            if !values.accountId.isEmpty && account == nil { throw HatiAPIError(message: "Select a valid account.") }
            if !values.cardId.isEmpty && card == nil { throw HatiAPIError(message: "Select a valid credit card.") }
        }

        let schedule = PlanSchedule(frequency: values.frequency, dayOne: dayOne, dayTwo: dayTwo, weekday: weekday, startDate: values.startDate, endDate: values.endDate.isEmpty ? nil : values.endDate)
        let changed: Bool
        if let existing {
            changed = existing.kind != kind || existing.frequency != values.frequency || existing.day_one != dayOne || existing.day_two != dayTwo || existing.weekday != weekday || existing.start_date != values.startDate || (existing.end_date ?? "") != values.endDate
        } else {
            changed = true
        }
        var nextDate: String
        if let existing, !changed, !existing.next_date.isEmpty {
            nextDate = existing.next_date
        } else {
            let today = HatiDate.today()
            let floor = values.startDate < today ? today : values.startDate
            guard let computed = HatiRecurrence.nextOnOrAfter(schedule, from: floor) else {
                throw HatiAPIError(message: "That schedule has no upcoming date.")
            }
            nextDate = computed
        }

        var payload: [String: Any] = [
            "kind": kind,
            "name": name,
            "amount": values.amountCentavos,
            "category": category,
            "card_id": kind == "income" ? "" : (card?.id ?? ""),
            "frequency": values.frequency,
            "day_one": dayOne,
            "day_two": dayTwo,
            "start_date": values.startDate,
            "next_date": nextDate,
            "send_time": values.sendTime,
            "auto_post": kind == "income" ? values.autoPost : false,
            "paused": existing?.paused ?? false,
        ]
        payload["account_id"] = account?.id ?? NSNull()
        payload["weekday"] = weekday ?? NSNull()
        payload["end_date"] = values.endDate.isEmpty ? NSNull() : values.endDate
        return payload
    }

    func addPlan(_ values: PlanValues) async throws {
        let payload = try planPayload(from: values, existing: nil)
        try await apply { session in
            try await self.api.createPlan(session: session, payload: payload)
        }
    }

    func updatePlan(_ plan: PlanRow, values: PlanValues) async throws {
        var payload = try planPayload(from: values, existing: plan)
        payload["deleted_at"] = NSNull()
        try await apply { session in
            try await self.api.updatePlan(session: session, id: plan.id, changes: payload)
        }
    }

    func skipPlan(_ plan: PlanRow) async {
        do {
            try await apply { session in
                let schedule = PlanSchedule(plan: plan)
                let nextDate = HatiRecurrence.nextOnOrAfter(schedule, from: HatiDate.addDays(plan.next_date, 1))
                var changes: [String: Any] = ["next_date": nextDate ?? plan.next_date]
                if nextDate == nil { changes["paused"] = true }
                return try await self.api.updatePlan(session: session, id: plan.id, changes: changes)
            }
        } catch {
            recordFriendly(error)
        }
    }

    func togglePlanPause(_ plan: PlanRow) async {
        do {
            try await apply { session in
                try await self.api.updatePlan(session: session, id: plan.id, changes: ["paused": !plan.paused])
            }
        } catch {
            recordFriendly(error)
        }
    }

    func deletePlan(_ plan: PlanRow) async {
        do {
            try await apply { session in
                try await self.api.updatePlan(session: session, id: plan.id, changes: ["deleted_at": HatiDate.isoString(Date())])
            }
        } catch {
            recordFriendly(error)
        }
    }

    func payBill(_ plan: PlanRow, amountCentavos: Int, date: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let occurrence = plan.next_date
        let transactionId = HatiUUID.v5("bill:\(plan.id):\(occurrence)")
        let account = activeAccounts.first { $0.id == plan.account_id }
        let card = activeCards.first { $0.id == plan.card_id }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNote = cleanNote.isEmpty ? plan.name : cleanNote
        try await apply { session in
            var active = try await self.api.createTransaction(
                session: session,
                id: transactionId,
                type: "expense",
                amountCentavos: amountCentavos,
                category: plan.category,
                date: date,
                accountName: account?.name ?? "",
                accountId: account?.id,
                cardId: card?.id ?? "",
                note: finalNote,
                ignoreDuplicates: true
            )
            let schedule = PlanSchedule(plan: plan)
            let nextDate = HatiRecurrence.nextOnOrAfter(schedule, from: HatiDate.addDays(occurrence, 1))
            var changes: [String: Any] = ["next_date": nextDate ?? plan.next_date]
            if nextDate == nil { changes["paused"] = true }
            active = try await self.api.updatePlan(session: active, id: plan.id, changes: changes)
            return active
        }
    }

    // MARK: Reminders

    private func reminderSendAtISO(dueDate: String, notifyTime: String) throws -> String? {
        let time = notifyTime.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !time.isEmpty else { return nil }
        guard let date = HatiDate.manilaDateTime(date: dueDate, time: time) else {
            throw HatiAPIError(message: "Enter a valid notification time.")
        }
        return HatiDate.isoString(date)
    }

    @discardableResult
    func addReminder(title: String, dueDate: String, notifyTime: String, card: CardRow?, amountCentavos: Int, statementDate: String, repeatMonthly: Bool = false) async throws -> String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { throw HatiAPIError(message: "Enter a payment name.") }
        guard cleanTitle.count <= 80 else { throw HatiAPIError(message: "Keep the payment name to 80 characters or fewer.") }
        guard HatiDate.date(from: dueDate) != nil else { throw HatiAPIError(message: "Choose a due date.") }
        let statement = statementDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !statement.isEmpty && card == nil { throw HatiAPIError(message: "Choose a primary card for a statement closing date.") }
        let sendAt = try reminderSendAtISO(dueDate: dueDate, notifyTime: notifyTime)
        if let sendAt, let date = HatiDate.parseISO(sendAt), date <= Date() {
            throw HatiAPIError(message: "Choose a future notification time.")
        }
        let cardId = card?.id ?? ""
        let amount = card == nil ? 0 : amountCentavos
        let id = HatiUUID.random()
        let version = HatiUUID.random()
        try await apply { session in
            try await self.api.saveReminder(
                session: session,
                id: id,
                title: cleanTitle,
                dueDate: dueDate,
                paid: false,
                cardId: cardId,
                amount: amount,
                sendAt: sendAt,
                version: version,
                previousVersion: nil,
                deleted: false,
                statementDate: statement.isEmpty ? nil : statement,
                primaryIds: [],
                supplementaryIds: []
            )
        }
        await setReminderRepeat(id: id, monthly: repeatMonthly, notifyTime: notifyTime)
        return id
    }

    func updateReminder(_ reminder: ReminderRow, title: String, dueDate: String, notifyTime: String, card: CardRow?, amountCentavos: Int, statementDate: String, repeatMonthly: Bool = false) async throws {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { throw HatiAPIError(message: "Enter a payment name.") }
        guard HatiDate.date(from: dueDate) != nil else { throw HatiAPIError(message: "Choose a due date.") }
        let statement = statementDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !statement.isEmpty && card == nil { throw HatiAPIError(message: "Choose a primary card for a statement closing date.") }
        let cardId = card?.id ?? ""
        let amount = card == nil ? 0 : amountCentavos
        if reminder.paid && (statement != (reminder.statement_closing_date ?? "") || cardId != (reminder.card_id ?? "") || amount != (reminder.amount ?? 0)) {
            throw HatiAPIError(message: "Undo the payment before changing its card, amount or statement date.")
        }
        let sendAt = try reminderSendAtISO(dueDate: dueDate, notifyTime: notifyTime)
        if sendAt != reminder.send_at, let sendAt, let date = HatiDate.parseISO(sendAt), date <= Date() {
            throw HatiAPIError(message: "Choose a future notification time.")
        }
        guard let previousVersion = reminder.version else { throw HatiAPIError(message: "This reminder changed. Pull to refresh and try again.") }
        let newVersion = HatiUUID.random()
        try await apply { session in
            try await self.api.saveReminder(
                session: session,
                id: reminder.id,
                title: cleanTitle,
                dueDate: dueDate,
                paid: reminder.paid,
                cardId: cardId,
                amount: amount,
                sendAt: sendAt,
                version: newVersion,
                previousVersion: previousVersion,
                deleted: false,
                statementDate: statement.isEmpty ? nil : statement,
                primaryIds: [],
                supplementaryIds: []
            )
        }
        await setReminderRepeat(id: reminder.id, monthly: repeatMonthly, notifyTime: notifyTime)
    }

    func toggleReminderPaid(_ reminder: ReminderRow, primaryIds: [String] = []) async throws {
        guard let previousVersion = reminder.version else { throw HatiAPIError(message: "This reminder changed. Pull to refresh and try again.") }
        let newPaid = !reminder.paid
        let cardId = reminder.card_id ?? ""
        let statement = reminder.statement_closing_date
        let dueDate = reminder.due_date ?? HatiDate.today()
        let monthly = isMonthlyReminder(reminder)

        if newPaid && monthly {
            // Mark paid and immediately move the due date to next month (same day, clamped).
            // The reminder stays paid ("Undo payment") until the new month starts.
            let paidVersion = HatiUUID.random()
            let nextDue = HatiDate.addMonths(dueDate, 1)
            try await apply { session in
                var active = try await self.api.saveReminder(
                    session: session,
                    id: reminder.id,
                    title: reminder.title,
                    dueDate: dueDate,
                    paid: true,
                    cardId: cardId,
                    amount: reminder.amount ?? 0,
                    sendAt: reminder.send_at,
                    version: paidVersion,
                    previousVersion: previousVersion,
                    deleted: false,
                    statementDate: statement,
                    primaryIds: primaryIds,
                    supplementaryIds: []
                )
                active = try await self.api.saveReminder(
                    session: active,
                    id: reminder.id,
                    title: reminder.title,
                    dueDate: nextDue,
                    paid: true,
                    cardId: cardId,
                    amount: reminder.amount ?? 0,
                    sendAt: reminder.send_at,
                    version: HatiUUID.random(),
                    previousVersion: paidVersion,
                    deleted: false,
                    statementDate: statement,
                    primaryIds: [],
                    supplementaryIds: []
                )
                return active
            }
            setPreviousDue(id: reminder.id, previous: dueDate)
            return
        }

        if !newPaid && monthly, let previousDue = reminderRepeats[reminder.id]?.previousDue {
            // Undo payment on a monthly reminder restores the original due date.
            let notifyTime = reminderRepeats[reminder.id]?.notifyTime ?? ""
            let restoredSendAt: String? = notifyTime.isEmpty
                ? reminder.send_at
                : HatiDate.manilaDateTime(date: previousDue, time: notifyTime).map { HatiDate.isoString($0) }
            try await apply { session in
                try await self.api.saveReminder(
                    session: session,
                    id: reminder.id,
                    title: reminder.title,
                    dueDate: previousDue,
                    paid: false,
                    cardId: cardId,
                    amount: reminder.amount ?? 0,
                    sendAt: restoredSendAt,
                    version: HatiUUID.random(),
                    previousVersion: previousVersion,
                    deleted: false,
                    statementDate: statement,
                    primaryIds: [],
                    supplementaryIds: []
                )
            }
            setPreviousDue(id: reminder.id, previous: nil)
            return
        }

        if newPaid && statement != nil && !cardId.isEmpty && statement! > HatiDate.today() {
            throw HatiAPIError(message: "The statement closing date cannot be in the future.")
        }
        let ids = newPaid ? primaryIds : []
        let newVersion = HatiUUID.random()
        try await apply { session in
            try await self.api.saveReminder(
                session: session,
                id: reminder.id,
                title: reminder.title,
                dueDate: dueDate,
                paid: newPaid,
                cardId: cardId,
                amount: reminder.amount ?? 0,
                sendAt: reminder.send_at,
                version: newVersion,
                previousVersion: previousVersion,
                deleted: false,
                statementDate: statement,
                primaryIds: ids,
                supplementaryIds: []
            )
        }
    }

    /// Paid monthly reminders reset to unpaid once their due month arrives (or has passed):
    /// the due date stays in / moves to that month, the alert time follows it, and a statement
    /// closing date (one month behind) moves to match.
    private func rolloverMonthlyReminders(session: HatiSession, list: [ReminderRow], month: String) async throws -> (HatiSession, Bool) {
        var active = session
        var advanced = false
        for reminder in list where reminder.paid && isMonthlyReminder(reminder) {
            let dueDate = reminder.due_date ?? HatiDate.today()
            let dueMonth = String(dueDate.prefix(7))
            guard dueMonth <= month else { continue }
            let from = HatiDate.yearMonth(dueMonth)
            let to = HatiDate.yearMonth(month)
            let monthsAdvanced = max(0, (to.year - from.year) * 12 + (to.month - from.month))
            let nextDue = monthsAdvanced > 0 ? HatiDate.addMonths(dueDate, monthsAdvanced) : dueDate
            let nextStatement: String? = {
                guard let statement = reminder.statement_closing_date, !statement.isEmpty else { return reminder.statement_closing_date }
                return HatiDate.addMonths(statement, monthsAdvanced + 1)
            }()
            let notify = reminderRepeats[reminder.id]?.notifyTime
                ?? HatiDate.parseISO(reminder.send_at).map { HatiDate.manilaTime24($0) }
                ?? ""
            let nextSendAt: String? = notify.isEmpty
                ? nil
                : HatiDate.manilaDateTime(date: nextDue, time: notify).map { HatiDate.isoString($0) }
            active = try await api.saveReminder(
                session: active,
                id: reminder.id,
                title: reminder.title,
                dueDate: nextDue,
                paid: false,
                cardId: reminder.card_id ?? "",
                amount: reminder.amount ?? 0,
                sendAt: nextSendAt,
                version: HatiUUID.random(),
                previousVersion: reminder.version,
                deleted: false,
                statementDate: nextStatement,
                primaryIds: [],
                supplementaryIds: []
            )
            setPreviousDue(id: reminder.id, previous: nil)
            advanced = true
        }
        return (active, advanced)
    }

    /// Refreshes paid monthly reminders for a given month (defaults to the current month).
    /// Returns true when at least one reminder was rolled over to a new month.
    @discardableResult
    func refreshMonthlyReminders(month: String = HatiDate.monthKey()) async -> Bool {
        guard let current = latestSession() else { return false }
        do {
            let (active, advanced) = try await rolloverMonthlyReminders(session: current, list: reminders, month: month)
            if advanced {
                session = active
                HatiStore.save(session: active)
                await refresh()
            }
            return advanced
        } catch {
            recordFriendly(error)
            return false
        }
    }

    func deleteReminder(_ reminder: ReminderRow) async {
        do {
            try await apply { session in
                try await self.api.saveReminder(
                    session: session,
                    id: reminder.id,
                    title: reminder.title,
                    dueDate: reminder.due_date ?? HatiDate.today(),
                    paid: reminder.paid,
                    cardId: reminder.card_id ?? "",
                    amount: reminder.amount ?? 0,
                    sendAt: reminder.send_at,
                    version: HatiUUID.random(),
                    previousVersion: reminder.version,
                    deleted: true,
                    statementDate: reminder.statement_closing_date,
                    primaryIds: [],
                    supplementaryIds: []
                )
            }
            await setReminderRepeat(id: reminder.id, monthly: false, notifyTime: "")
            clearReminderRepeat(id: reminder.id)
        } catch {
            recordFriendly(error)
        }
    }

    /// Purchases on a card up to a statement closing date that are not yet allocated to a paid statement.
    func statementCandidates(cardId: String, closingDate: String) -> [TxRow] {
        let allocated = Set(allocations.map { $0.transaction_id })
        return transactions
            .filter { tx in
                tx.deleted_at == nil && tx.card_id == cardId && tx.type == "expense" && tx.date <= closingDate && !allocated.contains(tx.id)
            }
            .sorted { $0.date > $1.date }
    }

    // MARK: Notifications

    func enableNotifications() async {
        let granted = await HatiNotifications.requestAuthorization()
        notificationsEnabled = granted
        UserDefaults.standard.set(granted, forKey: "hati.notifications.enabled")
        if granted {
            await HatiNotifications.reschedule(reminders: activeReminders, plans: activePlans)
        } else {
            error = "Notifications are off. Enable them for Hati in iPhone Settings to get bill alerts."
        }
    }

    // MARK: CSV exports

    func monthlySeries(count: Int) -> [MonthTotal] {
        var keys: [String] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            keys.append(HatiDate.shiftMonth(selectedMonth, by: -offset))
        }
        var rows = keys.map { MonthTotal(month: $0, label: HatiFormat.monthTitle($0), income: 0, expenses: 0) }
        let indexByKey = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($0.element, $0.offset) })
        for tx in transactions where tx.deleted_at == nil {
            let key = String(tx.date.prefix(7))
            guard let index = indexByKey[key] else { continue }
            if tx.type == "income" { rows[index].income += tx.amount }
            else if tx.type == "expense" { rows[index].expenses += tx.amount }
        }
        return rows
    }

    func reportCsv() -> String {
        let series = monthlySeries(count: 6)
        let monthRows = transactions(forMonth: selectedMonth)
        var groups: [String: (name: String, amount: Int)] = [:]
        for tx in monthRows where tx.type == "expense" {
            let name = tx.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            let existing = groups[key]
            groups[key] = (existing?.name ?? (name.isEmpty ? "Uncategorized" : name), (existing?.amount ?? 0) + tx.amount)
        }
        let categories = groups.values.sorted { $0.amount > $1.amount }
        func csv(_ value: String) -> String {
            "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        var lines = ["Month,Income (PHP),Expenses (PHP),Net (PHP)"]
        for row in series {
            lines.append("\(csv(row.label)),\(csv(String(format: "%.2f", Double(row.income) / 100))),\(csv(String(format: "%.2f", Double(row.expenses) / 100))),\(csv(String(format: "%.2f", Double(row.net) / 100)))")
        }
        lines.append("")
        lines.append("Category,Amount (PHP)")
        for row in categories {
            lines.append("\(csv(row.name)),\(csv(String(format: "%.2f", Double(row.amount) / 100)))")
        }
        return lines.joined(separator: "\r\n")
    }

    func exportFilename() -> String {
        "hati-\(selectedMonth).csv"
    }

    // MARK: Helpers

    func report(_ error: Error) {
        recordFriendly(error)
    }

    private func recordFriendly(_ error: Error) {
        let message = friendly(error)
        if !message.isEmpty { self.error = message }
    }

    private func friendly(_ error: Error) -> String {
        if let apiError = error as? HatiAPIError { return apiError.message }
        if error is CancellationError { return "" }
        let text = error.localizedDescription
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return "" }
            if [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .timedOut, .notConnectedToInternet].contains(urlError.code) {
                return "You appear to be offline. Check your connection and try again."
            }
        }
        if text.lowercased() == "cancelled" || text.lowercased() == "canceled" { return "" }
        if text.lowercased().contains("offline") || text.lowercased().contains("internet") || text.lowercased().contains("network") {
            return "You appear to be offline. Check your connection and try again."
        }
        return text
    }
}

struct MonthTotal: Identifiable, Equatable {
    var id: String { month }
    let month: String
    let label: String
    var income: Int
    var expenses: Int
    var net: Int { income - expenses }
}
