import Foundation

// MARK: - Expense breakdown ("Split") rows (PostgREST)

struct BreakdownRow: Codable, Identifiable, Equatable {
    let id: String
    var user_id: String?
    var name: String
    var currency: String
    var status: String
    var created_at: String?
    var updated_at: String?
    var deleted_at: String?

    var isArchived: Bool { status == "archived" }
}

struct ParticipantRow: Codable, Identifiable, Equatable {
    let id: String
    var breakdown_id: String
    var user_id: String?
    var name: String
    var created_at: String?
    var deleted_at: String?
}

struct BreakdownExpenseRow: Codable, Identifiable, Equatable {
    let id: String
    var breakdown_id: String
    var user_id: String?
    var name: String
    var amount: Int
    var payer_id: String
    var participant_ids: [String]
    var expense_date: String
    var created_at: String?
    var updated_at: String?
    var deleted_at: String?
}

/// Everything the Split tab holds for one user, cached on the phone.
struct HatiSplitCache: Codable, Equatable {
    var userId: String
    var breakdowns: [BreakdownRow]
    var participants: [ParticipantRow]
    var expenses: [BreakdownExpenseRow]
    var savedAt: Date = Date()
}

struct HatiSplitData: Equatable {
    var breakdowns: [BreakdownRow]
    var participants: [ParticipantRow]
    var expenses: [BreakdownExpenseRow]
}

// MARK: - Calculations (pure; no UI or persistence)

struct SplitParticipantTotals: Identifiable, Equatable {
    let participantId: String
    let paid: Int
    let share: Int

    var id: String { participantId }
    /// Positive = should receive money, negative = owes money.
    var balance: Int { paid - share }
}

struct SplitTransfer: Identifiable, Equatable {
    let fromId: String
    let toId: String
    let amount: Int

    var id: String { "\(fromId)->\(toId)->\(amount)" }
}

enum SplitMath {
    /// Splits an amount into integer centavos across participants. The remainder is handed to
    /// the first participants in sorted-id order, so shares always sum back to `amount`.
    static func shares(amount: Int, participantIds: [String]) -> [String: Int] {
        let ids = Array(Set(participantIds)).sorted()
        guard amount > 0, !ids.isEmpty else { return [:] }
        let base = amount / ids.count
        let remainder = amount % ids.count
        var result: [String: Int] = [:]
        for (index, id) in ids.enumerated() {
            result[id] = base + (index < remainder ? 1 : 0)
        }
        return result
    }

    static func total(_ expenses: [BreakdownExpenseRow]) -> Int {
        expenses.filter { $0.deleted_at == nil }.reduce(0) { $0 + $1.amount }
    }

    static func totals(participants: [ParticipantRow], expenses: [BreakdownExpenseRow]) -> [SplitParticipantTotals] {
        let live = expenses.filter { $0.deleted_at == nil }
        return participants
            .filter { $0.deleted_at == nil }
            .map { participant in
                let paid = live.filter { $0.payer_id == participant.id }.reduce(0) { $0 + $1.amount }
                var share = 0
                for expense in live {
                    share += shares(amount: expense.amount, participantIds: expense.participant_ids)[participant.id] ?? 0
                }
                return SplitParticipantTotals(participantId: participant.id, paid: paid, share: share)
            }
    }

    private struct OpenBalance {
        let id: String
        var amount: Int
    }

    /// Minimum practical set of transfers that settles every balance. Always sums to zero.
    static func settlements(_ totals: [SplitParticipantTotals]) -> [SplitTransfer] {
        func sortedDescending(_ items: [OpenBalance]) -> [OpenBalance] {
            items.sorted { left, right in
                if left.amount == right.amount { return left.id < right.id }
                return left.amount > right.amount
            }
        }
        var debtors: [OpenBalance] = sortedDescending(
            totals.filter { $0.balance < 0 }.map { item in
                OpenBalance(id: item.participantId, amount: -item.balance)
            }
        )
        var creditors: [OpenBalance] = sortedDescending(
            totals.filter { $0.balance > 0 }.map { item in
                OpenBalance(id: item.participantId, amount: item.balance)
            }
        )
        var transfers: [SplitTransfer] = []
        var debtorIndex = 0
        var creditorIndex = 0
        while debtorIndex < debtors.count && creditorIndex < creditors.count {
            let pay = min(debtors[debtorIndex].amount, creditors[creditorIndex].amount)
            if pay > 0 {
                transfers.append(SplitTransfer(
                    fromId: debtors[debtorIndex].id,
                    toId: creditors[creditorIndex].id,
                    amount: pay
                ))
            }
            debtors[debtorIndex].amount -= pay
            creditors[creditorIndex].amount -= pay
            if debtors[debtorIndex].amount == 0 { debtorIndex += 1 }
            if creditors[creditorIndex].amount == 0 { creditorIndex += 1 }
        }
        return transfers
    }
}
