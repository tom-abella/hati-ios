import Foundation

// MARK: - Card installment rows (PostgREST)

struct InstallmentRow: Codable, Identifiable, Equatable {
    let id: String
    var user_id: String?
    var card_id: String
    var account_id: String?
    var name: String
    var principal: Int
    var months: Int
    var total_interest: Int
    var first_due_date: String
    var auto_post: Bool
    var created_at: String?
    var updated_at: String?
    var deleted_at: String?
}

/// Cached installment plans (transactions cache already holds the payment rows).
struct HatiInstallmentCache: Codable, Equatable {
    var userId: String
    var installments: [InstallmentRow]
    var savedAt: Date = Date()
}

/// One month of an installment plan.
struct InstallmentPeriod: Identifiable, Equatable {
    let index: Int
    let dueDate: String
    let principal: Int
    let interest: Int

    var id: Int { index }
    var total: Int { principal + interest }
}

enum InstallmentMath {
    static func periods(_ plan: InstallmentRow) -> [InstallmentPeriod] {
        let count = max(1, plan.months)
        let pBase = plan.principal / count
        let pRem = plan.principal % count
        let iBase = plan.total_interest / count
        let iRem = plan.total_interest % count
        return (0..<count).map { index in
            InstallmentPeriod(
                index: index,
                dueDate: HatiDate.addMonths(plan.first_due_date, index),
                principal: pBase + (index < pRem ? 1 : 0),
                interest: iBase + (index < iRem ? 1 : 0)
            )
        }
    }

    /// Deterministic transaction ids keep auto-posted/manual payments idempotent across devices.
    static func paymentId(planId: String, period: Int) -> String {
        HatiUUID.v5("installment:\(planId):\(period):pay")
    }

    static func interestId(planId: String, period: Int) -> String {
        HatiUUID.v5("installment:\(planId):\(period):int")
    }

    static func isPaid(plan: InstallmentRow, period: InstallmentPeriod, transactions: [TxRow]) -> Bool {
        let id = paymentId(planId: plan.id, period: period.index)
        return transactions.contains { $0.id == id && $0.deleted_at == nil }
    }

    static func paidCount(plan: InstallmentRow, transactions: [TxRow]) -> Int {
        periods(plan).filter { isPaid(plan: plan, period: $0, transactions: transactions) }.count
    }

    static func nextPeriod(plan: InstallmentRow, transactions: [TxRow]) -> InstallmentPeriod? {
        periods(plan).first { !isPaid(plan: plan, period: $0, transactions: transactions) }
    }

    /// Principal still owed on the plan (unpaid periods' principal portion).
    static func remainingPrincipal(plan: InstallmentRow, transactions: [TxRow]) -> Int {
        periods(plan)
            .filter { !isPaid(plan: plan, period: $0, transactions: transactions) }
            .reduce(0) { $0 + $1.principal }
    }

    static func isCompleted(plan: InstallmentRow, transactions: [TxRow]) -> Bool {
        nextPeriod(plan: plan, transactions: transactions) == nil
    }

    /// Monthly interest for a monthly add-on rate in percent (e.g. 1.0 = 1% of principal per month).
    static func totalInterest(principal: Int, months: Int, monthlyRatePercent: Double) -> Int {
        guard principal > 0, months > 0, monthlyRatePercent > 0 else { return 0 }
        return Int((Double(principal) * monthlyRatePercent / 100.0 * Double(months)).rounded())
    }
}
