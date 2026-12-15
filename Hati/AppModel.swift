import Foundation
import SwiftUI
import WidgetKit

enum PaymentChoice: Hashable {
    case none
    case account(id: String, name: String)
    case card(id: String, name: String)
}

@MainActor
final class AppModel: ObservableObject {
    @Published var session: HatiSession?
    @Published var snapshot: HatiSnapshot?
    @Published var transactions: [TxRow] = []
    @Published var accounts: [AccountRow] = []
    @Published var cards: [CardRow] = []
    @Published var isLoading = false
    @Published var authBusy = false
    @Published var error: String?
    @Published var info: String?
    @Published var didLoad = false
    @Published var isDemo = false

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
    }

    #if DEBUG
    private func seedDemo() {
        isDemo = true
        didLoad = true
        snapshot = .preview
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
    }
    #endif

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
            self.error = friendly(error)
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
            self.error = friendly(error)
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
        cards = []
        didLoad = false
        error = nil
        info = nil
        HatiStore.clearSession()
        HatiStore.clearSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Data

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
            let (data, active) = try await api.loadAll(session: current)
            session = active
            HatiStore.save(session: active)
            transactions = data.transactions
            accounts = data.accounts.filter { $0.deleted_at == nil }
            cards = data.cards.filter { $0.deleted_at == nil }
            let fresh = HatiBuilder.snapshot(from: data)
            snapshot = fresh
            HatiStore.save(fresh)
            didLoad = true
            error = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch let apiError as HatiAPIError where apiError.message.lowercased().contains("sign in again") {
            session = nil
            HatiStore.clearSession()
            self.error = apiError.message
        } catch {
            self.error = friendly(error)
        }
    }

    func addTransaction(
        type: String,
        amountCentavos: Int,
        category: String,
        date: String,
        payment: PaymentChoice,
        note: String
    ) async throws {
        guard let current = latestSession() else { throw HatiAPIError(message: "Sign in first.") }
        var accountName = ""
        var accountId: String?
        var cardId = ""
        switch payment {
        case .none:
            break
        case .account(let id, let name):
            accountName = name
            accountId = id
        case .card(let id, _):
            cardId = id
        }
        let active = try await api.addTransaction(
            session: current,
            type: type,
            amountCentavos: amountCentavos,
            category: category,
            date: date,
            accountName: accountName,
            accountId: accountId,
            cardId: cardId,
            note: note
        )
        session = active
        HatiStore.save(session: active)
        await refresh()
    }

    func deleteTransaction(_ tx: TxRow) async {
        guard let current = latestSession() else { return }
        do {
            let active = try await api.deleteTransaction(session: current, id: tx.id)
            session = active
            HatiStore.save(session: active)
            await refresh()
        } catch {
            self.error = friendly(error)
        }
    }

    // MARK: Helpers

    private func friendly(_ error: Error) -> String {
        if let apiError = error as? HatiAPIError { return apiError.message }
        let text = error.localizedDescription
        if text.lowercased().contains("offline") || text.lowercased().contains("internet") || text.lowercased().contains("network") {
            return "You appear to be offline. Check your connection and try again."
        }
        return text
    }
}
