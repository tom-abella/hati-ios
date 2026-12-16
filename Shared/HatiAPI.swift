import Foundation

struct HatiAPIError: LocalizedError {
    let message: String
    var status: Int? = nil
    var errorDescription: String? { message }
}

// MARK: - Database rows (PostgREST)

struct TxRow: Codable, Identifiable, Equatable {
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
    var installment_id: String? = nil
}

struct AccountRow: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let opening_balance: Int
    let target_amount: Int?
    let deleted_at: String?
}

struct TransferRow: Codable, Identifiable, Equatable {
    let id: String
    let from_account_id: String
    let to_account_id: String
    let amount: Int
    let date: String
    let note: String?
    let deleted_at: String?
}

struct CardRow: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let credit_limit: Int
    let deleted_at: String?
}

struct ReminderRow: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let due_date: String?
    let paid: Bool
    let card_id: String?
    let amount: Int?
    let send_at: String?
    let version: String?
    let deleted_at: String?
    let statement_closing_date: String?
    let repeat_monthly: Bool?
}

struct AllocationRow: Codable, Equatable {
    let reminder_id: String
    let transaction_id: String
    let amount: Int
}

struct PlanRow: Codable, Identifiable, Equatable {
    let id: String
    let kind: String
    let name: String
    let amount: Int
    let category: String
    let account_id: String?
    let card_id: String?
    let frequency: String
    let day_one: Int
    let day_two: Int
    let weekday: Int?
    let start_date: String
    let end_date: String?
    let next_date: String
    let send_time: String?
    let auto_post: Bool
    let paused: Bool
    let deleted_at: String?
}

struct HatiData {
    let transactions: [TxRow]
    let accounts: [AccountRow]
    let transfers: [TransferRow]
    let cards: [CardRow]
    let reminders: [ReminderRow]
    let allocations: [AllocationRow]
    let plans: [PlanRow]
    let hasRepeatColumn: Bool
}

// MARK: - API

struct HatiAPI {
    let baseURL: URL
    let key = HatiConfig.publishableKey

    init(baseURL: URL? = nil) {
        self.baseURL = baseURL ?? URL(string: HatiConfig.supabaseURL)!
    }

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

    private func write(
        path: String,
        query: String = "",
        method: String = "POST",
        payload: [String: Any],
        token: String,
        fallback: String,
        prefer: String = "return=minimal"
    ) async throws {
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await send(
            path: path,
            query: query,
            method: method,
            body: body,
            bearer: token,
            extraHeaders: ["Prefer": prefer]
        )
        guard (200...299).contains(http.statusCode) else {
            throw HatiAPIError(message: errorMessage(from: data, fallback: fallback), status: http.statusCode)
        }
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

    // MARK: Reads

    private func getRows<T: Decodable>(_ path: String, query: String, token: String) async throws -> [T] {
        let (data, http) = try await send(path: path, query: query, bearer: token)
        guard (200...299).contains(http.statusCode) else {
            throw HatiAPIError(message: errorMessage(from: data, fallback: "Could not load your data."), status: http.statusCode)
        }
        do {
            return try JSONDecoder().decode([T].self, from: data)
        } catch {
            throw HatiAPIError(message: "Could not read server data.")
        }
    }

    /// Loads transactions with the optional installment_id column when the SQL migration is
    /// applied, falling back to the original column set otherwise.
    private func loadTransactions(token: String) async throws -> [TxRow] {
        let columns = "select=id,type,amount,category,date,account,note,card_id,account_id,deleted_at"
        let filter = "&deleted_at=is.null&order=date.desc,created_at.desc&limit=2000"
        if let rows: [TxRow] = try? await getRows("rest/v1/transactions", query: columns + ",installment_id" + filter, token: token) {
            return rows
        }
        return try await getRows("rest/v1/transactions", query: columns + filter, token: token)
    }

    func loadAll(session: HatiSession) async throws -> (HatiData, HatiSession) {
        let active = try await validSession(session)
        let token = active.accessToken

        async let transactions: [TxRow] = loadTransactions(token: token)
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
        async let reminderLoad: ReminderLoad = loadReminders(token: token)
        async let allocations: [AllocationRow] = getRows(
            "rest/v1/primary_statement_allocations",
            query: "select=reminder_id,transaction_id,amount&limit=2000",
            token: token
        )
        async let plans: [PlanRow] = getRows(
            "rest/v1/recurring_plans",
            query: "select=id,kind,name,amount,category,account_id,card_id,frequency,day_one,day_two,weekday,start_date,end_date,next_date,send_time,auto_post,paused,deleted_at&deleted_at=is.null&order=next_date.asc&limit=500",
            token: token
        )

        let loadedReminders = await reminderLoad
        let data = HatiData(
            transactions: try await transactions,
            accounts: (try? await accounts) ?? [],
            transfers: (try? await transfers) ?? [],
            cards: (try? await cards) ?? [],
            reminders: loadedReminders.rows,
            allocations: (try? await allocations) ?? [],
            plans: (try? await plans) ?? [],
            hasRepeatColumn: loadedReminders.hasRepeatColumn
        )
        return (data, active)
    }

    struct ReminderLoad {
        let rows: [ReminderRow]
        let hasRepeatColumn: Bool
    }

    /// Loads payment reminders with the optional repeat_monthly column when the SQL update has
    /// been applied, falling back to the original column set otherwise.
    private func loadReminders(token: String) async -> ReminderLoad {
        let columns = "select=id,title,due_date,paid,card_id,amount,send_at,version,deleted_at,statement_closing_date"
        let filter = "&deleted_at=is.null&order=due_date.asc&limit=500"
        if let rows: [ReminderRow] = try? await getRows("rest/v1/payment_reminders", query: columns + ",repeat_monthly" + filter, token: token) {
            return ReminderLoad(rows: rows, hasRepeatColumn: true)
        }
        if let rows: [ReminderRow] = try? await getRows("rest/v1/payment_reminders", query: columns + filter, token: token) {
            return ReminderLoad(rows: rows, hasRepeatColumn: false)
        }
        return ReminderLoad(rows: [], hasRepeatColumn: false)
    }

    // MARK: Transactions

    func createTransaction(
        session: HatiSession,
        id: String,
        type: String,
        amountCentavos: Int,
        category: String,
        date: String,
        accountName: String,
        accountId: String?,
        cardId: String,
        note: String,
        ignoreDuplicates: Bool = false,
        installmentId: String? = nil
    ) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload: [String: Any] = [
            "id": id,
            "type": type,
            "amount": amountCentavos,
            "category": category,
            "date": date,
            "account": accountName,
            "note": note,
            "card_id": cardId,
        ]
        payload["account_id"] = accountId ?? NSNull()
        if let installmentId { payload["installment_id"] = installmentId }
        try await write(
            path: "rest/v1/transactions",
            payload: payload,
            token: active.accessToken,
            fallback: "Could not save the transaction.",
            prefer: ignoreDuplicates ? "return=minimal,resolution=ignore-duplicates" : "return=minimal"
        )
        return active
    }

    func updateTransaction(session: HatiSession, id: String, changes: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(
            path: "rest/v1/transactions",
            query: "id=eq.\(id)",
            method: "PATCH",
            payload: changes,
            token: active.accessToken,
            fallback: "Could not update the transaction."
        )
        return active
    }

    func deleteTransaction(session: HatiSession, id: String) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(
            path: "rest/v1/transactions",
            query: "id=eq.\(id)",
            method: "PATCH",
            payload: ["deleted_at": HatiDate.isoString(Date())],
            token: active.accessToken,
            fallback: "Could not delete the transaction."
        )
        return active
    }

    // MARK: Accounts & transfers

    func createAccount(session: HatiSession, id: String, name: String, type: String, openingBalance: Int, target: Int?) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload: [String: Any] = [
            "id": id,
            "name": name,
            "type": type,
            "opening_balance": openingBalance,
        ]
        payload["target_amount"] = target ?? NSNull()
        try await write(path: "rest/v1/accounts", payload: payload, token: active.accessToken, fallback: "Could not save this account.")
        return active
    }

    func updateAccount(session: HatiSession, id: String, name: String, type: String, openingBalance: Int, target: Int?, deletedAt: String?) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload: [String: Any] = [
            "name": name,
            "type": type,
            "opening_balance": openingBalance,
        ]
        payload["target_amount"] = target ?? NSNull()
        payload["deleted_at"] = deletedAt ?? NSNull()
        try await write(path: "rest/v1/accounts", query: "id=eq.\(id)", method: "PATCH", payload: payload, token: active.accessToken, fallback: "Could not update this account.")
        return active
    }

    func createTransfer(session: HatiSession, id: String, from: String, to: String, amount: Int, date: String, note: String) async throws -> HatiSession {
        let active = try await validSession(session)
        let payload: [String: Any] = [
            "id": id,
            "from_account_id": from,
            "to_account_id": to,
            "amount": amount,
            "date": date,
            "note": note,
        ]
        try await write(path: "rest/v1/transfers", payload: payload, token: active.accessToken, fallback: "Could not save this transfer.")
        return active
    }

    func deleteTransfer(session: HatiSession, id: String) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(
            path: "rest/v1/transfers",
            query: "id=eq.\(id)",
            method: "PATCH",
            payload: ["deleted_at": HatiDate.isoString(Date())],
            token: active.accessToken,
            fallback: "Could not delete this transfer."
        )
        return active
    }

    // MARK: Cards

    func createCard(session: HatiSession, id: String, name: String, limit: Int) async throws -> HatiSession {
        let active = try await validSession(session)
        let payload: [String: Any] = ["id": id, "name": name, "credit_limit": limit]
        try await write(path: "rest/v1/cards", payload: payload, token: active.accessToken, fallback: "Could not save this card.")
        return active
    }

    func updateCard(session: HatiSession, id: String, name: String, limit: Int) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(path: "rest/v1/cards", query: "id=eq.\(id)", method: "PATCH", payload: ["name": name, "credit_limit": limit], token: active.accessToken, fallback: "Could not update this card.")
        return active
    }

    func deleteCard(session: HatiSession, id: String) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(path: "rest/v1/cards", query: "id=eq.\(id)", method: "PATCH", payload: ["deleted_at": HatiDate.isoString(Date())], token: active.accessToken, fallback: "Could not remove this card.")
        return active
    }

    // MARK: Recurring plans

    func createPlan(session: HatiSession, id: String, payload: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        var body = payload
        body["id"] = id
        try await write(path: "rest/v1/recurring_plans", payload: body, token: active.accessToken, fallback: "Could not save this plan.")
        return active
    }

    func updatePlan(session: HatiSession, id: String, changes: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(path: "rest/v1/recurring_plans", query: "id=eq.\(id)", method: "PATCH", payload: changes, token: active.accessToken, fallback: "Could not update this plan.")
        return active
    }

    // MARK: Payment reminders (RPC)

    func saveReminder(
        session: HatiSession,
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
        primaryIds: [String],
        supplementaryIds: [String]
    ) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload: [String: Any] = [
            "p_id": id,
            "p_title": title,
            "p_due_date": dueDate,
            "p_paid": paid,
            "p_card_id": cardId,
            "p_amount": amount,
            "p_version": version,
            "p_deleted": deleted,
            "p_primary_ids": primaryIds,
            "p_supplementary_ids": supplementaryIds,
        ]
        payload["p_send_at"] = sendAt ?? NSNull()
        payload["p_previous_version"] = previousVersion ?? NSNull()
        payload["p_statement_closing_date"] = statementDate ?? NSNull()
        try await write(path: "rest/v1/rpc/save_payment_reminder_v3", payload: payload, token: active.accessToken, fallback: "Could not save this reminder.")
        return active
    }

    /// Stores the monthly repeat flag directly on the reminder row (requires the repeat_monthly column).
    func setReminderRepeatMonthly(session: HatiSession, id: String, monthly: Bool) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(
            path: "rest/v1/payment_reminders",
            query: "id=eq.\(id)",
            method: "PATCH",
            payload: ["repeat_monthly": monthly],
            token: active.accessToken,
            fallback: "Could not save the repeat setting."
        )
        return active
    }

    // MARK: Expense breakdowns (Split tab)

    func loadSplit(session: HatiSession) async throws -> HatiSplitData {
        let active = try await validSession(session)
        let token = active.accessToken
        async let breakdowns: [BreakdownRow] = getRows(
            "rest/v1/expense_breakdowns",
            query: "select=id,name,currency,status,created_at,updated_at,deleted_at&deleted_at=is.null&order=created_at.desc&limit=500",
            token: token
        )
        async let participants: [ParticipantRow] = getRows(
            "rest/v1/breakdown_participants",
            query: "select=id,breakdown_id,name,created_at,deleted_at&deleted_at=is.null&order=name.asc&limit=2000",
            token: token
        )
        async let expenses: [BreakdownExpenseRow] = getRows(
            "rest/v1/breakdown_expenses",
            query: "select=id,breakdown_id,name,amount,payer_id,participant_ids,expense_date,created_at,updated_at,deleted_at&deleted_at=is.null&order=expense_date.desc,created_at.desc&limit=5000",
            token: token
        )
        return HatiSplitData(
            breakdowns: try await breakdowns,
            participants: (try? await participants) ?? [],
            expenses: (try? await expenses) ?? []
        )
    }

    func createBreakdown(session: HatiSession, id: String, userId: String, name: String, currency: String) async throws -> HatiSession {
        let active = try await validSession(session)
        let payload: [String: Any] = [
            "id": id,
            "user_id": userId,
            "name": name,
            "currency": currency,
            "status": "active",
        ]
        try await write(path: "rest/v1/expense_breakdowns", payload: payload, token: active.accessToken, fallback: "Could not save this breakdown.")
        return active
    }

    func updateBreakdown(session: HatiSession, id: String, changes: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload = changes
        payload["updated_at"] = HatiDate.isoString(Date())
        try await write(path: "rest/v1/expense_breakdowns", query: "id=eq.\(id)", method: "PATCH", payload: payload, token: active.accessToken, fallback: "Could not update this breakdown.")
        return active
    }

    func createParticipant(session: HatiSession, id: String, breakdownId: String, userId: String, name: String) async throws -> HatiSession {
        let active = try await validSession(session)
        let payload: [String: Any] = [
            "id": id,
            "breakdown_id": breakdownId,
            "user_id": userId,
            "name": name,
        ]
        try await write(path: "rest/v1/breakdown_participants", payload: payload, token: active.accessToken, fallback: "Could not add this person.")
        return active
    }

    func updateParticipant(session: HatiSession, id: String, changes: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        try await write(path: "rest/v1/breakdown_participants", query: "id=eq.\(id)", method: "PATCH", payload: changes, token: active.accessToken, fallback: "Could not update this person.")
        return active
    }

    func createBreakdownExpense(
        session: HatiSession,
        id: String,
        breakdownId: String,
        userId: String,
        name: String,
        amount: Int,
        payerId: String,
        participantIds: [String],
        date: String
    ) async throws -> HatiSession {
        let active = try await validSession(session)
        let payload: [String: Any] = [
            "id": id,
            "breakdown_id": breakdownId,
            "user_id": userId,
            "name": name,
            "amount": amount,
            "payer_id": payerId,
            "participant_ids": participantIds,
            "expense_date": date,
        ]
        try await write(path: "rest/v1/breakdown_expenses", payload: payload, token: active.accessToken, fallback: "Could not save this expense.")
        return active
    }

    // MARK: Card installments

    func loadInstallments(session: HatiSession) async throws -> [InstallmentRow] {
        let active = try await validSession(session)
        return try await getRows(
            "rest/v1/card_installments",
            query: "select=id,card_id,account_id,name,principal,months,total_interest,first_due_date,auto_post,created_at,updated_at,deleted_at&deleted_at=is.null&order=created_at.desc&limit=500",
            token: active.accessToken
        )
    }

    func createInstallment(
        session: HatiSession,
        id: String,
        userId: String,
        cardId: String,
        accountId: String?,
        name: String,
        principal: Int,
        months: Int,
        totalInterest: Int,
        firstDueDate: String,
        autoPost: Bool
    ) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload: [String: Any] = [
            "id": id,
            "user_id": userId,
            "card_id": cardId,
            "name": name,
            "principal": principal,
            "months": months,
            "total_interest": totalInterest,
            "first_due_date": firstDueDate,
            "auto_post": autoPost,
        ]
        payload["account_id"] = accountId ?? NSNull()
        try await write(path: "rest/v1/card_installments", payload: payload, token: active.accessToken, fallback: "Could not save this installment.")
        return active
    }

    func updateInstallment(session: HatiSession, id: String, changes: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload = changes
        payload["updated_at"] = HatiDate.isoString(Date())
        try await write(path: "rest/v1/card_installments", query: "id=eq.\(id)", method: "PATCH", payload: payload, token: active.accessToken, fallback: "Could not update this installment.")
        return active
    }

    func updateBreakdownExpense(session: HatiSession, id: String, changes: [String: Any]) async throws -> HatiSession {
        let active = try await validSession(session)
        var payload = changes
        payload["updated_at"] = HatiDate.isoString(Date())
        try await write(path: "rest/v1/breakdown_expenses", query: "id=eq.\(id)", method: "PATCH", payload: payload, token: active.accessToken, fallback: "Could not update this expense.")
        return active
    }
}

// MARK: - Snapshot builder

enum HatiBuilder {
    static func snapshot(from data: HatiData, now: Date = Date()) -> HatiSnapshot {
        let month = HatiDate.monthKey(now)
        let today = HatiDate.today()
        let live = data.transactions.filter { $0.deleted_at == nil }
        let monthTx = live.filter { $0.date.hasPrefix(month) }

        let income = monthTx.filter { $0.type == "income" }.reduce(0) { $0 + $1.amount }
        let expenses = monthTx.filter { $0.type == "expense" }.reduce(0) { $0 + $1.amount }
        let net = income - expenses
        let savingsRate = income > 0 ? Int((Double(net) / Double(income) * 100).rounded()) : 0

        let transfers = data.transfers.filter { $0.deleted_at == nil }
        let accounts = data.accounts.filter { $0.deleted_at == nil }.map { account -> AccountSnapshot in
            var balance = account.opening_balance
            for tx in live where tx.account_id == account.id && ((tx.card_id ?? "").isEmpty || tx.type == "card_payment") {
                if tx.type == "income" { balance += tx.amount }
                else if tx.type == "expense" || tx.type == "card_payment" { balance -= tx.amount }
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
            let repaid = live
                .filter { $0.card_id == card.id && $0.type == "card_payment" }
                .reduce(0) { $0 + $1.amount }
            var paid = 0
            for reminder in reminders where reminder.card_id == card.id && reminder.paid {
                if reminder.statement_closing_date == nil {
                    paid += reminder.amount ?? 0
                } else {
                    paid += data.allocations.filter { $0.reminder_id == reminder.id }.reduce(0) { $0 + $1.amount }
                }
            }
            return CardSnapshot(id: card.id, name: card.name, available: card.credit_limit - spent + paid + repaid, limit: card.credit_limit)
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
        let recent = sortedRecent.prefix(8).map { tx in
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

        let dueCount = reminders.filter { !$0.paid && ($0.due_date ?? "") <= today }.count
        let nextBillPlan = data.plans
            .filter { $0.deleted_at == nil && $0.kind == "bill" && !$0.paused }
            .sorted { $0.next_date < $1.next_date }
            .first
        let nextBill = nextBillPlan.map { NextBillSnapshot(name: $0.name, date: $0.next_date, amount: $0.amount) }
        let duePlanCount = data.plans
            .filter { $0.deleted_at == nil && $0.kind == "bill" && !$0.paused && $0.next_date <= today }
            .count
        let repeats = HatiStore.reminderRepeats()
        let reminderSnaps = reminders
            .filter { !$0.paid }
            .sorted { ($0.due_date ?? "") < ($1.due_date ?? "") }
            .prefix(8)
            .map { reminder -> ReminderSnapshot in
                let monthly = repeats[reminder.id]?.monthly ?? (reminder.repeat_monthly ?? false)
                return ReminderSnapshot(
                    id: reminder.id,
                    title: reminder.title,
                    dueDate: reminder.due_date,
                    paid: reminder.paid,
                    amount: reminder.amount ?? 0,
                    monthly: monthly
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
            txCount: live.count,
            dueCount: dueCount,
            nextBill: nextBill,
            duePlanCount: duePlanCount,
            reminders: Array(reminderSnaps)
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
            TxSnapshot(id: "t3", type: "expense", amount: 265000, category: "Groceries", date: "2026-12-13", account: "Maya", note: "Weekly market", cardId: ""),
            TxSnapshot(id: "t4", type: "expense", amount: 15000, category: "Transport", date: "2026-12-12", account: "", note: "Grab", cardId: "c1"),
            TxSnapshot(id: "t5", type: "expense", amount: 199900, category: "Bills", date: "2026-12-10", account: "Maya", note: "Internet", cardId: ""),
            TxSnapshot(id: "t6", type: "expense", amount: 89900, category: "Shopping", date: "2026-12-09", account: "", note: "Shoes", cardId: "c1"),
        ],
        txCount: 128,
        dueCount: 2,
        nextBill: NextBillSnapshot(name: "Internet", date: "2026-12-20", amount: 199900),
        duePlanCount: 2,
        reminders: [
            ReminderSnapshot(id: "r1", title: "Internet bill", dueDate: HatiDate.today(), paid: false, amount: 199900, monthly: true),
            ReminderSnapshot(id: "r2", title: "Rewards Visa statement", dueDate: HatiDate.addDays(HatiDate.today(), -2), paid: false, amount: 350000, monthly: false),
            ReminderSnapshot(id: "r3", title: "Water bill", dueDate: HatiDate.addDays(HatiDate.today(), 6), paid: false, amount: 89900, monthly: true),
            ReminderSnapshot(id: "r4", title: "Phone plan", dueDate: HatiDate.addDays(HatiDate.today(), 11), paid: false, amount: 129900, monthly: true),
            ReminderSnapshot(id: "r5", title: "Electric bill", dueDate: HatiDate.addDays(HatiDate.today(), 18), paid: false, amount: 245000, monthly: true),
        ]
    )
}
