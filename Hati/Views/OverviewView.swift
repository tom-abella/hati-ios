import SwiftUI

struct OverviewSection: View {
    @EnvironmentObject var model: AppModel
    @State private var range = 6
    @State private var breakdownExpanded = false

    private var monthTx: [TxRow] { model.transactions(forMonth: model.selectedMonth) }
    private var income: Int { monthTx.filter { $0.type == "income" }.reduce(0) { $0 + $1.amount } }
    private var expenses: Int { monthTx.filter { $0.type == "expense" }.reduce(0) { $0 + $1.amount } }
    private var net: Int { income - expenses }
    private var savingsRate: Int { income > 0 ? Int((Double(net) / Double(income) * 100).rounded()) : 0 }
    private var accountsTotal: Int { model.activeAccounts.reduce(0) { $0 + model.accountBalance($1) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                heading

                if model.didLoad || model.isDemo || model.snapshot != nil {
                    netCard
                    HStack(spacing: 10) {
                        miniStat(title: "INCOME", value: HatiFormat.money(income, decimals: false), caption: "This month")
                        miniStat(title: "EXPENSES", value: HatiFormat.money(expenses, decimals: false), caption: "This month")
                        miniStat(title: "IN ACCOUNTS", value: HatiFormat.money(accountsTotal, decimals: false), caption: "\(model.activeAccounts.count) accounts")
                    }
                    cashFlowPanel
                    categoriesPanel
                    if !model.activeAccounts.isEmpty { accountsPanel }
                    savingsPanel
                    breakdownPanel
                } else if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                } else {
                    emptyState
                }

                if model.isLoading && model.didLoad {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await model.refresh() }
        .task {
            if !model.didLoad {
                // Run as an unstructured task so switching sections doesn't cancel the initial load.
                Task { await model.refresh() }
            }
        }
    }

    private var heading: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow("YOUR OVERVIEW")
                Text("Monthly snapshot")
                    .font(.system(size: 19, weight: .regular, design: .serif))
                    .foregroundStyle(HatiFormat.deepInk)
            }
            Spacer()
            MonthStepper()
        }
    }

    private var netCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("LEFT AFTER EXPENSES")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(HatiFormat.lightSage)
                Spacer()
                Text("\(savingsRate)% saved")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HatiFormat.paleGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
            }
            Text(HatiFormat.signedMoney(net))
                .font(.system(size: 40, weight: .regular, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("Income less spending")
                .font(.system(size: 11))
                .foregroundStyle(HatiFormat.lightSage)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(HatiFormat.green))
    }

    private func miniStat(title: String, value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(HatiFormat.muted)
            Text(value)
                .font(.system(size: 16, weight: .regular, design: .serif))
                .foregroundStyle(HatiFormat.deepInk)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text(caption)
                .font(.system(size: 10))
                .foregroundStyle(HatiFormat.muted)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HatiFormat.line, lineWidth: 1))
    }

    private var series: [MonthTotal] { model.monthlySeries(count: range) }

    private var cashFlowPanel: some View {
        HatiPanel(range == 1 ? "THIS MONTH" : "LAST \(range) MONTHS", "Cash flow") {
            HStack(spacing: 6) {
                ForEach([1, 3, 6, 12], id: \.self) { value in
                    ChipButton(title: value == 1 ? "This month" : "\(value) mo", selected: range == value) {
                        range = value
                    }
                }
            }
            CashFlowChart(series: series)
            HStack(spacing: 14) {
                legendDot(color: HatiFormat.sage, label: "Income")
                legendDot(color: HatiFormat.amber, label: "Expenses")
                Spacer()
                ShareLink(item: model.reportCsv(), preview: SharePreview("Hati report CSV")) {
                    Text("Export CSV")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HatiFormat.green)
                }
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(HatiFormat.muted)
        }
    }

    private var categoriesPanel: some View {
        let totals = categoryTotals(monthTx)
        return HatiPanel("THIS MONTH", "Where it goes") {
            if totals.isEmpty {
                Text("No expenses this month.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(HatiFormat.muted)
            } else {
                VStack(spacing: 13) {
                    ForEach(totals) { item in
                        let total = max(expenses, 1)
                        let share = min(1, Double(item.amount) / Double(total))
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(HatiFormat.deepInk)
                                Spacer()
                                Text(HatiFormat.money(item.amount, decimals: false))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(HatiFormat.deepInk)
                                Text(String(format: "%.0f%%", share * 100))
                                    .font(.system(size: 11))
                                    .foregroundStyle(HatiFormat.muted)
                                    .frame(width: 34, alignment: .trailing)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(red: 0xee / 255.0, green: 0xf2 / 255.0, blue: 0xed / 255.0))
                                    Capsule().fill(HatiFormat.sage).frame(width: max(5, geo.size.width * share))
                                }
                            }
                            .frame(height: 7)
                        }
                    }
                }
            }
        }
    }

    private var accountsPanel: some View {
        HatiPanel("WHERE YOUR MONEY IS", "Accounts") {
            VStack(spacing: 0) {
                ForEach(Array(model.activeAccounts.enumerated()), id: \.element.id) { index, account in
                    let balance = model.accountBalance(account)
                    HStack(alignment: .firstTextBaseline) {
                        HStack(spacing: 7) {
                            Text(account.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(HatiFormat.deepInk)
                            TypeBadge(text: accountTypeLabel(account.type))
                        }
                        Spacer()
                        Text(HatiFormat.money(balance))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(balance < 0 ? Color(red: 0xa3 / 255.0, green: 0x4f / 255.0, blue: 0x4f / 255.0) : HatiFormat.deepInk)
                    }
                    .padding(.vertical, 10)
                    if index < model.activeAccounts.count - 1 {
                        Divider().overlay(HatiFormat.line)
                    }
                }
                Text("Total across accounts: \(HatiFormat.money(accountsTotal)). Balances are estimates from recorded activity.")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.muted)
                    .padding(.top, 10)
            }
        }
    }

    private var savingsPanel: some View {
        let savings = model.activeAccounts.filter { $0.type == "savings" }
        return Group {
            if !savings.isEmpty {
                HatiPanel("SAVINGS GOALS", "Savings") {
                    VStack(spacing: 12) {
                        ForEach(savings) { account in
                            let balance = model.accountBalance(account)
                            let target = account.target_amount ?? 0
                            let progress = target > 0 ? max(0, min(1, Double(balance) / Double(target))) : 0
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(account.name)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(HatiFormat.deepInk)
                                        Text(target > 0 ? "Target \(HatiFormat.money(target))" : "No target set")
                                            .font(.system(size: 11))
                                            .foregroundStyle(HatiFormat.muted)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(HatiFormat.money(balance))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(HatiFormat.deepInk)
                                        if target > 0 {
                                            Text("\(Int((progress * 100).rounded()))% saved")
                                                .font(.system(size: 11))
                                                .foregroundStyle(HatiFormat.muted)
                                        }
                                    }
                                }
                                if target > 0 {
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color(red: 0xee / 255.0, green: 0xf2 / 255.0, blue: 0xed / 255.0))
                                            Capsule().fill(HatiFormat.sage).frame(width: max(4, geo.size.width * progress))
                                        }
                                    }
                                    .frame(height: 6)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var breakdownPanel: some View {
        HatiPanel(nil, nil) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { breakdownExpanded.toggle() }
            } label: {
                HStack {
                    Text("Monthly breakdown")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HatiFormat.deepInk)
                    Spacer()
                    Image(systemName: breakdownExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(HatiFormat.green)
                }
            }
            .buttonStyle(.plain)

            if breakdownExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("MONTH BY MONTH")
                    breakdownRow(labels: ["Month", "Income", "Expenses", "Net"], bold: true)
                    ForEach(series) { row in
                        breakdownRow(
                            labels: [row.label, HatiFormat.money(row.income, decimals: false), HatiFormat.money(row.expenses, decimals: false), HatiFormat.money(row.net, decimals: false)],
                            bold: false
                        )
                        Divider().overlay(HatiFormat.line)
                    }
                }
                .padding(.top, 6)

                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("CATEGORY DETAIL")
                    let totals = categoryTotals(monthTx)
                    if totals.isEmpty {
                        Text("No expenses this month.")
                            .font(.system(size: 12))
                            .foregroundStyle(HatiFormat.muted)
                    } else {
                        breakdownRow(labels: ["Category", "Amount", "Share"], bold: true)
                        ForEach(totals) { row in
                            let share = expenses > 0 ? Double(row.amount) / Double(expenses) * 100 : 0
                            breakdownRow(labels: [row.name, HatiFormat.money(row.amount, decimals: false), String(format: "%.1f%%", share)], bold: false)
                            Divider().overlay(HatiFormat.line)
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private func breakdownRow(labels: [String], bold: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                Text(label)
                    .font(.system(size: bold ? 10 : 12, weight: bold ? .bold : .regular))
                    .foregroundStyle(bold ? HatiFormat.muted : HatiFormat.deepInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.pie")
                .font(.system(size: 34))
                .foregroundStyle(HatiFormat.sage)
            Text("Nothing to show yet")
                .font(.system(size: 20, weight: .regular, design: .serif))
                .foregroundStyle(HatiFormat.deepInk)
            Text("Pull to refresh, or add your first transaction from the Transactions section.")
                .font(.system(size: 13))
                .foregroundStyle(HatiFormat.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private func accountTypeLabel(_ type: String) -> String {
        switch type {
        case "cash": return "Cash"
        case "ewallet": return "E-wallet"
        case "bank": return "Bank"
        case "savings": return "Savings"
        default: return type
        }
    }
}

// MARK: - Cash flow chart

struct CashFlowChart: View {
    let series: [MonthTotal]

    private var maxValue: Int {
        max(series.flatMap { [$0.income, $0.expenses] }.max() ?? 0, 1)
    }

    var body: some View {
        if series.allSatisfy({ $0.income == 0 && $0.expenses == 0 }) {
            Text("No activity in this range yet.")
                .font(.system(size: 12.5))
                .foregroundStyle(HatiFormat.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 26)
        } else {
            VStack(spacing: 8) {
                ZStack(alignment: .bottom) {
                    VStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { _ in
                            Rectangle().fill(Color(red: 0xed / 255.0, green: 0xf0 / 255.0, blue: 0xea / 255.0)).frame(height: 1)
                            Spacer()
                        }
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(series) { row in
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                HStack(alignment: .bottom, spacing: 3) {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(HatiFormat.sage)
                                        .frame(width: 12, height: barHeight(row.income))
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(HatiFormat.amber)
                                        .frame(width: 12, height: barHeight(row.expenses))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(height: 130)

                HStack(spacing: 0) {
                    ForEach(series) { row in
                        Text(monthShortLabel(row.month))
                            .font(.system(size: 10))
                            .foregroundStyle(HatiFormat.muted)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func barHeight(_ value: Int) -> CGFloat {
        guard value > 0 else { return 0 }
        return max(4, 124 * CGFloat(value) / CGFloat(maxValue))
    }

    private func monthShortLabel(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let month = Int(parts[1]) else { return key }
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return names[max(0, min(11, month - 1))]
    }
}

// MARK: - Shared helpers

struct CategoryTotal: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let amount: Int
}

func categoryTotals(_ transactions: [TxRow], limit: Int = 8) -> [CategoryTotal] {
    var groups: [String: (name: String, amount: Int)] = [:]
    for tx in transactions where tx.type == "expense" && tx.deleted_at == nil {
        let trimmed = tx.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Uncategorized" : trimmed
        let key = name.lowercased()
        let existing = groups[key]
        groups[key] = (existing?.name ?? name, (existing?.amount ?? 0) + tx.amount)
    }
    let sorted = groups.values.map { CategoryTotal(name: $0.name, amount: $0.amount) }.sorted { $0.amount > $1.amount }
    if sorted.count > limit {
        let head = Array(sorted.prefix(limit))
        let rest = sorted.dropFirst(limit).reduce(0) { $0 + $1.amount }
        return rest > 0 ? head + [CategoryTotal(name: "Other", amount: rest)] : head
    }
    return sorted
}
