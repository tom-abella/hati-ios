import SwiftUI

struct TransactionsSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editingTx: TxRow?
    @State private var confirm: ConfirmRequest?

    private var monthTx: [TxRow] { model.transactions(forMonth: model.selectedMonth) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Eyebrow("YOUR ACTIVITY")
                        Text("Transactions")
                            .font(.system(size: 19, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                    }
                    Spacer()
                    MonthStepper()
                }

                HStack(spacing: 10) {
                    Button {
                        showAdd = true
                    } label: {
                        HStack {
                            Text("Add transaction")
                                .font(.system(size: 14, weight: .bold))
                            Spacer()
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(HatiFormat.green)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: transactionsCsv(), preview: SharePreview("Hati transactions CSV")) {
                        Text("Export CSV")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HatiFormat.green)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 11)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(HatiFormat.line, lineWidth: 1))
                    }
                }

                if monthTx.isEmpty {
                    HatiPanel(nil, nil) {
                        VStack(spacing: 10) {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.system(size: 28))
                                .foregroundStyle(HatiFormat.sage)
                            Text(model.isLoading ? "Loading transactions…" : "Nothing here yet")
                                .font(.system(size: 18, weight: .regular, design: .serif))
                                .foregroundStyle(HatiFormat.deepInk)
                            if !model.isLoading {
                                Text("Your transactions for this month will show up here.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(HatiFormat.muted)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                    }
                } else {
                    HatiPanel("THIS MONTH", "\(monthTx.count) transaction\(monthTx.count == 1 ? "" : "s")") {
                        VStack(spacing: 0) {
                            ForEach(Array(monthTx.enumerated()), id: \.element.id) { index, tx in
                                HatiSwipeRow(
                                    actions: [
                                        HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                                            editingTx = tx
                                        },
                                        HatiSwipeAction(
                                            title: "Delete",
                                            icon: "trash",
                                            color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                                        ) {
                                            confirm = ConfirmRequest(
                                                title: "Delete \(tx.category.isEmpty ? "transaction" : tx.category)?",
                                                message: "This transaction will be removed from your balances.",
                                                actionTitle: "Delete",
                                                action: { Task { await model.deleteTransaction(tx) } }
                                            )
                                        },
                                    ],
                                    onTap: { editingTx = tx }
                                ) {
                                    TransactionRow(tx: tx)
                                        .padding(.vertical, 6)
                                        .padding(.trailing, 2)
                                }
                                if index < monthTx.count - 1 {
                                    Divider().overlay(HatiFormat.line)
                                }
                            }
                        }
                    }
                    Text("Swipe left for Edit / Delete, or tap a transaction to edit it.")
                        .font(.system(size: 11))
                        .foregroundStyle(HatiFormat.muted)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showAdd) {
            AddTransactionView().environmentObject(model)
        }
        .sheet(item: $editingTx) { tx in
            EditTransactionView(tx: tx).environmentObject(model)
        }
        .hatiConfirm($confirm)
    }

    private func transactionsCsv() -> String {
        var rows = ["Date,Type,Category,Amount (PHP),Account,Card,Note"]
        for tx in monthTx {
            let accountName = tx.account ?? ""
            let card = tx.card_id.flatMap { id in model.cards.first { $0.id == id }?.name } ?? ""
            let note = tx.note ?? ""
            let fields = [tx.date, tx.type, tx.category, String(format: "%.2f", Double(tx.amount) / 100), accountName, card, note]
            rows.append(fields.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ","))
        }
        return rows.joined(separator: "\r\n")
    }
}

struct TransactionRow: View {
    @EnvironmentObject var model: AppModel
    let tx: TxRow

    private var isRepayment: Bool { tx.type == "card_payment" }

    private var iconColor: Color {
        if isRepayment { return HatiFormat.green }
        return tx.type == "income" ? HatiFormat.green : Color(red: 0x8a / 255.0, green: 0x5c / 255.0, blue: 0x24 / 255.0)
    }

    private var iconBackground: Color {
        if isRepayment { return HatiFormat.green.opacity(0.15) }
        return tx.type == "income" ? HatiFormat.sage.opacity(0.18) : HatiFormat.amber.opacity(0.18)
    }

    private var iconName: String {
        if isRepayment { return "creditcard" }
        return tx.type == "income" ? "arrow.down.left" : "arrow.up.right"
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(iconBackground)
                    .frame(width: 36, height: 36)
                Image(systemName: iconName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(iconColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(tx.category.isEmpty ? "Uncategorized" : tx.category)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(HatiFormat.deepInk)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(HatiFormat.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text((tx.type == "income" ? "+" : "−") + HatiFormat.money(tx.amount))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tx.type == "income" || isRepayment ? HatiFormat.green : HatiFormat.deepInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        var parts = [HatiFormat.dayLabel(tx.date)]
        if isRepayment {
            parts.append("to \(model.cardName(tx.card_id))")
            if let account = tx.account, !account.isEmpty { parts.append("from \(account)") }
        } else if let account = tx.account, !account.isEmpty {
            parts.append(account)
        }
        if let note = tx.note, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Add transaction

struct AddTransactionView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var type = "expense"
    @State private var funding = "account"
    @State private var amountText = ""
    @State private var category = ""
    @State private var date = Date()
    @State private var accountId = ""
    @State private var cardId = ""
    @State private var note = ""
    @State private var installmentId = ""
    @State private var saving = false
    @State private var errorText: String?

    /// Active plans on the chosen card that still have an unpaid period.
    private var repaymentPlans: [InstallmentRow] {
        guard !cardId.isEmpty else { return [] }
        return model.installments
            .filter { $0.deleted_at == nil && $0.card_id == cardId && model.installmentNextPeriod($0) != nil }
            .sorted { (model.installmentNextPeriod($0)?.dueDate ?? "") < (model.installmentNextPeriod($1)?.dueDate ?? "") }
    }

    private var repaymentPlanIds: [String] { repaymentPlans.map(\.id) }

    private var selectedRepaymentPlan: InstallmentRow? {
        repaymentPlans.first { $0.id == installmentId }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        Text("Expense").tag("expense")
                        Text("Income").tag("income")
                        Text("Repay card").tag("card_payment")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: type) { _, newValue in
                        if newValue == "income" || newValue == "card_payment" { funding = "account" }
                        if newValue == "card_payment" { category = "Card payment" }
                        if newValue != "card_payment" { installmentId = "" }
                        errorText = nil
                    }

                    HStack(spacing: 6) {
                        Text("₱")
                            .font(.system(size: 26, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.muted)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 28, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                    }

                    if type != "card_payment" {
                        TextField("Category", text: $category)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(model.categorySuggestions.prefix(10), id: \.self) { item in
                                    ChipButton(title: item, selected: category.lowercased() == item.lowercased()) {
                                        category = item
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 0))
                    } else {
                        Text("Card payment")
                            .font(.system(size: 13))
                            .foregroundStyle(HatiFormat.muted)
                    }

                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                if type == "card_payment" {
                    Section("Repay card") {
                        Picker("Card to repay", selection: $cardId) {
                            Text("Choose a credit card").tag("")
                            ForEach(model.activeCards) { card in
                                Text(card.name).tag(card.id)
                            }
                        }
                        .onChange(of: cardId) { _, _ in
                            if !repaymentPlans.contains(where: { $0.id == installmentId }) {
                                installmentId = ""
                            }
                            errorText = nil
                        }
                        if !repaymentPlans.isEmpty {
                            Picker("Apply to installment", selection: $installmentId) {
                                Text("Plain repayment").tag("")
                                ForEach(repaymentPlans) { plan in
                                    if let period = model.installmentNextPeriod(plan) {
                                        Text("Pay \(plan.name) · \(period.index + 1)/\(plan.months) – \(HatiFormat.money(period.total))")
                                            .tag(plan.id)
                                    }
                                }
                            }
                            .onChange(of: installmentId) { _, newValue in
                                errorText = nil
                                guard !newValue.isEmpty,
                                      let plan = repaymentPlans.first(where: { $0.id == newValue }),
                                      let period = model.installmentNextPeriod(plan) else { return }
                                amountText = pesoInput(period.total)
                                if accountId.isEmpty || !model.activeAccounts.contains(where: { $0.id == accountId }) {
                                    accountId = plan.account_id ?? ""
                                }
                            }
                            if let plan = selectedRepaymentPlan, let period = model.installmentNextPeriod(plan) {
                                Text("Next: payment \(period.index + 1) of \(plan.months) · \(HatiFormat.money(period.total)) · due \(HatiFormat.dayLabel(period.dueDate))\(plan.auto_post ? " · auto-pays on the due date" : "")")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(HatiFormat.muted)
                                Text("The amount first pays this month's installment and following months oldest-first; anything left over is recorded as a plain card repayment.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(HatiFormat.muted)
                            }
                        }
                        Picker("From account", selection: $accountId) {
                            Text("Choose an account").tag("")
                            ForEach(model.activeAccounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                        TextField("Note (optional)", text: $note)
                        Text("Adds the amount back to the card's available credit and deducts it from the account. Not counted as income or spending.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                } else {
                    Section("Paid with") {
                        Picker("Funding", selection: $funding) {
                            Text("Account").tag("account")
                            if type == "expense" { Text("Credit card").tag("card") }
                        }
                        .pickerStyle(.segmented)

                        if funding == "account" {
                            Picker("Account", selection: $accountId) {
                                Text("Choose an account").tag("")
                                ForEach(model.activeAccounts) { account in
                                    Text(account.name).tag(account.id)
                                }
                            }
                        } else {
                            Picker("Credit card", selection: $cardId) {
                                Text("Choose a credit card").tag("")
                                ForEach(model.activeCards) { card in
                                    Text(card.name).tag(card.id)
                                }
                            }
                        }
                        TextField("Note (optional)", text: $note)
                    }
                }

                if model.activeAccounts.isEmpty {
                    Section {
                        Text("No accounts yet. Add one under Accounts first.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }

                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .onChange(of: repaymentPlanIds) { _, ids in
                if !installmentId.isEmpty && !ids.contains(installmentId) { installmentId = "" }
            }
            .navigationTitle("Add transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(HatiFormat.green)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if saving {
                            ProgressView()
                        } else {
                            Text("Add").bold().foregroundStyle(HatiFormat.green)
                        }
                    }
                    .disabled(saving)
                }
            }
        }
    }

    private func save() async {
        errorText = nil
        guard let centavos = parsePesoAmount(amountText) else {
            errorText = "Enter an amount greater than zero."
            return
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedNote.count <= 250 else {
            errorText = "Keep the note to 250 characters or fewer."
            return
        }
        let dateString = HatiDate.string(from: date)
        if type == "card_payment" {
            guard let card = model.activeCards.first(where: { $0.id == cardId }) else {
                errorText = "Choose a credit card to repay."
                return
            }
            guard let account = model.activeAccounts.first(where: { $0.id == accountId }) else {
                errorText = "Choose an account."
                return
            }
            saving = true
            defer { saving = false }
            do {
                _ = try await model.repayCard(
                    card: card,
                    plan: selectedRepaymentPlan,
                    amountCentavos: centavos,
                    account: account,
                    date: dateString,
                    note: trimmedNote
                )
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            return
        }
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCategory.isEmpty else {
            errorText = "Enter a category."
            return
        }
        guard trimmedCategory.count <= 80 else {
            errorText = "Keep the category to 80 characters or fewer."
            return
        }
        let account = funding == "account" ? model.activeAccounts.first { $0.id == accountId } : nil
        let card = funding == "card" ? model.activeCards.first { $0.id == cardId } : nil
        if funding == "account" && account == nil {
            errorText = "Choose an account."
            return
        }
        if funding == "card" && card == nil {
            errorText = "Choose a credit card."
            return
        }
        saving = true
        defer { saving = false }
        do {
            try await model.addTransaction(
                type: type,
                amountCentavos: centavos,
                category: trimmedCategory,
                date: dateString,
                account: account,
                card: card,
                note: trimmedNote
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Edit transaction

struct EditTransactionView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let tx: TxRow

    @State private var type: String
    @State private var amountText: String
    @State private var category: String
    @State private var date: Date
    @State private var accountId: String
    @State private var note: String
    @State private var saving = false
    @State private var errorText: String?

    init(tx: TxRow) {
        self.tx = tx
        _type = State(initialValue: tx.type)
        _amountText = State(initialValue: pesoInput(tx.amount))
        _category = State(initialValue: tx.category)
        _date = State(initialValue: HatiDate.date(from: tx.date) ?? Date())
        _accountId = State(initialValue: tx.account_id ?? "")
        _note = State(initialValue: tx.note ?? "")
    }

    private var isRepayment: Bool { tx.type == "card_payment" }
    private var isCard: Bool { !(tx.card_id ?? "").isEmpty && !isRepayment }

    var body: some View {
        NavigationStack {
            Form {
                if isCard {
                    Section {
                        Text("For card purchases, you can edit the category and note here. Amount, date and card are locked to protect statement payments.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                } else if isRepayment {
                    Section("Card repayment") {
                        Text("Repaying \(model.cardName(tx.card_id)). The card stays the same.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                        TextField("Amount (PHP)", text: $amountText)
                            .keyboardType(.decimalPad)
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                        Picker("From account", selection: $accountId) {
                            Text("Choose an account").tag("")
                            ForEach(model.activeAccounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                    }
                } else {
                    Section {
                        Picker("Type", selection: $type) {
                            Text("Expense").tag("expense")
                            Text("Income").tag("income")
                        }
                        .pickerStyle(.segmented)
                        TextField("Amount (PHP)", text: $amountText)
                            .keyboardType(.decimalPad)
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                        Picker("Account", selection: $accountId) {
                            Text("Choose an account").tag("")
                            ForEach(model.activeAccounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                    }
                }

                Section("Details") {
                    if !isRepayment {
                        TextField("Category", text: $category)
                    }
                    TextField("Note (optional)", text: $note)
                }

                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle("Edit transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(HatiFormat.green)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if saving {
                            ProgressView()
                        } else {
                            Text("Save").bold().foregroundStyle(HatiFormat.green)
                        }
                    }
                    .disabled(saving)
                }
            }
        }
    }

    private func save() async {
        errorText = nil
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedNote.count <= 250 else {
            errorText = "Keep the note to 250 characters or fewer."
            return
        }
        if isRepayment {
            guard let parsed = parsePesoAmount(amountText) else {
                errorText = "Enter an amount greater than zero."
                return
            }
            guard let account = model.activeAccounts.first(where: { $0.id == accountId }) else {
                errorText = "Select an active account."
                return
            }
            saving = true
            defer { saving = false }
            do {
                try await model.updateTransaction(
                    tx,
                    type: "card_payment",
                    amountCentavos: parsed,
                    category: "Card payment",
                    date: HatiDate.string(from: date),
                    account: account,
                    note: trimmedNote
                )
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            return
        }
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCategory.isEmpty else {
            errorText = "Enter a category."
            return
        }
        var centavos = tx.amount
        var account: AccountRow?
        if !isCard {
            guard let parsed = parsePesoAmount(amountText) else {
                errorText = "Enter an amount greater than zero."
                return
            }
            centavos = parsed
            account = model.activeAccounts.first { $0.id == accountId }
            guard account != nil else {
                errorText = "Select an active account."
                return
            }
        }
        saving = true
        defer { saving = false }
        do {
            try await model.updateTransaction(
                tx,
                type: type,
                amountCentavos: centavos,
                category: trimmedCategory,
                date: HatiDate.string(from: date),
                account: account,
                note: trimmedNote
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
