import SwiftUI

struct AccountsSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editAccount: AccountRow?
    @State private var movement: AccountMovement?
    @State private var confirm: ConfirmRequest?

    private var total: Int { model.activeAccounts.reduce(0) { $0 + model.accountBalance($1) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                HatiPanel("YOUR MONEY", "Accounts") {
                    Text("Cash, e-wallets, banks and savings. Balances are estimated from your opening balance, transactions and transfers.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                        .lineSpacing(2)
                    HStack {
                        Text("Total across accounts")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(HatiFormat.muted)
                        Spacer()
                        Text(HatiFormat.money(total))
                            .font(.system(size: 24, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                    }
                    .padding(14)
                    .background(Color(red: 0xfb / 255.0, green: 0xfc / 255.0, blue: 0xfa / 255.0))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(HatiFormat.line, lineWidth: 1))

                    Button {
                        showAdd = true
                    } label: {
                        HStack {
                            Text("Add an account")
                                .font(.system(size: 14, weight: .bold))
                            Spacer()
                            Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(HatiFormat.green)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }

                if model.activeAccounts.isEmpty {
                    HatiPanel(nil, nil) {
                        VStack(spacing: 10) {
                            Image(systemName: "banknote")
                                .font(.system(size: 28))
                                .foregroundStyle(HatiFormat.sage)
                            Text("No accounts yet")
                                .font(.system(size: 18, weight: .regular, design: .serif))
                                .foregroundStyle(HatiFormat.deepInk)
                            Text("Add cash, Maya, Maribank or a savings account to start tracking balances.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(HatiFormat.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                    }
                } else {
                    HatiPanel("BALANCES", "\(model.activeAccounts.count) account\(model.activeAccounts.count == 1 ? "" : "s")") {
                        VStack(spacing: 0) {
                            ForEach(Array(model.activeAccounts.enumerated()), id: \.element.id) { index, account in
                                HatiSwipeRow(
                                    actions: [
                                        HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                                            editAccount = account
                                        },
                                        HatiSwipeAction(
                                            title: "Remove",
                                            icon: "trash",
                                            color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                                        ) {
                                            confirm = ConfirmRequest(
                                                title: "Remove \(account.name)?",
                                                message: "Its transactions and transfers will be kept, but the account will no longer appear in your balances.",
                                                actionTitle: "Remove",
                                                action: { Task { await model.removeAccount(account) } }
                                            )
                                        },
                                    ],
                                    onTap: { editAccount = account }
                                ) {
                                    accountRow(account)
                                        .padding(.vertical, 10)
                                        .padding(.trailing, 2)
                                }
                                if index < model.activeAccounts.count - 1 {
                                    Divider().overlay(HatiFormat.line)
                                }
                            }
                        }
                        Text("Swipe left on an account for Edit / Remove, or tap it to edit its details.")
                            .font(.system(size: 11))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }

                if !model.recentTransfers.isEmpty {
                    HatiPanel("RECENT", "Transfers") {
                        VStack(spacing: 0) {
                            ForEach(Array(model.recentTransfers.prefix(10).enumerated()), id: \.element.id) { index, transfer in
                                transferRow(transfer)
                                if index < min(model.recentTransfers.count, 10) - 1 {
                                    Divider().overlay(HatiFormat.line)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showAdd) {
            AccountEditorView(account: nil).environmentObject(model)
        }
        .sheet(item: $editAccount) { account in
            AccountEditorView(account: account).environmentObject(model)
        }
        .sheet(item: $movement) { item in
            MovementView(account: item.account, mode: item.mode).environmentObject(model)
        }
        .hatiConfirm($confirm)
    }

    private func accountRow(_ account: AccountRow) -> some View {
        let balance = model.accountBalance(account)
        let target = account.target_amount ?? 0
        let progress = target > 0 ? max(0, min(1, Double(balance) / Double(target))) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(account.name)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(HatiFormat.deepInk)
                        TypeBadge(text: accountTypeLabel(account.type))
                    }
                    Text("\(target > 0 ? "Target \(HatiFormat.money(target)) · " : "")Opening \(HatiFormat.money(account.opening_balance))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                }
                Spacer(minLength: 6)
                Text(HatiFormat.money(balance))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(balance < 0 ? Color(red: 0xa3 / 255.0, green: 0x4f / 255.0, blue: 0x4f / 255.0) : HatiFormat.deepInk)
            }
            if target > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(red: 0xee / 255.0, green: 0xf2 / 255.0, blue: 0xed / 255.0))
                        Capsule().fill(HatiFormat.sage).frame(width: max(4, geo.size.width * progress))
                    }
                }
                .frame(height: 6)
                Text("\(Int((progress * 100).rounded()))% of savings goal")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.muted)
            }
            HStack(spacing: 8) {
                accountActionButton(title: "Add money", icon: "plus") {
                    movement = AccountMovement(account: account, mode: .add)
                }
                accountActionButton(title: "Withdraw", icon: "minus") {
                    movement = AccountMovement(account: account, mode: .withdraw)
                }
                accountActionButton(title: "Transfer", icon: "arrow.left.arrow.right") {
                    movement = AccountMovement(account: account, mode: .transfer)
                }
                .disabled(model.activeAccounts.count < 2)
                .opacity(model.activeAccounts.count < 2 ? 0.45 : 1)
            }
        }
    }

    private func accountActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(HatiFormat.green)
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(Color(red: 0xf2 / 255.0, green: 0xf5 / 255.0, blue: 0xf0 / 255.0))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func transferRow(_ transfer: TransferRow) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.accountName(transfer.from_account_id)) → \(model.accountName(transfer.to_account_id))")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(HatiFormat.deepInk)
                Text("\(HatiFormat.dayLabel(transfer.date))\(transfer.note?.isEmpty == false ? " · \(transfer.note!)" : "")")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HatiFormat.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(HatiFormat.money(transfer.amount))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(HatiFormat.deepInk)
                Button("Delete") {
                    confirm = ConfirmRequest(
                        title: "Delete this transfer?",
                        message: "Balances will be restored.",
                        actionTitle: "Delete transfer",
                        action: { Task { await model.deleteTransfer(transfer) } }
                    )
                }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0x9c / 255.0, green: 0x77 / 255.0, blue: 0x70 / 255.0))
                    .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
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

struct AccountMovement: Identifiable {
    enum Mode { case add, withdraw, transfer }
    let id = UUID()
    let account: AccountRow
    let mode: Mode
}

// MARK: - Account editor

struct AccountEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let account: AccountRow?

    @State private var name = ""
    @State private var type = "cash"
    @State private var openingText = ""
    @State private var targetText = ""
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isEditing: Bool { account != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    TextField("Account name (e.g. Maya)", text: $name)
                    Picker("Type", selection: $type) {
                        Text("Cash").tag("cash")
                        Text("E-wallet").tag("ewallet")
                        Text("Bank").tag("bank")
                        Text("Savings").tag("savings")
                    }
                }
                Section("Balances") {
                    HStack(spacing: 6) {
                        Text("₱").foregroundStyle(HatiFormat.muted)
                        TextField("Opening balance (PHP)", text: $openingText).keyboardType(.decimalPad)
                    }
                    if type == "savings" {
                        HStack(spacing: 6) {
                            Text("₱").foregroundStyle(HatiFormat.muted)
                            TextField("Savings target (PHP, optional)", text: $targetText).keyboardType(.decimalPad)
                        }
                    }
                }
                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Edit account" : "Add an account")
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
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let account {
                    name = account.name
                    type = account.type
                    openingText = pesoInput(account.opening_balance)
                    if let target = account.target_amount { targetText = pesoInput(target) }
                }
            }
        }
    }

    private func parseOptionalAmount(_ text: String) -> Int? {
        let cleaned = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "₱", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return nil }
        guard let value = Decimal(string: cleaned), value >= 0 else { return nil }
        var cents = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &cents, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    private func save() async {
        errorText = nil
        let opening = openingText.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : parseOptionalAmount(openingText)
        guard let opening else {
            errorText = "Enter a valid opening balance."
            return
        }
        var target: Int?
        if type == "savings" && !targetText.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let parsed = parseOptionalAmount(targetText), parsed > 0 else {
                errorText = "Enter a valid savings target."
                return
            }
            target = parsed
        }
        saving = true
        defer { saving = false }
        do {
            if let account {
                try await model.updateAccount(account, name: name, type: type, openingBalance: opening, target: target)
            } else {
                try await model.addAccount(name: name, type: type, openingBalance: opening, target: target)
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Add money / withdraw / transfer

struct MovementView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let account: AccountRow
    let mode: AccountMovement.Mode

    @State private var amountText = ""
    @State private var date = Date()
    @State private var category: String
    @State private var toAccountId = ""
    @State private var note = ""
    @State private var saving = false
    @State private var errorText: String?

    init(account: AccountRow, mode: AccountMovement.Mode) {
        self.account = account
        self.mode = mode
        _category = State(initialValue: mode == .add ? "Deposit" : "Withdrawal")
    }

    private var title: String {
        switch mode {
        case .add: return "Add money to \(account.name)"
        case .withdraw: return "Withdraw from \(account.name)"
        case .transfer: return "Transfer from \(account.name)"
        }
    }

    private var explanation: String {
        switch mode {
        case .add: return "Money coming in from outside Hati. This counts as income."
        case .withdraw: return "Money leaving Hati. This counts as an expense. To move money to another account, use Transfer."
        case .transfer: return "Move money between your accounts. Transfers do not count as income or spending."
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(explanation)
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                }
                Section {
                    if mode == .transfer {
                        Picker("To account", selection: $toAccountId) {
                            Text("Choose an account").tag("")
                            ForEach(model.activeAccounts.filter { $0.id != account.id }) { item in
                                Text(item.name).tag(item.id)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Text("₱").foregroundStyle(HatiFormat.muted)
                        TextField("0.00", text: $amountText).keyboardType(.decimalPad)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    if mode != .transfer {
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
            .navigationTitle(title)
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
                            Text(confirmTitle).bold().foregroundStyle(HatiFormat.green)
                        }
                    }
                    .disabled(saving)
                }
            }
        }
    }

    private var confirmTitle: String {
        switch mode {
        case .add: return "Add money"
        case .withdraw: return "Withdraw"
        case .transfer: return "Transfer"
        }
    }

    private func save() async {
        errorText = nil
        guard let centavos = parsePesoAmount(amountText) else {
            errorText = "Enter an amount greater than zero."
            return
        }
        let dateString = HatiDate.string(from: date)
        saving = true
        defer { saving = false }
        do {
            switch mode {
            case .add:
                try await model.addMoney(to: account, amountCentavos: centavos, date: dateString, category: category, note: note)
            case .withdraw:
                try await model.withdraw(from: account, amountCentavos: centavos, date: dateString, category: category, note: note)
            case .transfer:
                guard let to = model.activeAccounts.first(where: { $0.id == toAccountId }) else {
                    errorText = "Choose an account to transfer to."
                    return
                }
                try await model.addTransfer(from: account, to: to, amountCentavos: centavos, date: dateString, note: note)
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
