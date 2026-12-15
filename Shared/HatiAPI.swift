import Foundation

struct HatiAPIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Database rows (PostgREST)

struct TxRow: Decodable, Identifiable, Equatable {
    let id: String
    let type: String
    let amount: Int
    let category: String
    let date: String
    let account: String?
    let note: String?
    let card_id: String?
    let account_id: String?
    let deleted_at: String?
}

struct AccountRow: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let opening_balance: Int
    let target_amount: Int?
    let deleted_at: String?
}

struct TransferRow: Decodable, Identifiable, Equatable {
    let id: String
    let from_account_id: String
    let to_account_id: String
    let amount: Int
    let date: String
    let note: String?
    let deleted_at: String?
}

struct CardRow: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let credit_limit: Int
    let deleted_at: String?
}

struct ReminderRow: Decodable, Identifiable, Equatable {
    let id: String
    let title: String
    let due_date: String?
    let paid: Bool
    let card_id: String?
    let amount: Int?
    let deleted_at: String?
    let statement_closing_date: String?
}

struct AllocationRow: Decodable, Equatable {
    let reminder_id: String
    let transaction_id: String
    let amount: Int
}

struct HatiData {
    let transactions: [TxRow]
    let accounts: [AccountRow]
    let transfers: [TransferRow]
    let cards: [CardRow]
    let reminders: [ReminderRow]
    let allocations: [AllocationRow]
}

// MARK: - API

struct HatiAPI {
    let baseURL = URL(string: HatiConfig.supabaseURL)!
    let key = HatiConfig.publishableKey

    private struct AuthUser: Decodable {
        let id: String
        let email: String?
    }

    private struct AuthResponse: Decodable {
        let access_token: String?
        let refresh_token: String?
        let expires_in: Double?
        let user: AuthUser?
    }

    // MARK: Low-level request

    private func send(
        path: String,
        query: String = "",
        method: String = "GET",
        body: Data? = nil,
        bearer: String? = nil,
        extraHeaders: [String: String] = [:],
        timeout: TimeInterval = 30
    ) async throws -> (Data, HTTPURLResponse) {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.split(separator: "&").map { pair -> URLQueryItem in
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                return URLQueryItem(name: parts.first ?? "", value: parts.count > 1 ? parts[1] : "")
            }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + (bearer ?? key), forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HatiAPIError(message: "No response from server.")
        }
        return (data, http)
    }

    private func errorMessage(from data: Data, fallback: String) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["msg", "error_description", "message", "error"] {
                if let text = json[key] as? String, !text.isEmpty { return text }
            }
        }
        return fallback
    }

    // MARK: Auth

    private func decodeSession(_ data: Data, fallbackEmail: String) throws -> HatiSession {
        guard let decoded = try? JSONDecoder().decode(AuthResponse.self, from: data),
              let access = decoded.access_token,
              let refresh = decoded.refresh_token,
              let user = decoded.user else {
            throw HatiAPIError(message: "Unexpected auth response.")
        }
        let lifetime = decoded.expires_in ?? 3600
        return HatiSession(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(lifetime),
            userId: user.id,
            email: user.email ?? fallbackEmail
        )
    }

    func signIn(email: String, password: String) async throws -> HatiSession {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let (data, http) = try await send(path: "auth/v1/token", query: "grant_type=password", method: "POST", body: body)
        guard http.statusCode == 200 else {
            let message = errorMessage(from: data, fallback: "Sign in failed.")
            let friendly = message.lowercased().contains("invalid") ? "Incorrect email or password." : message
            throw HatiAPIError(message: friendly)
        }
        return try decodeSession(data, fallbackEmail: email)
    }

    func signUp(email: String, password: String) async throws -> (session: HatiSession?, message: String) {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let (data, http) = try await send(path: "auth/v1/signup", method: "POST", body: body)
        guard (200...299).contains(http.statusCode) else {
            throw HatiAPIError(message: errorMessage(from: data, fallback: "Could not create account."))
        }
        if let session = try? decodeSession(data, fallbackEmail: email) {
            return (session, "")
        }
        return (nil, "Check your email to confirm your account, then sign in.")
    }

    func refresh(_ session: HatiSession) async throws -> HatiSession {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": session.refreshToken])
        let (data, http) = try await send(path: "auth/v1/token", query: "grant_type=refresh_token", method: "POST", body: body)
        guard http.statusCode == 200 else {
            throw HatiAPIError(message: "Your session expired. Sign in again.")
        }
        var fresh = try decodeSession(data, fallbackEmail: session.email)
        if fresh.email.isEmpty { fresh.email = session.email }
        return fresh
    }

    func validSession(_ session: HatiSession) async throws -> HatiSession {
        if session.expiresAt > Date().addingTimeInterval(120) { return session }
        return try await refresh(session)
    }

    func signOut(_ session: HatiSession) async {
        let _ = try? await send(path: "auth/v1/logout", method: "POST", bearer: session.accessToken)
    }

    // MARK: Data

    private func getRows<T: Decodable>(_ path: String, query: String, token: String) async throws -> [T] {
        let (data, http) = try await send(path: path, query: query, bearer: token)
        guard (200...299).contains(http.statusCode) else {
            throw HatiAPIError(message: errorMessage(from: data, fallback: "Could not load your data."))
        }
        do {
            return try JSONDecoder().decode([T].self, from: data)
        } catch {
            throw HatiAPIError(message: "Could not read server data.")
        }
    }

    func loadAll(session: HatiSession) async throws -> (HatiData, HatiSession) {
        let active = try await validSession(session)
        let token = active.accessToken

        async let transactions: [TxRow] = getRows(
            "rest/v1/transactions",
            query: "select=id,type,amount,category,date,account,note,card_id,account_id,deleted_at&deleted_at=is.null&order=date.desc,created_at.desc&limit=2000",
            token: token
        )
        async let accounts: [AccountRow] = getRows(
            "rest/v1/accounts",
            query: "select=id,name,type,opening_balance,target_amount,deleted_at&deleted_at=is.null&order=name.asc&limit=500",
            token: token
        )
        async let transfers: [TransferRow] = getRows(
            "rest/v1/transfers",
            query: "select=id,from_account_id,to_account_id,amount,date,note,deleted_at&deleted_at=is.null&order=date.desc&limit=2000",
            token: token
        )
        async let cards: [CardRow] = getRows(
            "rest/v1/cards",
            query: "select=id,name,credit_limit,deleted_at&deleted_at=is.null&order=name.asc&limit=200",
            token: token
        )
        async let reminders: [ReminderRow] = getRows(
            "rest/v1/payment_reminders",
            query: "select=id,title,due_date,paid,card_id,amount,deleted_at,statement_closing_date&deleted_at=is.null&order=due_date.asc&limit=500",
            token: token
        )
        async let allocations: [AllocationRow] = getRows(
            "rest/v1/primary_statement_allocations",
            query: "select=reminder_id,transaction_id,amount&limit=2000",
            token: token
        )

        let data = HatiData(
            transactions: try await transactions,
            accounts: (try? await accounts) ?? [],
            transfers: (try? await transfers) ?? [],
            cards: (try? await cards) ?? [],
            reminders: (try? await reminders) ?? [],
            allocations: (try? await allocations) ?? []
        )
        return (data, active)
    }

    // MARK: Writes

    func addTransaction(
        session: HatiSession,
        type: String,
        amountCentavos: Int,
        category: String,
        date: String,
        accountName: String,
        accountId: String?,
        cardId: String,
        note: String
    ) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload: [String: Any] = [
            "id": UUID().uuidString.lowercased(),
            "type": type,
            "amount": amountCentavos,
            "category": category,
            "date": date,
            "account": accountName,
            "note": note,
            "card_id": cardId,
        ]
        payload["account_id"] = accountId ?? NSNull()
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await send(
            path: "rest/v1/transactions",
            method: "POST",
            body: body,
            bearer: active.accessToken,
            extraHeaders: ["Prefer": "return=minimal"]
        )
        guard (200...299).contains(http.statusCode) else {
            throw HatiAPIError(message: errorMessage(from: data, fallback: "Could not save the transaction."))
        }
        return active
    }

    func deleteTransaction(session: HatiSession, id: String) async throws -> HatiSession {
        let active = try await validSession(session)
        let stamp = ISO8601DateFormatter().string(from: Date())
        let body = try JSONSerialization.data(withJSONObject: ["deleted_at": stamp])
        let (data, http) = try await send(
            path: "rest/v1/transactions",
            query: "id=eq.\(id)",
            method: "PATCH",
            body: body,
            bearer: active.accessToken,
            extraHeaders: ["Prefer": "return=minimal"]
        )
        guard (200...299).contains(http.statusCode) else {
            throw HatiAPIError(message: errorMessage(from: data, fallback: "Could not delete the transaction."))
        }
        return active
    }
}

// MARK: - Snapshot builder

enum HatiBuilder {
    static func snapshot(from data: HatiData, now: Date = Date()) -> HatiSnapshot {
        let month = HatiFormat.monthKey(now)
        let live = data.transactions.filter { $0.deleted_at == nil }
        let monthTx = live.filter { $0.date.hasPrefix(month) }

        let income = monthTx.filter { $0.type == "income" }.reduce(0) { $0 + $1.amount }
        let expenses = monthTx.filter { $0.type == "expense" }.reduce(0) { $0 + $1.amount }
        let net = income - expenses
        let savingsRate = income > 0 ? Int((Double(net) / Double(income) * 100).rounded()) : 0

        let transfers = data.transfers.filter { $0.deleted_at == nil }
        let accounts = data.accounts.filter { $0.deleted_at == nil }.map { account -> AccountSnapshot in
            var balance = account.opening_balance
            for tx in live where tx.account_id == account.id && (tx.card_id ?? "").isEmpty {
                if tx.type == "income" { balance += tx.amount }
                else if tx.type == "expense" { balance -= tx.amount }
            }
            for transfer in transfers {
                if transfer.from_account_id == account.id { balance -= transfer.amount }
                if transfer.to_account_id == account.id { balance += transfer.amount }
            }
            return AccountSnapshot(id: account.id, name: account.name, type: account.type, balance: balance, target: account.target_amount)
        }
        let accountsTotal = accounts.reduce(0) { $0 + $1.balance }

        let reminders = data.reminders.filter { $0.deleted_at == nil }
        let cards = data.cards.filter { $0.deleted_at == nil }.map { card -> CardSnapshot in
            let spent = live
                .filter { $0.card_id == card.id && $0.type == "expense" }
                .reduce(0) { $0 + $1.amount }
            var paid = 0
            for reminder in reminders where reminder.card_id == card.id && reminder.paid {
                if reminder.statement_closing_date == nil {
                    paid += reminder.amount ?? 0
                } else {
                    paid += data.allocations.filter { $0.reminder_id == reminder.id }.reduce(0) { $0 + $1.amount }
                }
            }
            return CardSnapshot(id: card.id, name: card.name, available: card.credit_limit - spent + paid, limit: card.credit_limit)
        }

        var groups: [String: (name: String, amount: Int)] = [:]
        for tx in monthTx where tx.type == "expense" {
            let trimmed = tx.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? "Uncategorized" : trimmed
            let key = name.lowercased()
            let existing = groups[key]
            groups[key] = (existing?.name ?? name, (existing?.amount ?? 0) + tx.amount)
        }
        let categories = groups
            .map { CategorySnapshot(name: $0.value.name, amount: $0.value.amount) }
            .sorted { $0.amount > $1.amount }
        let top = Array(categories.prefix(5))

        let sortedRecent = live.sorted { left, right in
            left.date == right.date ? left.id > right.id : left.date > right.date
        }
        let recent = sortedRecent.prefix(6).map { tx in
            TxSnapshot(
                id: tx.id,
                type: tx.type,
                amount: tx.amount,
                category: tx.category,
                date: tx.date,
                account: tx.account ?? "",
                note: tx.note ?? "",
                cardId: tx.card_id ?? ""
            )
        }

        return HatiSnapshot(
            generatedAt: now,
            month: month,
            monthTitle: HatiFormat.monthTitle(month),
            income: income,
            expenses: expenses,
            net: net,
            savingsRate: savingsRate,
            accountsTotal: accountsTotal,
            accounts: accounts,
            cards: cards,
            topCategories: top,
            recent: Array(recent),
            txCount: live.count
        )
    }
}

extension HatiSnapshot {
    static let preview = HatiSnapshot(
        generatedAt: Date(),
        month: "2026-12",
        monthTitle: "December 2026",
        income: 8450000,
        expenses: 4321550,
        net: 4128450,
        savingsRate: 49,
        accountsTotal: 15230000,
        accounts: [
            AccountSnapshot(id: "1", name: "Maya", type: "ewallet", balance: 5230000, target: nil),
            AccountSnapshot(id: "2", name: "Emergency fund", type: "savings", balance: 10000000, target: 20000000),
        ],
        cards: [CardSnapshot(id: "c1", name: "Rewards Visa", available: 4215050, limit: 8000000)],
        topCategories: [
            CategorySnapshot(name: "Groceries", amount: 1650000),
            CategorySnapshot(name: "Dining", amount: 1120000),
            CategorySnapshot(name: "Transport", amount: 821550),
        ],
        recent: [
            TxSnapshot(id: "t1", type: "expense", amount: 38500, category: "Dining", date: "2026-12-14", account: "", note: "Lunch", cardId: "c1"),
            TxSnapshot(id: "t2", type: "income", amount: 4200000, category: "Salary", date: "2026-12-15", account: "Maya", note: "Cutoff", cardId: ""),
        ],
        txCount: 128
    )
}
