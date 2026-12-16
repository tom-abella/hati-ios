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
    /// Changes made on this phone that still need to be sent to Supabase.
    @Published var pendingOps: [PendingOp] = []
    @Published var isOffline = false
    @Published var breakdowns: [BreakdownRow] = []
    @Published var splitParticipants: [ParticipantRow] = []
    @Published var breakdownExpenses: [BreakdownExpenseRow] = []
    @Published var installments: [InstallmentRow] = []
    /// Tab requested by a widget/shortcut deep link (hati://tab/<section>); cleared once shown.
    @Published var requestedTab: HatiSection?
    private var hasServerRepeatColumn = false
    private var refreshQueued = false

    let api: HatiAPI

    init(api: HatiAPI = HatiAPI()) {
        self.api = api
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            seedDemo()
            return
        }
        #endif
        session = HatiStore.session()
        snapshot = HatiStore.snapshot()
        reminderRepeats = HatiStore.reminderRepeats()
        pendingOps = HatiStore.pendingOps()
        notificationsEnabled = UserDefaults.standard.bool(forKey: "hati.notifications.enabled")
        // Show what was saved on this phone straight away (works offline).
        if let stored = session, let cache = HatiStore.localCache(), cache.userId == stored.userId {
            applyCache(cache)
        }
        if let stored = session, let split = HatiStore.splitCache(), split.userId == stored.userId {
            applySplit(HatiSplitData(breakdowns: split.breakdowns, participants: split.participants, expenses: split.expenses))
        }
        if let stored = session, let cached = HatiStore.installmentCache(), cached.userId == stored.userId {
            installments = cached.installments
        }
    }

    var pendingCount: Int { pendingOps.count }

    @Published var appPrivacyHidden: Bool = HatiStore.appPrivacyHidden()

    /// Flips the widget privacy mask ("₱••••") and reloads the widget timelines.
    func toggleWidgetPrivacy() {
        let hidden = HatiStore.togglePrivacyHidden()
        WidgetCenter.shared.reloadAllTimelines()
        showTransientInfo(hidden ? "Widget amounts hidden — go back to your Home Screen to see." : "Widget amounts visible again.")
    }

    /// Flips the in-app eye mask ("₱••••") for every amount displayed inside the app.
    func toggleAppPrivacy() {
        appPrivacyHidden = HatiStore.toggleAppPrivacyHidden()
        showTransientInfo(appPrivacyHidden ? "Amounts hidden — tap the eye to show them." : "Amounts visible again.")
    }

    private func showTransientInfo(_ message: String) {
        info = message
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if self.info == message { self.info = nil }
        }
    }

    var activeBreakdowns: [BreakdownRow] { breakdowns.filter { $0.deleted_at == nil && !$0.isArchived } }
    var archivedBreakdowns: [BreakdownRow] { breakdowns.filter { $0.deleted_at == nil && $0.isArchived } }

    func splitParticipants(for breakdownId: String) -> [ParticipantRow] {
        splitParticipants
            .filter { $0.breakdown_id == breakdownId && $0.deleted_at == nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func splitExpenses(for breakdownId: String) -> [BreakdownExpenseRow] {
        breakdownExpenses
            .filter { $0.breakdown_id == breakdownId && $0.deleted_at == nil }
            .sorted { left, right in
                left.expense_date == right.expense_date ? (left.created_at ?? "") > (right.created_at ?? "") : left.expense_date > right.expense_date
            }
    }

    func splitTotal(for breakdownId: String) -> Int {
        SplitMath.total(splitExpenses(for: breakdownId))
    }

    func splitTotals(for breakdownId: String) -> [SplitParticipantTotals] {
        SplitMath.totals(participants: splitParticipants(for: breakdownId), expenses: splitExpenses(for: breakdownId))
    }

    func splitSettlements(for breakdownId: String) -> [SplitTransfer] {
        SplitMath.settlements(splitTotals(for: breakdownId))
    }

    func splitParticipantName(_ id: String) -> String {
        splitParticipants.first { $0.id == id }?.name ?? "Removed person"
    }

    /// Handles hati:// links from the widget and Shortcuts (hati://tab/reminders etc.).
    func open(_ url: URL) {
        guard url.scheme?.lowercased() == HatiLink.scheme else { return }
        let segments = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).map { $0.lowercased() }
        // Widget logo tap: works even when the widget sits in a stack (plain link -> app).
        if segments.first == "privacy", segments.dropFirst().first == "toggle" {
            toggleWidgetPrivacy()
            return
        }
        let name = segments.first == "tab" ? segments.dropFirst().first : segments.first
        guard let name, let tab = HatiSection.allCases.first(where: { $0.rawValue.lowercased() == name }) else { return }
        requestedTab = tab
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
        for tx in transactions where tx.deleted_at == nil && tx.account_id == account.id && ((tx.card_id ?? "").isEmpty || tx.type == "card_payment") {
            if tx.type == "income" { balance += tx.amount }
            else if tx.type == "expense" || tx.type == "card_payment" { balance -= tx.amount }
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
        let repaid = transactions
            .filter { $0.deleted_at == nil && $0.type == "card_payment" && $0.card_id == card.id }
            .reduce(0) { $0 + $1.amount }
        return card.credit_limit - spent + paid + repaid
    }

    /// Card balance still owed (purchases minus payments and repayments).
    func cardOutstanding(_ card: CardRow) -> Int {
        max(0, card.credit_limit - availableCredit(card))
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

    private func setReminderRepeat(id: String, monthly: Bool, notifyTime: String) {
        let time = notifyTime.trimmingCharacters(in: .whitespacesAndNewlines)
        var repeats = reminderRepeats
        repeats[id] = ReminderRepeat(monthly: monthly, notifyTime: time.isEmpty ? nil : time)
        reminderRepeats = repeats
        HatiStore.saveReminderRepeats(repeats)
        // When the repeat_monthly column exists and is writable (SQL update applied), sync it too.
        if hasServerRepeatColumn {
            enqueue(kind: "reminder.repeat", data: ["id": id, "monthly": monthly])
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
            adoptSession(fresh)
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
                adoptSession(fresh)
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
        pendingOps = []
        isOffline = false
        HatiStore.clearOfflineData()
        breakdowns = []
        splitParticipants = []
        breakdownExpenses = []
        installments = []
        selectedMonth = HatiDate.monthKey()
        didLoad = false
        await HatiNotifications.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func adoptSession(_ fresh: HatiSession) {
        let cachedUser = HatiStore.localCache()?.userId
        if let cachedUser, cachedUser != fresh.userId {
            HatiStore.clearOfflineData()
            pendingOps = []
            transactions = []
            accounts = []
            transfers = []
            cards = []
            reminders = []
            allocations = []
            plans = []
            breakdowns = []
            splitParticipants = []
            breakdownExpenses = []
            installments = []
            didLoad = false
        }
        session = fresh
        HatiStore.save(session: fresh)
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
        guard latestSession() != nil else { return }
        if isLoading {
            refreshQueued = true
            return
        }
        isLoading = true
        defer {
            isLoading = false
            if refreshQueued {
                refreshQueued = false
                Task { await self.refresh() }
            }
        }
        do {
            // Pick up changes written by Shortcuts intents or the widget since our last load.
            let diskPending = HatiStore.pendingOps()
            if diskPending != pendingOps { pendingOps = diskPending }
            var syncWarning: String?
            // 1. Send the changes made on this phone (queued while offline), oldest first.
            if !pendingOps.isEmpty, let current = latestSession() {
                let result = try await syncPendingOps(session: current)
                session = result.session
                HatiStore.save(session: result.session)
                syncWarning = result.warning
                if !pendingOps.isEmpty {
                    // Something couldn't be sent yet (SQL migration not applied or a server
                    // hiccup). Keep the on-device view instead of overwriting it with older
                    // server data; the queue retries on the next refresh.
                    self.error = "Some changes are waiting to sync. Pull to refresh to try again."
                    isOffline = false
                    return
                }
            }
            guard let current = latestSession() else { return }
            // 2. Pull the latest records from Supabase.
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
            if let split = try? await api.loadSplit(session: active) {
                applySplit(split)
            }
            if let rows = try? await api.loadInstallments(session: active) {
                applyInstallments(rows)
            }
            if postDueInstallmentsIfNeeded() {
                rebuildSnapshotFromLocal()
                saveLocalCache()
                saveInstallmentCache()
                if let current = latestSession() {
                    let synced = try await syncPendingOps(session: current)
                    session = synced.session
                    HatiStore.save(session: synced.session)
                }
                if pendingOps.isEmpty, let current = latestSession() {
                    let reloaded = try await api.loadAll(session: current)
                    apply(reloaded.0)
                    if let rows = try? await api.loadInstallments(session: reloaded.1) {
                        applyInstallments(rows)
                    }
                }
            }
            isOffline = false
            error = syncWarning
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
        } catch let urlError as URLError where isConnectivityError(urlError) {
            showOfflineState()
        } catch {
            recordFriendly(error)
        }
    }

    private func isConnectivityError(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
             .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }

    /// Keeps the on-device data usable when the network is unavailable and explains what will sync.
    private func showOfflineState() {
        isOffline = true
        if let current = session, let cache = HatiStore.localCache(), cache.userId == current.userId {
            // Reload from disk so changes made by Shortcuts intents show up even without a network.
            applyCache(cache)
        }
        if let current = session, let split = HatiStore.splitCache(), split.userId == current.userId {
            applySplit(HatiSplitData(breakdowns: split.breakdowns, participants: split.participants, expenses: split.expenses))
        }
        if let current = session, let cached = HatiStore.installmentCache(), cached.userId == current.userId {
            installments = cached.installments
        }
        let count = pendingOps.count
        error = count == 0
            ? "You're offline. Showing the data saved on this phone."
            : "You're offline. \(count) change\(count == 1 ? "" : "s") saved on this phone and will sync when you're back online."
    }

    private func localData() -> HatiData {
        HatiData(
            transactions: transactions,
            accounts: accounts,
            transfers: transfers,
            cards: cards,
            reminders: reminders,
            allocations: allocations,
            plans: plans,
            hasRepeatColumn: hasServerRepeatColumn
        )
    }

    /// Rebuilds the widget/derived snapshot from the records held on this phone.
    private func rebuildSnapshotFromLocal() {
        let fresh = HatiBuilder.snapshot(from: localData())
        snapshot = fresh
        HatiStore.save(fresh)
    }

    private func applyCache(_ cache: HatiLocalCache) {
        transactions = cache.transactions
        accounts = cache.accounts
        transfers = cache.transfers
        cards = cache.cards
        reminders = cache.reminders
        allocations = cache.allocations
        plans = cache.plans
        hasServerRepeatColumn = cache.hasRepeatColumn
        didLoad = true
        rebuildSnapshotFromLocal()
    }

    private func saveLocalCache() {
        guard let current = session, !isDemo else { return }
        HatiStore.saveLocalCache(HatiLocalCache(
            userId: current.userId,
            transactions: transactions,
            accounts: accounts,
            transfers: transfers,
            cards: cards,
            reminders: reminders,
            allocations: allocations,
            plans: plans,
            hasRepeatColumn: hasServerRepeatColumn
        ))
    }

    private func saveSplitCache() {
        guard let current = session, !isDemo else { return }
        HatiStore.saveSplitCache(HatiSplitCache(
            userId: current.userId,
            breakdowns: breakdowns,
            participants: splitParticipants,
            expenses: breakdownExpenses
        ))
    }

    private func applySplit(_ data: HatiSplitData) {
        let ids = Set(data.breakdowns.map { $0.id })
        breakdowns = data.breakdowns
        // Ignore rows whose breakdown was deleted elsewhere.
        splitParticipants = data.participants.filter { ids.contains($0.breakdown_id) }
        breakdownExpenses = data.expenses.filter { ids.contains($0.breakdown_id) }
        saveSplitCache()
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
        saveLocalCache()
    }

    private func apply(_ call: @escaping (HatiSession) async throws -> HatiSession) async throws {
        guard let current = latestSession() else { throw HatiAPIError(message: "Sign in first.") }
        let active = try await call(current)
        session = active
        HatiStore.save(session: active)
        await refresh()
        if session == nil, let message = error { throw HatiAPIError(message: message) }
    }

    /// Applies a change on this phone right away (optimistically), saves it locally and queues it
    /// for Supabase. Online, the queue is sent right away; offline it waits for the next refresh.
    private func commitChange() async {
        rebuildSnapshotFromLocal()
        saveLocalCache()
        saveSplitCache()
        saveInstallmentCache()
        await refresh()
    }

    func enqueue(kind: String, data: [String: Any]) {
        pendingOps.append(PendingOp(kind: kind, data: data))
        HatiStore.savePendingOps(pendingOps)
    }

    /// Sends queued changes in order. Network errors stop the run and keep the remaining ops;
    /// changes the server rejects (4xx other than auth/rate-limit) are dropped with a message.
    private func syncPendingOps(session: HatiSession) async throws -> (session: HatiSession, warning: String?) {
        var active = session
        var remaining: [PendingOp] = []
        var warning: String?
        var stopped = false
        let ops = pendingOps
        for (index, op) in ops.enumerated() {
            if stopped {
                remaining.append(op)
                continue
            }
            do {
                active = try await replay(op, session: active)
            } catch let apiError as HatiAPIError {
                if let status = apiError.status, status == 404, (op.kind.hasPrefix("split.") || op.kind.hasPrefix("installment.")) {
                    // Split/installment tables not created yet (SQL migration not applied): keep queued.
                    remaining.append(op)
                    stopped = true
                } else if apiError.status == 400,
                          (apiError.message.contains("transactions_type_check") || apiError.message.contains("installment_id") || apiError.message.contains("card_installments")) {
                    // Card repayment / installment SQL migration not applied yet: keep it queued.
                    remaining.append(op)
                    stopped = true
                } else if let status = apiError.status, (400..<500).contains(status), status != 401, status != 429 {
                    // The server rejected this change (validation or conflict): drop it, keep the rest.
                    // The repeat flag also lives on the phone, so a rejected repeat update (e.g. the
                    // repeat_monthly grant hasn't been applied yet) is ignored silently.
                    if op.kind != "reminder.repeat", warning == nil {
                        warning = apiError.message
                    }
                } else {
                    remaining.append(op)
                    stopped = true
                }
            } catch is CancellationError {
                remaining.append(op)
                stopped = true
            } catch {
                // Network problem: keep this change and everything after it for the next try.
                remaining.append(contentsOf: ops[index...])
                pendingOps = remaining
                HatiStore.savePendingOps(remaining)
                throw error
            }
        }
        pendingOps = remaining
        HatiStore.savePendingOps(remaining)
        if !remaining.isEmpty, warning == nil {
            self.error = "Some changes could not be sent yet. Pull to refresh to try again."
        }
        return (active, warning)
    }

    private func replay(_ op: PendingOp, session: HatiSession) async throws -> HatiSession {
        let d = op.data
        switch op.kind {
        case "tx.create":
            return try await api.createTransaction(
                session: session,
                id: d["id"]?.stringValue ?? "",
                type: d["type"]?.stringValue ?? "expense",
                amountCentavos: d["amount"]?.intValue ?? 0,
                category: d["category"]?.stringValue ?? "",
                date: d["date"]?.stringValue ?? HatiDate.today(),
                accountName: d["account"]?.stringValue ?? "",
                accountId: d["account_id"]?.stringValue,
                cardId: d["card_id"]?.stringValue ?? "",
                note: d["note"]?.stringValue ?? "",
                ignoreDuplicates: d["ignoreDuplicates"]?.boolValue ?? false,
                installmentId: d["installment_id"]?.stringValue
            )
        case "tx.update":
            return try await api.updateTransaction(session: session, id: d["id"]?.stringValue ?? "", changes: d["changes"]?.objectValue?.mapValues { $0.anyValue } ?? [:])
        case "tx.delete":
            return try await api.deleteTransaction(session: session, id: d["id"]?.stringValue ?? "")
        case "account.create":
            return try await api.createAccount(
                session: session,
                id: d["id"]?.stringValue ?? "",
                name: d["name"]?.stringValue ?? "",
                type: d["type"]?.stringValue ?? "cash",
                openingBalance: d["opening_balance"]?.intValue ?? 0,
                target: d["target_amount"]?.intValue
            )
        case "account.update":
            return try await api.updateAccount(
                session: session,
                id: d["id"]?.stringValue ?? "",
                name: d["name"]?.stringValue ?? "",
                type: d["type"]?.stringValue ?? "cash",
                openingBalance: d["opening_balance"]?.intValue ?? 0,
                target: d["target_amount"]?.intValue,
                deletedAt: d["deleted_at"]?.stringValue
            )
        case "transfer.create":
            return try await api.createTransfer(
                session: session,
                id: d["id"]?.stringValue ?? "",
                from: d["from"]?.stringValue ?? "",
                to: d["to"]?.stringValue ?? "",
                amount: d["amount"]?.intValue ?? 0,
                date: d["date"]?.stringValue ?? HatiDate.today(),
                note: d["note"]?.stringValue ?? ""
            )
        case "transfer.delete":
            return try await api.deleteTransfer(session: session, id: d["id"]?.stringValue ?? "")
        case "card.create":
            return try await api.createCard(session: session, id: d["id"]?.stringValue ?? "", name: d["name"]?.stringValue ?? "", limit: d["credit_limit"]?.intValue ?? 0)
        case "card.update":
            return try await api.updateCard(session: session, id: d["id"]?.stringValue ?? "", name: d["name"]?.stringValue ?? "", limit: d["credit_limit"]?.intValue ?? 0)
        case "card.delete":
            return try await api.deleteCard(session: session, id: d["id"]?.stringValue ?? "")
        case "plan.create":
            return try await api.createPlan(session: session, id: d["id"]?.stringValue ?? "", payload: d["payload"]?.objectValue?.mapValues { $0.anyValue } ?? [:])
        case "plan.update":
            return try await api.updatePlan(session: session, id: d["id"]?.stringValue ?? "", changes: d["changes"]?.objectValue?.mapValues { $0.anyValue } ?? [:])
        case "reminder.save":
            return try await api.saveReminder(
                session: session,
                id: d["id"]?.stringValue ?? "",
                title: d["title"]?.stringValue ?? "",
                dueDate: d["due_date"]?.stringValue ?? HatiDate.today(),
                paid: d["paid"]?.boolValue ?? false,
                cardId: d["card_id"]?.stringValue ?? "",
                amount: d["amount"]?.intValue ?? 0,
                sendAt: d["send_at"]?.stringValue,
                version: d["version"]?.stringValue ?? HatiUUID.random(),
                previousVersion: d["previous_version"]?.stringValue,
                deleted: d["deleted"]?.boolValue ?? false,
                statementDate: d["statement_closing_date"]?.stringValue,
                primaryIds: d["primary_ids"]?.arrayValue?.compactMap { $0.stringValue } ?? [],
                supplementaryIds: d["supplementary_ids"]?.arrayValue?.compactMap { $0.stringValue } ?? []
            )
        case "reminder.repeat":
            return try await api.setReminderRepeatMonthly(session: session, id: d["id"]?.stringValue ?? "", monthly: d["monthly"]?.boolValue ?? false)
        case "split.breakdown.create":
            return try await api.createBreakdown(
                session: session,
                id: d["id"]?.stringValue ?? "",
                userId: d["user_id"]?.stringValue ?? session.userId,
                name: d["name"]?.stringValue ?? "",
                currency: d["currency"]?.stringValue ?? "PHP"
            )
        case "split.breakdown.update":
            return try await api.updateBreakdown(
                session: session,
                id: d["id"]?.stringValue ?? "",
                changes: d["changes"]?.objectValue?.mapValues { $0.anyValue } ?? [:]
            )
        case "split.participant.create":
            return try await api.createParticipant(
                session: session,
                id: d["id"]?.stringValue ?? "",
                breakdownId: d["breakdown_id"]?.stringValue ?? "",
                userId: d["user_id"]?.stringValue ?? session.userId,
                name: d["name"]?.stringValue ?? ""
            )
        case "split.participant.update":
            return try await api.updateParticipant(
                session: session,
                id: d["id"]?.stringValue ?? "",
                changes: d["changes"]?.objectValue?.mapValues { $0.anyValue } ?? [:]
            )
        case "split.expense.create":
            return try await api.createBreakdownExpense(
                session: session,
                id: d["id"]?.stringValue ?? "",
                breakdownId: d["breakdown_id"]?.stringValue ?? "",
                userId: d["user_id"]?.stringValue ?? session.userId,
                name: d["name"]?.stringValue ?? "",
                amount: d["amount"]?.intValue ?? 0,
                payerId: d["payer_id"]?.stringValue ?? "",
                participantIds: d["participant_ids"]?.arrayValue?.compactMap { $0.stringValue } ?? [],
                date: d["expense_date"]?.stringValue ?? HatiDate.today()
            )
        case "split.expense.update":
            return try await api.updateBreakdownExpense(
                session: session,
                id: d["id"]?.stringValue ?? "",
                changes: d["changes"]?.objectValue?.mapValues { $0.anyValue } ?? [:]
            )
        case "installment.create":
            return try await api.createInstallment(
                session: session,
                id: d["id"]?.stringValue ?? "",
                userId: d["user_id"]?.stringValue ?? session.userId,
                cardId: d["card_id"]?.stringValue ?? "",
                accountId: d["account_id"]?.stringValue,
                name: d["name"]?.stringValue ?? "",
                principal: d["principal"]?.intValue ?? 0,
                months: d["months"]?.intValue ?? 1,
                totalInterest: d["total_interest"]?.intValue ?? 0,
                firstDueDate: d["first_due_date"]?.stringValue ?? HatiDate.today(),
                autoPost: d["auto_post"]?.boolValue ?? false
            )
        case "installment.update":
            return try await api.updateInstallment(
                session: session,
                id: d["id"]?.stringValue ?? "",
                changes: d["changes"]?.objectValue?.mapValues { $0.anyValue } ?? [:]
            )
        default:
            return session
        }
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
        let id = HatiUUID.random()
        transactions.insert(
            TxRow(id: id, type: type, amount: amountCentavos, category: category, date: date, account: account?.name ?? "", note: note, card_id: card?.id ?? "", account_id: account?.id, deleted_at: nil),
            at: 0
        )
        enqueue(kind: "tx.create", data: [
            "id": id,
            "type": type,
            "amount": amountCentavos,
            "category": category,
            "date": date,
            "account": account?.name ?? "",
            "account_id": account?.id ?? NSNull(),
            "card_id": card?.id ?? "",
            "note": note,
            "ignoreDuplicates": false,
        ])
        await commitChange()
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
        let isRepayment = tx.type == "card_payment"
        // Card purchases keep amount/date/card locked to protect statement payments.
        let isCardPurchase = !(tx.card_id ?? "").isEmpty && !isRepayment
        var changes: [String: Any] = ["category": category, "note": note]
        if !isCardPurchase {
            changes["type"] = isRepayment ? "card_payment" : type
            changes["amount"] = amountCentavos
            changes["date"] = date
            changes["account"] = account?.name ?? ""
            changes["account_id"] = account?.id ?? NSNull()
            if !isRepayment { changes["card_id"] = "" }
        }
        if let index = transactions.firstIndex(where: { $0.id == tx.id }) {
            let old = transactions[index]
            transactions[index] = TxRow(
                id: old.id,
                type: isCardPurchase ? old.type : (isRepayment ? "card_payment" : type),
                amount: isCardPurchase ? old.amount : amountCentavos,
                category: category,
                date: isCardPurchase ? old.date : date,
                account: isCardPurchase ? old.account : (account?.name ?? ""),
                note: note,
                card_id: old.card_id,
                account_id: isCardPurchase ? old.account_id : account?.id,
                deleted_at: old.deleted_at
            )
        }
        enqueue(kind: "tx.update", data: ["id": tx.id, "changes": changes])
        await commitChange()
    }

    /// Pays down a credit card: deducts from the funding account and replenishes the card's
    /// available credit. Not counted as income or spending (the card purchases already were).
    func addCardRepayment(card: CardRow, amountCentavos: Int, account: AccountRow?, date: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        guard HatiDate.date(from: date) != nil else { throw HatiAPIError(message: "Choose a date.") }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanNote.count <= 250 else { throw HatiAPIError(message: "Keep the note to 250 characters or fewer.") }
        let id = HatiUUID.random()
        transactions.insert(TxRow(
            id: id,
            type: "card_payment",
            amount: amountCentavos,
            category: "Card payment",
            date: date,
            account: account?.name ?? "",
            note: cleanNote,
            card_id: card.id,
            account_id: account?.id,
            deleted_at: nil
        ), at: 0)
        enqueue(kind: "tx.create", data: [
            "id": id,
            "type": "card_payment",
            "amount": amountCentavos,
            "category": "Card payment",
            "date": date,
            "account": account?.name ?? "",
            "account_id": account?.id ?? NSNull(),
            "card_id": card.id,
            "note": cleanNote,
            "ignoreDuplicates": false,
        ])
        await commitChange()
    }

    func deleteTransaction(_ tx: TxRow) async {
        transactions.removeAll { $0.id == tx.id }
        enqueue(kind: "tx.delete", data: ["id": tx.id])
        await commitChange()
    }

    // MARK: Accounts, transfers, money movements

    func addAccount(name: String, type: String, openingBalance: Int, target: Int?) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter an account name.") }
        guard cleanName.count <= 80 else { throw HatiAPIError(message: "Keep the account name to 80 characters or fewer.") }
        let cleanTarget = type == "savings" ? target : nil
        let id = HatiUUID.random()
        accounts.append(AccountRow(id: id, name: cleanName, type: type, opening_balance: openingBalance, target_amount: cleanTarget, deleted_at: nil))
        enqueue(kind: "account.create", data: [
            "id": id,
            "name": cleanName,
            "type": type,
            "opening_balance": openingBalance,
            "target_amount": cleanTarget ?? NSNull(),
        ])
        await commitChange()
    }

    func updateAccount(_ account: AccountRow, name: String, type: String, openingBalance: Int, target: Int?) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter an account name.") }
        guard cleanName.count <= 80 else { throw HatiAPIError(message: "Keep the account name to 80 characters or fewer.") }
        let cleanTarget = type == "savings" ? target : nil
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = AccountRow(id: account.id, name: cleanName, type: type, opening_balance: openingBalance, target_amount: cleanTarget, deleted_at: nil)
        }
        enqueue(kind: "account.update", data: [
            "id": account.id,
            "name": cleanName,
            "type": type,
            "opening_balance": openingBalance,
            "target_amount": cleanTarget ?? NSNull(),
            "deleted_at": NSNull(),
        ])
        await commitChange()
    }

    func removeAccount(_ account: AccountRow) async {
        accounts.removeAll { $0.id == account.id }
        enqueue(kind: "account.update", data: [
            "id": account.id,
            "name": account.name,
            "type": account.type,
            "opening_balance": account.opening_balance,
            "target_amount": account.target_amount ?? NSNull(),
            "deleted_at": HatiDate.isoString(Date()),
        ])
        await commitChange()
    }

    func addMoney(to account: AccountRow, amountCentavos: Int, date: String, category: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCategory.isEmpty else { throw HatiAPIError(message: "Enter a category.") }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = HatiUUID.random()
        transactions.insert(
            TxRow(id: id, type: "income", amount: amountCentavos, category: cleanCategory, date: date, account: account.name, note: cleanNote, card_id: "", account_id: account.id, deleted_at: nil),
            at: 0
        )
        enqueue(kind: "tx.create", data: [
            "id": id,
            "type": "income",
            "amount": amountCentavos,
            "category": cleanCategory,
            "date": date,
            "account": account.name,
            "account_id": account.id,
            "card_id": "",
            "note": cleanNote,
            "ignoreDuplicates": false,
        ])
        await commitChange()
    }

    func withdraw(from account: AccountRow, amountCentavos: Int, date: String, category: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCategory.isEmpty else { throw HatiAPIError(message: "Enter a category.") }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = HatiUUID.random()
        transactions.insert(
            TxRow(id: id, type: "expense", amount: amountCentavos, category: cleanCategory, date: date, account: account.name, note: cleanNote, card_id: "", account_id: account.id, deleted_at: nil),
            at: 0
        )
        enqueue(kind: "tx.create", data: [
            "id": id,
            "type": "expense",
            "amount": amountCentavos,
            "category": cleanCategory,
            "date": date,
            "account": account.name,
            "account_id": account.id,
            "card_id": "",
            "note": cleanNote,
            "ignoreDuplicates": false,
        ])
        await commitChange()
    }

    func addTransfer(from: AccountRow, to: AccountRow, amountCentavos: Int, date: String, note: String) async throws {
        guard from.id != to.id else { throw HatiAPIError(message: "Choose two different accounts.") }
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let id = HatiUUID.random()
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        transfers.insert(TransferRow(id: id, from_account_id: from.id, to_account_id: to.id, amount: amountCentavos, date: date, note: cleanNote, deleted_at: nil), at: 0)
        enqueue(kind: "transfer.create", data: ["id": id, "from": from.id, "to": to.id, "amount": amountCentavos, "date": date, "note": cleanNote])
        await commitChange()
    }

    func deleteTransfer(_ transfer: TransferRow) async {
        transfers.removeAll { $0.id == transfer.id }
        enqueue(kind: "transfer.delete", data: ["id": transfer.id])
        await commitChange()
    }

    // MARK: Cards

    func addCard(name: String, limit: Int) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter a card name.") }
        guard cleanName.count <= 80 else { throw HatiAPIError(message: "Keep the card name to 80 characters or fewer.") }
        guard limit > 0 else { throw HatiAPIError(message: "Enter a credit limit greater than zero.") }
        let id = HatiUUID.random()
        cards.append(CardRow(id: id, name: cleanName, credit_limit: limit, deleted_at: nil))
        enqueue(kind: "card.create", data: ["id": id, "name": cleanName, "credit_limit": limit])
        await commitChange()
    }

    func updateCard(_ card: CardRow, name: String, limit: Int) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw HatiAPIError(message: "Enter a card name.") }
        guard limit > 0 else { throw HatiAPIError(message: "Enter a credit limit greater than zero.") }
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            cards[index] = CardRow(id: card.id, name: cleanName, credit_limit: limit, deleted_at: nil)
        }
        enqueue(kind: "card.update", data: ["id": card.id, "name": cleanName, "credit_limit": limit])
        await commitChange()
    }

    func removeCard(_ card: CardRow) async {
        cards.removeAll { $0.id == card.id }
        enqueue(kind: "card.delete", data: ["id": card.id])
        await commitChange()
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

    private func planRow(from payload: [String: Any]) -> PlanRow? {
        guard JSONSerialization.isValidJSONObject(payload), let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return try? JSONDecoder().decode(PlanRow.self, from: data)
    }

    private func copyPlan(_ plan: PlanRow, nextDate: String? = nil, paused: Bool? = nil) -> PlanRow {
        PlanRow(
            id: plan.id,
            kind: plan.kind,
            name: plan.name,
            amount: plan.amount,
            category: plan.category,
            account_id: plan.account_id,
            card_id: plan.card_id,
            frequency: plan.frequency,
            day_one: plan.day_one,
            day_two: plan.day_two,
            weekday: plan.weekday,
            start_date: plan.start_date,
            end_date: plan.end_date,
            next_date: nextDate ?? plan.next_date,
            send_time: plan.send_time,
            auto_post: plan.auto_post,
            paused: paused ?? plan.paused,
            deleted_at: plan.deleted_at
        )
    }

    func addPlan(_ values: PlanValues) async throws {
        var payload = try planPayload(from: values, existing: nil)
        let id = HatiUUID.random()
        payload["id"] = id
        if let row = planRow(from: payload) {
            plans.append(row)
            plans.sort { $0.next_date < $1.next_date }
        }
        enqueue(kind: "plan.create", data: ["id": id, "payload": payload])
        await commitChange()
    }

    func updatePlan(_ plan: PlanRow, values: PlanValues) async throws {
        var payload = try planPayload(from: values, existing: plan)
        payload["id"] = plan.id
        payload["deleted_at"] = NSNull()
        if let row = planRow(from: payload), let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = row
            plans.sort { $0.next_date < $1.next_date }
        }
        enqueue(kind: "plan.update", data: ["id": plan.id, "changes": payload])
        await commitChange()
    }

    func skipPlan(_ plan: PlanRow) async {
        let schedule = PlanSchedule(plan: plan)
        let nextDate = HatiRecurrence.nextOnOrAfter(schedule, from: HatiDate.addDays(plan.next_date, 1))
        var changes: [String: Any] = ["next_date": nextDate ?? plan.next_date]
        if nextDate == nil { changes["paused"] = true }
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = copyPlan(plan, nextDate: nextDate ?? plan.next_date, paused: nextDate == nil ? true : plan.paused)
        }
        enqueue(kind: "plan.update", data: ["id": plan.id, "changes": changes])
        await commitChange()
    }

    func togglePlanPause(_ plan: PlanRow) async {
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = copyPlan(plan, paused: !plan.paused)
        }
        enqueue(kind: "plan.update", data: ["id": plan.id, "changes": ["paused": !plan.paused]])
        await commitChange()
    }

    func deletePlan(_ plan: PlanRow) async {
        plans.removeAll { $0.id == plan.id }
        enqueue(kind: "plan.update", data: ["id": plan.id, "changes": ["deleted_at": HatiDate.isoString(Date())]])
        await commitChange()
    }

    func payBill(_ plan: PlanRow, amountCentavos: Int, date: String, note: String) async throws {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let occurrence = plan.next_date
        let transactionId = HatiUUID.v5("bill:\(plan.id):\(occurrence)")
        let account = activeAccounts.first { $0.id == plan.account_id }
        let card = activeCards.first { $0.id == plan.card_id }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNote = cleanNote.isEmpty ? plan.name : cleanNote
        if !transactions.contains(where: { $0.id == transactionId }) {
            transactions.insert(
                TxRow(id: transactionId, type: "expense", amount: amountCentavos, category: plan.category, date: date, account: account?.name ?? "", note: finalNote, card_id: card?.id ?? "", account_id: account?.id, deleted_at: nil),
                at: 0
            )
            enqueue(kind: "tx.create", data: [
                "id": transactionId,
                "type": "expense",
                "amount": amountCentavos,
                "category": plan.category,
                "date": date,
                "account": account?.name ?? "",
                "account_id": account?.id ?? NSNull(),
                "card_id": card?.id ?? "",
                "note": finalNote,
                "ignoreDuplicates": true,
            ])
        }
        let schedule = PlanSchedule(plan: plan)
        let nextDate = HatiRecurrence.nextOnOrAfter(schedule, from: HatiDate.addDays(occurrence, 1))
        var changes: [String: Any] = ["next_date": nextDate ?? plan.next_date]
        if nextDate == nil { changes["paused"] = true }
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = copyPlan(plan, nextDate: nextDate ?? plan.next_date, paused: nextDate == nil ? true : plan.paused)
        }
        enqueue(kind: "plan.update", data: ["id": plan.id, "changes": changes])
        await commitChange()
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

    private func reminderOp(
        id: String,
        title: String,
        dueDate: String,
        paid: Bool,
        cardId: String,
        amount: Int,
        sendAt: String?,
        version: String,
        previousVersion: String?,
        deleted: Bool,
        statementDate: String?,
        primaryIds: [String]
    ) -> [String: Any] {
        [
            "id": id,
            "title": title,
            "due_date": dueDate,
            "paid": paid,
            "card_id": cardId,
            "amount": amount,
            "send_at": sendAt ?? NSNull(),
            "version": version,
            "previous_version": previousVersion ?? NSNull(),
            "deleted": deleted,
            "statement_closing_date": statementDate ?? NSNull(),
            "primary_ids": primaryIds,
            "supplementary_ids": [String](),
        ]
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
        let statementValue: String? = statement.isEmpty ? nil : statement
        reminders.append(ReminderRow(
            id: id,
            title: cleanTitle,
            due_date: dueDate,
            paid: false,
            card_id: cardId,
            amount: amount,
            send_at: sendAt,
            version: version,
            deleted_at: nil,
            statement_closing_date: statementValue,
            repeat_monthly: hasServerRepeatColumn ? repeatMonthly : nil
        ))
        reminders.sort { ($0.due_date ?? "") < ($1.due_date ?? "") }
        enqueue(kind: "reminder.save", data: reminderOp(
            id: id, title: cleanTitle, dueDate: dueDate, paid: false, cardId: cardId, amount: amount,
            sendAt: sendAt, version: version, previousVersion: nil, deleted: false,
            statementDate: statementValue, primaryIds: []
        ))
        setReminderRepeat(id: id, monthly: repeatMonthly, notifyTime: notifyTime)
        await commitChange()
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
        let statementValue: String? = statement.isEmpty ? nil : statement
        if let index = reminders.firstIndex(where: { $0.id == reminder.id }) {
            reminders[index] = ReminderRow(
                id: reminder.id,
                title: cleanTitle,
                due_date: dueDate,
                paid: reminder.paid,
                card_id: cardId,
                amount: amount,
                send_at: sendAt,
                version: newVersion,
                deleted_at: nil,
                statement_closing_date: statementValue,
                repeat_monthly: hasServerRepeatColumn ? repeatMonthly : reminder.repeat_monthly
            )
        }
        enqueue(kind: "reminder.save", data: reminderOp(
            id: reminder.id, title: cleanTitle, dueDate: dueDate, paid: reminder.paid, cardId: cardId, amount: amount,
            sendAt: sendAt, version: newVersion, previousVersion: previousVersion, deleted: false,
            statementDate: statementValue, primaryIds: []
        ))
        setReminderRepeat(id: reminder.id, monthly: repeatMonthly, notifyTime: notifyTime)
        await commitChange()
    }

    func toggleReminderPaid(_ reminder: ReminderRow, primaryIds: [String] = []) async throws {
        guard let previousVersion = reminder.version else { throw HatiAPIError(message: "This reminder changed. Pull to refresh and try again.") }
        let newPaid = !reminder.paid
        let cardId = reminder.card_id ?? ""
        let statement = reminder.statement_closing_date
        let dueDate = reminder.due_date ?? HatiDate.today()
        let amount = reminder.amount ?? 0
        let monthly = isMonthlyReminder(reminder)

        func replaceLocal(due: String, paid: Bool, sendAt: String?, version: String) {
            guard let index = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
            reminders[index] = ReminderRow(
                id: reminder.id,
                title: reminder.title,
                due_date: due,
                paid: paid,
                card_id: cardId,
                amount: amount,
                send_at: sendAt,
                version: version,
                deleted_at: nil,
                statement_closing_date: statement,
                repeat_monthly: reminder.repeat_monthly
            )
        }

        if newPaid && monthly {
            // Mark paid and immediately move the due date to next month (same day, clamped).
            // The reminder stays paid ("Undo payment") until the new month starts.
            let paidVersion = HatiUUID.random()
            let finalVersion = HatiUUID.random()
            let nextDue = HatiDate.addMonths(dueDate, 1)
            replaceLocal(due: nextDue, paid: true, sendAt: reminder.send_at, version: finalVersion)
            enqueue(kind: "reminder.save", data: reminderOp(
                id: reminder.id, title: reminder.title, dueDate: dueDate, paid: true, cardId: cardId, amount: amount,
                sendAt: reminder.send_at, version: paidVersion, previousVersion: previousVersion, deleted: false,
                statementDate: statement, primaryIds: primaryIds
            ))
            enqueue(kind: "reminder.save", data: reminderOp(
                id: reminder.id, title: reminder.title, dueDate: nextDue, paid: true, cardId: cardId, amount: amount,
                sendAt: reminder.send_at, version: finalVersion, previousVersion: paidVersion, deleted: false,
                statementDate: statement, primaryIds: []
            ))
            setPreviousDue(id: reminder.id, previous: dueDate)
            await commitChange()
            return
        }

        if !newPaid && monthly, let previousDue = reminderRepeats[reminder.id]?.previousDue {
            // Undo payment on a monthly reminder restores the original due date.
            let notifyTime = reminderRepeats[reminder.id]?.notifyTime ?? ""
            let restoredSendAt: String? = notifyTime.isEmpty
                ? reminder.send_at
                : HatiDate.manilaDateTime(date: previousDue, time: notifyTime).map { HatiDate.isoString($0) }
            let newVersion = HatiUUID.random()
            replaceLocal(due: previousDue, paid: false, sendAt: restoredSendAt, version: newVersion)
            enqueue(kind: "reminder.save", data: reminderOp(
                id: reminder.id, title: reminder.title, dueDate: previousDue, paid: false, cardId: cardId, amount: amount,
                sendAt: restoredSendAt, version: newVersion, previousVersion: previousVersion, deleted: false,
                statementDate: statement, primaryIds: []
            ))
            setPreviousDue(id: reminder.id, previous: nil)
            await commitChange()
            return
        }

        if newPaid && statement != nil && !cardId.isEmpty && statement! > HatiDate.today() {
            throw HatiAPIError(message: "The statement closing date cannot be in the future.")
        }
        let ids = newPaid ? primaryIds : []
        let newVersion = HatiUUID.random()
        replaceLocal(due: dueDate, paid: newPaid, sendAt: reminder.send_at, version: newVersion)
        enqueue(kind: "reminder.save", data: reminderOp(
            id: reminder.id, title: reminder.title, dueDate: dueDate, paid: newPaid, cardId: cardId, amount: amount,
            sendAt: reminder.send_at, version: newVersion, previousVersion: previousVersion, deleted: false,
            statementDate: statement, primaryIds: ids
        ))
        await commitChange()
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
        reminders.removeAll { $0.id == reminder.id }
        enqueue(kind: "reminder.save", data: reminderOp(
            id: reminder.id, title: reminder.title, dueDate: reminder.due_date ?? HatiDate.today(), paid: reminder.paid,
            cardId: reminder.card_id ?? "", amount: reminder.amount ?? 0, sendAt: reminder.send_at,
            version: HatiUUID.random(), previousVersion: reminder.version, deleted: true,
            statementDate: reminder.statement_closing_date, primaryIds: []
        ))
        clearReminderRepeat(id: reminder.id)
        // Drop any queued repeat-flag change for this reminder (the delete above removes the row).
        pendingOps.removeAll { $0.kind == "reminder.repeat" && $0.data["id"]?.stringValue == reminder.id }
        HatiStore.savePendingOps(pendingOps)
        await commitChange()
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

    // MARK: Expense breakdowns (Split)

    @discardableResult
    func addBreakdown(name: String, currency: String = "PHP") async throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter a name for this breakdown.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        guard let user = session?.userId else { throw HatiAPIError(message: "Sign in first.") }
        let id = HatiUUID.random()
        breakdowns.insert(BreakdownRow(
            id: id,
            user_id: user,
            name: clean,
            currency: currency,
            status: "active",
            created_at: HatiDate.isoString(Date()),
            updated_at: nil,
            deleted_at: nil
        ), at: 0)
        enqueue(kind: "split.breakdown.create", data: ["id": id, "name": clean, "currency": currency, "user_id": user])
        await commitChange()
        return id
    }

    func renameBreakdown(_ breakdown: BreakdownRow, name: String) async throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter a name for this breakdown.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        if let index = breakdowns.firstIndex(where: { $0.id == breakdown.id }) {
            breakdowns[index].name = clean
        }
        enqueue(kind: "split.breakdown.update", data: ["id": breakdown.id, "changes": ["name": clean]])
        await commitChange()
    }

    func setBreakdownArchived(_ breakdown: BreakdownRow, archived: Bool) async throws {
        let status = archived ? "archived" : "active"
        if let index = breakdowns.firstIndex(where: { $0.id == breakdown.id }) {
            breakdowns[index].status = status
        }
        enqueue(kind: "split.breakdown.update", data: ["id": breakdown.id, "changes": ["status": status]])
        await commitChange()
    }

    func deleteBreakdown(_ breakdown: BreakdownRow) async {
        breakdowns.removeAll { $0.id == breakdown.id }
        splitParticipants.removeAll { $0.breakdown_id == breakdown.id }
        breakdownExpenses.removeAll { $0.breakdown_id == breakdown.id }
        enqueue(kind: "split.breakdown.update", data: ["id": breakdown.id, "changes": ["deleted_at": HatiDate.isoString(Date())]])
        await commitChange()
    }

    @discardableResult
    func addSplitParticipant(to breakdown: BreakdownRow, name: String) async throws -> String {
        guard !breakdown.isArchived else { throw HatiAPIError(message: "Reopen this breakdown before adding people.") }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter a name.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        if splitParticipants(for: breakdown.id).contains(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame }) {
            throw HatiAPIError(message: "\(clean) is already in this breakdown.")
        }
        guard let user = session?.userId else { throw HatiAPIError(message: "Sign in first.") }
        let id = HatiUUID.random()
        splitParticipants.append(ParticipantRow(
            id: id,
            breakdown_id: breakdown.id,
            user_id: user,
            name: clean,
            created_at: HatiDate.isoString(Date()),
            deleted_at: nil
        ))
        enqueue(kind: "split.participant.create", data: [
            "id": id, "breakdown_id": breakdown.id, "name": clean, "user_id": user,
        ])
        await commitChange()
        return id
    }

    func renameSplitParticipant(_ participant: ParticipantRow, name: String) async throws {
        guard !(breakdowns.first { $0.id == participant.breakdown_id }?.isArchived ?? false) else {
            throw HatiAPIError(message: "Reopen this breakdown before editing people.")
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter a name.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        if splitParticipants(for: participant.breakdown_id).contains(where: { $0.id != participant.id && $0.name.caseInsensitiveCompare(clean) == .orderedSame }) {
            throw HatiAPIError(message: "\(clean) is already in this breakdown.")
        }
        if let index = splitParticipants.firstIndex(where: { $0.id == participant.id }) {
            splitParticipants[index].name = clean
        }
        enqueue(kind: "split.participant.update", data: ["id": participant.id, "changes": ["name": clean]])
        await commitChange()
    }

    func removeSplitParticipant(_ participant: ParticipantRow, in breakdown: BreakdownRow) async throws {
        guard !breakdown.isArchived else { throw HatiAPIError(message: "Reopen this breakdown before removing people.") }
        let used = splitExpenses(for: breakdown.id).contains {
            $0.payer_id == participant.id || $0.participant_ids.contains(participant.id)
        }
        guard !used else {
            throw HatiAPIError(message: "\(participant.name) is on existing expenses. Reassign or delete those first.")
        }
        splitParticipants.removeAll { $0.id == participant.id }
        enqueue(kind: "split.participant.update", data: ["id": participant.id, "changes": ["deleted_at": HatiDate.isoString(Date())]])
        await commitChange()
    }

    private func validatedSplitExpense(
        _ breakdown: BreakdownRow,
        name: String,
        amountCentavos: Int,
        payerId: String,
        participantIds: [String],
        date: String,
        allowArchived: Bool = false
    ) throws -> (name: String, ids: [String]) {
        if !allowArchived && breakdown.isArchived {
            throw HatiAPIError(message: "Reopen this breakdown before adding expenses.")
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter an expense name.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        let people = splitParticipants(for: breakdown.id)
        guard people.contains(where: { $0.id == payerId }) else { throw HatiAPIError(message: "Choose who paid.") }
        let ids = Array(Set(participantIds)).sorted()
        guard !ids.isEmpty else { throw HatiAPIError(message: "Choose at least one person to split with.") }
        guard ids.allSatisfy({ id in people.contains { $0.id == id } }) else {
            throw HatiAPIError(message: "One of the selected people is no longer in this breakdown.")
        }
        guard HatiDate.date(from: date) != nil else { throw HatiAPIError(message: "Choose a date.") }
        return (clean, ids)
    }

    func addBreakdownExpense(
        to breakdown: BreakdownRow,
        name: String,
        amountCentavos: Int,
        payerId: String,
        participantIds: [String],
        date: String
    ) async throws {
        let validated = try validatedSplitExpense(breakdown, name: name, amountCentavos: amountCentavos, payerId: payerId, participantIds: participantIds, date: date)
        guard let user = session?.userId else { throw HatiAPIError(message: "Sign in first.") }
        let id = HatiUUID.random()
        breakdownExpenses.insert(BreakdownExpenseRow(
            id: id,
            breakdown_id: breakdown.id,
            user_id: user,
            name: validated.name,
            amount: amountCentavos,
            payer_id: payerId,
            participant_ids: validated.ids,
            expense_date: date,
            created_at: HatiDate.isoString(Date()),
            updated_at: nil,
            deleted_at: nil
        ), at: 0)
        enqueue(kind: "split.expense.create", data: [
            "id": id,
            "breakdown_id": breakdown.id,
            "user_id": user,
            "name": validated.name,
            "amount": amountCentavos,
            "payer_id": payerId,
            "participant_ids": validated.ids,
            "expense_date": date,
        ])
        await commitChange()
    }

    func updateBreakdownExpense(
        _ expense: BreakdownExpenseRow,
        in breakdown: BreakdownRow,
        name: String,
        amountCentavos: Int,
        payerId: String,
        participantIds: [String],
        date: String
    ) async throws {
        let validated = try validatedSplitExpense(breakdown, name: name, amountCentavos: amountCentavos, payerId: payerId, participantIds: participantIds, date: date, allowArchived: true)
        var changes: [String: Any] = [
            "name": validated.name,
            "amount": amountCentavos,
            "payer_id": payerId,
            "participant_ids": validated.ids,
            "expense_date": date,
        ]
        if let index = breakdownExpenses.firstIndex(where: { $0.id == expense.id }) {
            changes["updated_at"] = HatiDate.isoString(Date())
            breakdownExpenses[index].name = validated.name
            breakdownExpenses[index].amount = amountCentavos
            breakdownExpenses[index].payer_id = payerId
            breakdownExpenses[index].participant_ids = validated.ids
            breakdownExpenses[index].expense_date = date
        }
        enqueue(kind: "split.expense.update", data: ["id": expense.id, "changes": changes])
        await commitChange()
    }

    func deleteBreakdownExpense(_ expense: BreakdownExpenseRow, in breakdown: BreakdownRow) async {
        breakdownExpenses.removeAll { $0.id == expense.id }
        enqueue(kind: "split.expense.update", data: ["id": expense.id, "changes": ["deleted_at": HatiDate.isoString(Date())]])
        await commitChange()
    }

    // MARK: Card installments

    func installments(for cardId: String) -> [InstallmentRow] {
        installments
            .filter { $0.card_id == cardId && $0.deleted_at == nil }
            .sorted { ($0.created_at ?? "") > ($1.created_at ?? "") }
    }

    var activeInstallments: [InstallmentRow] {
        installments.filter { $0.deleted_at == nil }.sorted { ($0.created_at ?? "") > ($1.created_at ?? "") }
    }

    func installmentPaidCount(_ plan: InstallmentRow) -> Int {
        InstallmentMath.paidCount(plan: plan, transactions: transactions)
    }

    func installmentNextPeriod(_ plan: InstallmentRow) -> InstallmentPeriod? {
        InstallmentMath.nextPeriod(plan: plan, transactions: transactions)
    }

    func installmentRemaining(_ plan: InstallmentRow) -> Int {
        InstallmentMath.remainingPrincipal(plan: plan, transactions: transactions)
    }

    func installmentIsCompleted(_ plan: InstallmentRow) -> Bool {
        InstallmentMath.isCompleted(plan: plan, transactions: transactions)
    }

    func installmentMonthly(_ plan: InstallmentRow) -> Int {
        InstallmentMath.periods(plan).first?.total ?? 0
    }

    private func saveInstallmentCache() {
        guard let current = session, !isDemo else { return }
        HatiStore.saveInstallmentCache(HatiInstallmentCache(userId: current.userId, installments: installments))
    }

    private func applyInstallments(_ rows: [InstallmentRow]) {
        installments = rows
        saveInstallmentCache()
    }

    @discardableResult
    func addInstallment(
        card: CardRow,
        name: String,
        principalCentavos: Int,
        months: Int,
        totalInterestCentavos: Int,
        firstDueDate: String,
        account: AccountRow,
        autoPost: Bool
    ) async throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter an installment name.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        guard principalCentavos > 0 else { throw HatiAPIError(message: "Enter a purchase amount greater than zero.") }
        guard (1...120).contains(months) else { throw HatiAPIError(message: "Choose 1 to 120 months.") }
        guard totalInterestCentavos >= 0 else { throw HatiAPIError(message: "Interest cannot be negative.") }
        guard HatiDate.date(from: firstDueDate) != nil else { throw HatiAPIError(message: "Choose the first due date.") }
        guard let user = session?.userId else { throw HatiAPIError(message: "Sign in first.") }
        let planId = HatiUUID.random()
        let purchaseId = HatiUUID.random()
        let today = HatiDate.today()
        let plan = InstallmentRow(
            id: planId,
            user_id: user,
            card_id: card.id,
            account_id: account.id,
            name: clean,
            principal: principalCentavos,
            months: months,
            total_interest: totalInterestCentavos,
            first_due_date: firstDueDate,
            auto_post: autoPost,
            created_at: HatiDate.isoString(Date()),
            updated_at: nil,
            deleted_at: nil
        )
        installments.insert(plan, at: 0)
        // The purchase itself is a card expense: it counts as spending and uses up credit limit.
        transactions.insert(TxRow(
            id: purchaseId,
            type: "expense",
            amount: principalCentavos,
            category: "Installments",
            date: today,
            account: "",
            note: clean,
            card_id: card.id,
            account_id: nil,
            deleted_at: nil,
            installment_id: planId
        ), at: 0)
        enqueue(kind: "installment.create", data: [
            "id": planId,
            "user_id": user,
            "card_id": card.id,
            "account_id": account.id,
            "name": clean,
            "principal": principalCentavos,
            "months": months,
            "total_interest": totalInterestCentavos,
            "first_due_date": firstDueDate,
            "auto_post": autoPost,
        ])
        enqueue(kind: "tx.create", data: [
            "id": purchaseId,
            "type": "expense",
            "amount": principalCentavos,
            "category": "Installments",
            "date": today,
            "account": "",
            "account_id": NSNull(),
            "card_id": card.id,
            "note": clean,
            "ignoreDuplicates": false,
            "installment_id": planId,
        ])
        await commitChange()
        return planId
    }

    func updateInstallment(_ plan: InstallmentRow, name: String, account: AccountRow, autoPost: Bool) async throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw HatiAPIError(message: "Enter an installment name.") }
        guard clean.count <= 80 else { throw HatiAPIError(message: "Keep the name to 80 characters or fewer.") }
        if let index = installments.firstIndex(where: { $0.id == plan.id }) {
            installments[index].name = clean
            installments[index].account_id = account.id
            installments[index].auto_post = autoPost
        }
        enqueue(kind: "installment.update", data: ["id": plan.id, "changes": [
            "name": clean,
            "account_id": account.id,
            "auto_post": autoPost,
        ]])
        await commitChange()
    }

    /// Adds the two rows for one paid period to the local ledger and the sync queue:
    /// a card repayment (funding account → card) and, when interest applies, an interest card
    /// expense. Deterministic ids keep this idempotent across devices.
    private func appendInstallmentPayment(plan: InstallmentRow, period: InstallmentPeriod, account: AccountRow, date: String) {
        let label = "Installment: \(plan.name) \(period.index + 1)/\(plan.months)"
        let payId = InstallmentMath.paymentId(planId: plan.id, period: period.index)
        if !transactions.contains(where: { $0.id == payId && $0.deleted_at == nil }) {
            transactions.insert(TxRow(
                id: payId,
                type: "card_payment",
                amount: period.total,
                category: "Card payment",
                date: date,
                account: account.name,
                note: label,
                card_id: plan.card_id,
                account_id: account.id,
                deleted_at: nil,
                installment_id: plan.id
            ), at: 0)
            enqueue(kind: "tx.create", data: [
                "id": payId,
                "type": "card_payment",
                "amount": period.total,
                "category": "Card payment",
                "date": date,
                "account": account.name,
                "account_id": account.id,
                "card_id": plan.card_id,
                "note": label,
                "ignoreDuplicates": true,
                "installment_id": plan.id,
            ])
        }
        if period.interest > 0 {
            let interestId = InstallmentMath.interestId(planId: plan.id, period: period.index)
            if !transactions.contains(where: { $0.id == interestId && $0.deleted_at == nil }) {
                transactions.insert(TxRow(
                    id: interestId,
                    type: "expense",
                    amount: period.interest,
                    category: "Installment interest",
                    date: date,
                    account: "",
                    note: label,
                    card_id: plan.card_id,
                    account_id: nil,
                    deleted_at: nil,
                    installment_id: plan.id
                ), at: 0)
                enqueue(kind: "tx.create", data: [
                    "id": interestId,
                    "type": "expense",
                    "amount": period.interest,
                    "category": "Installment interest",
                    "date": date,
                    "account": "",
                    "account_id": NSNull(),
                    "card_id": plan.card_id,
                    "note": label,
                    "ignoreDuplicates": true,
                    "installment_id": plan.id,
                ])
            }
        }
    }

    func payInstallment(_ plan: InstallmentRow, period: InstallmentPeriod? = nil, account: AccountRow? = nil) async throws {
        guard plan.deleted_at == nil else { throw HatiAPIError(message: "This installment was cancelled.") }
        guard let target = period ?? installmentNextPeriod(plan) else {
            throw HatiAPIError(message: "All installments are already paid.")
        }
        guard !InstallmentMath.isPaid(plan: plan, period: target, transactions: transactions) else {
            throw HatiAPIError(message: "That installment is already paid.")
        }
        let fundId = account?.id ?? plan.account_id
        guard let fund = activeAccounts.first(where: { $0.id == fundId }) ?? account else {
            throw HatiAPIError(message: "Choose a funding account for this installment.")
        }
        if fund.id != plan.account_id {
            if let index = installments.firstIndex(where: { $0.id == plan.id }) {
                installments[index].account_id = fund.id
            }
            enqueue(kind: "installment.update", data: ["id": plan.id, "changes": ["account_id": fund.id]])
        }
        appendInstallmentPayment(plan: plan, period: target, account: fund, date: HatiDate.today())
        await commitChange()
    }

    /// Repay a card from the Repay card sheet. With no plan this is a plain repayment.
    /// With a plan chosen, the amount covers that plan's next unpaid period(s) oldest-first
    /// using the deterministic installment payment rows (and interest rows); any leftover
    /// after the covered periods is recorded as a plain card repayment row.
    @discardableResult
    func repayCard(
        card: CardRow,
        plan: InstallmentRow?,
        amountCentavos: Int,
        account: AccountRow,
        date: String,
        note: String
    ) async throws -> (periodsPaid: Int, remainder: Int) {
        guard amountCentavos > 0 else { throw HatiAPIError(message: "Enter an amount greater than zero.") }
        guard HatiDate.date(from: date) != nil else { throw HatiAPIError(message: "Choose a date.") }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanNote.count <= 250 else { throw HatiAPIError(message: "Keep the note to 250 characters or fewer.") }
        guard let plan else {
            try await addCardRepayment(card: card, amountCentavos: amountCentavos, account: account, date: date, note: cleanNote)
            return (0, 0)
        }
        guard plan.deleted_at == nil else { throw HatiAPIError(message: "This installment was cancelled.") }
        guard plan.card_id == card.id else { throw HatiAPIError(message: "That installment belongs to a different card.") }
        let unpaid = InstallmentMath.periods(plan).filter { !InstallmentMath.isPaid(plan: plan, period: $0, transactions: transactions) }
        guard let first = unpaid.first else { throw HatiAPIError(message: "All installments on this plan are already paid.") }
        guard amountCentavos >= first.total else {
            throw HatiAPIError(message: "Enter at least \(HatiFormat.money(first.total)) to pay installment \(first.index + 1) of \(plan.months).")
        }
        if plan.account_id != account.id {
            if let index = installments.firstIndex(where: { $0.id == plan.id }) {
                installments[index].account_id = account.id
            }
            enqueue(kind: "installment.update", data: ["id": plan.id, "changes": ["account_id": account.id]])
        }
        var remaining = amountCentavos
        var paid = 0
        for period in unpaid {
            guard remaining >= period.total else { break }
            appendInstallmentPayment(plan: plan, period: period, account: account, date: date)
            remaining -= period.total
            paid += 1
        }
        if remaining > 0 {
            let id = HatiUUID.random()
            let remainderNote = cleanNote.isEmpty ? "Remainder of installment payment" : cleanNote
            transactions.insert(TxRow(
                id: id,
                type: "card_payment",
                amount: remaining,
                category: "Card payment",
                date: date,
                account: account.name,
                note: remainderNote,
                card_id: card.id,
                account_id: account.id,
                deleted_at: nil
            ), at: 0)
            enqueue(kind: "tx.create", data: [
                "id": id,
                "type": "card_payment",
                "amount": remaining,
                "category": "Card payment",
                "date": date,
                "account": account.name,
                "account_id": account.id,
                "card_id": card.id,
                "note": remainderNote,
                "ignoreDuplicates": false,
            ])
        }
        await commitChange()
        return (paid, remaining)
    }

    func cancelInstallment(_ plan: InstallmentRow) async {
        installments.removeAll { $0.id == plan.id }
        enqueue(kind: "installment.update", data: ["id": plan.id, "changes": ["deleted_at": HatiDate.isoString(Date())]])
        await commitChange()
    }

    /// Auto-post due monthly payments for plans with auto_post on (like auto-posted salary).
    private func postDueInstallmentsIfNeeded() -> Bool {
        let today = HatiDate.today()
        var posted = false
        for plan in installments where plan.deleted_at == nil && plan.auto_post {
            guard let account = activeAccounts.first(where: { $0.id == plan.account_id }) else { continue }
            while let period = InstallmentMath.nextPeriod(plan: plan, transactions: transactions), period.dueDate <= today {
                appendInstallmentPayment(plan: plan, period: period, account: account, date: period.dueDate)
                posted = true
            }
        }
        return posted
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
            if isConnectivityError(urlError) {
                return "You're offline. Changes are saved on this phone and will sync when you're back online."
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
