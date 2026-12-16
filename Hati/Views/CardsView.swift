import SwiftUI

struct CardsSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editCard: CardRow?
    @State private var confirm: ConfirmRequest?
    @State private var showNewInstallment = false
    @State private var editInstallment: InstallmentRow?
    @State private var installmentConfirm: ConfirmRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                HatiPanel("YOUR CREDIT", "Credit cards") {
                    Text("Cards, recorded expenses and paid reminders stay in sync with your account. Available credit is estimated from recorded activity.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                        .lineSpacing(2)
                    Button {
                        showAdd = true
                    } label: {
                        HStack {
                            Text("Add card")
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

                if model.activeCards.isEmpty {
                    HatiPanel(nil, nil) {
                        VStack(spacing: 10) {
                            Image(systemName: "creditcard")
                                .font(.system(size: 28))
                                .foregroundStyle(HatiFormat.sage)
                            Text("No cards yet")
                                .font(.system(size: 18, weight: .regular, design: .serif))
                                .foregroundStyle(HatiFormat.deepInk)
                            Text("Add a credit card to track available credit and pay statements.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(HatiFormat.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                    }
                } else {
                    HatiPanel("BALANCES", "\(model.activeCards.count) card\(model.activeCards.count == 1 ? "" : "s")") {
                        VStack(spacing: 0) {
                            ForEach(Array(model.activeCards.enumerated()), id: \.element.id) { index, card in
                                HatiSwipeRow(
                                    actions: [
                                        HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                                            editCard = card
                                        },
                                        HatiSwipeAction(
                                            title: "Remove",
                                            icon: "trash",
                                            color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                                        ) {
                                            confirm = ConfirmRequest(
                                                title: "Remove \(card.name)?",
                                                message: "Existing transactions and reminders will be kept.",
                                                actionTitle: "Remove card",
                                                action: { Task { await model.removeCard(card) } }
                                            )
                                        },
                                    ],
                                    onTap: { editCard = card }
                                ) {
                                    cardRow(card)
                                        .padding(.vertical, 12)
                                        .padding(.trailing, 2)
                                }
                                if index < model.activeCards.count - 1 {
                                    Divider().overlay(HatiFormat.line)
                                }
                            }
                        }
                        Text("Swipe left on a card for Edit / Remove, or tap it to edit.")
                            .font(.system(size: 11))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }

                installmentsPanel

                Text("Supplementary cards and shared-card invitations are managed in the Hati web app.")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.muted)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showAdd) {
            CardEditorView(card: nil).environmentObject(model)
        }
        .sheet(item: $editCard) { card in
            CardEditorView(card: card).environmentObject(model)
        }
        .sheet(isPresented: $showNewInstallment) {
            InstallmentEditorView(plan: nil).environmentObject(model)
        }
        .sheet(item: $editInstallment) { plan in
            InstallmentEditorView(plan: plan).environmentObject(model)
        }
        .hatiConfirm($confirm)
        .hatiConfirm($installmentConfirm)
    }

    // MARK: Installments

    private var installmentsPanel: some View {
        HatiPanel("INSTALLMENTS", "Card installment plans") {
            let plans = model.activeInstallments
            if plans.isEmpty {
                Text(model.activeCards.isEmpty ? "Add a credit card first, then turn a purchase into a monthly installment plan." : "No installment plans yet. Turn a card purchase into monthly payments — each payment moves from your funding account to the card and the interest is charged on the card.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(HatiFormat.muted)
                    .lineSpacing(2)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(plans.enumerated()), id: \.element.id) { index, plan in
                        installmentRow(plan)
                        if index < plans.count - 1 {
                            Divider().overlay(HatiFormat.line)
                        }
                    }
                }
                Text("Swipe left on a plan for Pay / Edit / Cancel, or tap it to edit.")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.muted)
            }
            if !model.activeCards.isEmpty && !model.activeAccounts.isEmpty {
                HatiActionChip(title: "New installment", icon: "plus", primary: true) {
                    showNewInstallment = true
                }
            } else if !model.activeCards.isEmpty {
                Text("Add an account under Accounts to fund the monthly payments.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HatiFormat.muted)
            }
        }
    }

    private func installmentRow(_ plan: InstallmentRow) -> some View {
        let paid = model.installmentPaidCount(plan)
        let completed = model.installmentIsCompleted(plan)
        let next = model.installmentNextPeriod(plan)
        let remaining = model.installmentRemaining(plan)
        let monthly = model.installmentMonthly(plan)
        let fraction = plan.months > 0 ? min(1, max(0, Double(paid) / Double(plan.months))) : 0
        return HatiSwipeRow(actions: installmentActions(plan, completed: completed), onTap: { editInstallment = plan }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(plan.name)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(HatiFormat.deepInk)
                            Text(completed ? "COMPLETED" : (plan.auto_post ? "AUTO" : "ACTIVE"))
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(completed ? HatiFormat.muted : HatiFormat.green)
                        }
                        Text("\(model.cardName(plan.card_id)) · \(paid) of \(plan.months) paid")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(completed ? "Settled" : "\(HatiFormat.money(monthly, decimals: false))/mo")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(completed ? HatiFormat.muted : HatiFormat.deepInk)
                            .lineLimit(1)
                        if !completed, let next {
                            Text("Next \(HatiFormat.dayLabel(next.dueDate))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(HatiFormat.muted)
                        }
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(HatiFormat.line)
                        Capsule().fill(HatiFormat.green).frame(width: geo.size.width * fraction)
                    }
                }
                .frame(height: 5)
                Text(completed
                     ? "All \(plan.months) payments posted · interest \(HatiFormat.money(plan.total_interest, decimals: false))"
                     : "Remaining principal \(HatiFormat.money(remaining, decimals: false)) · interest \(HatiFormat.money(plan.total_interest, decimals: false)) · \(model.accountName(plan.account_id))")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.vertical, 10)
            .padding(.trailing, 2)
        }
    }

    private func installmentActions(_ plan: InstallmentRow, completed: Bool) -> [HatiSwipeAction] {
        var actions: [HatiSwipeAction] = []
        if !completed {
            actions.append(HatiSwipeAction(title: "Pay", icon: "checkmark.circle", color: HatiFormat.green) {
                guard let period = model.installmentNextPeriod(plan) else { return }
                installmentConfirm = ConfirmRequest(
                    title: "Pay installment \(period.index + 1) of \(plan.months)?",
                    message: "\(HatiFormat.money(period.total)) moves from \(model.accountName(plan.account_id)) to \(model.cardName(plan.card_id)). Interest \(HatiFormat.money(period.interest)) is charged on the card.",
                    actionTitle: "Pay \(HatiFormat.money(period.total, decimals: false))",
                    action: { Task { try? await model.payInstallment(plan, period: period) } }
                )
            })
        }
        actions.append(HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
            editInstallment = plan
        })
        actions.append(HatiSwipeAction(
            title: "Cancel",
            icon: "xmark",
            color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
        ) {
            installmentConfirm = ConfirmRequest(
                title: "Cancel \(plan.name)?",
                message: "The schedule is removed. Payments already posted stay; any unpaid balance remains on the card as a normal card balance you can pay with Repay card.",
                actionTitle: "Cancel installment",
                action: { Task { await model.cancelInstallment(plan) } }
            )
        })
        return actions
    }

    private func cardRow(_ card: CardRow) -> some View {
        let available = model.availableCredit(card)
        let outstanding = model.cardOutstanding(card)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(card.name)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(HatiFormat.deepInk)
                Text("Credit limit \(HatiFormat.money(card.credit_limit))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HatiFormat.muted)
                if outstanding > 0 {
                    Text("Outstanding \(HatiFormat.money(outstanding))")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HatiFormat.deepInk)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Text(HatiFormat.money(available))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(available < 0 ? Color(red: 0xa3 / 255.0, green: 0x4f / 255.0, blue: 0x4f / 255.0) : HatiFormat.green)
                Text("Estimated available credit")
                    .font(.system(size: 10.5))
                    .foregroundStyle(HatiFormat.muted)
            }
        }
    }
}

struct CardEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let card: CardRow?

    @State private var name = ""
    @State private var limitText = ""
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isEditing: Bool { card != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Card") {
                    TextField("Card name (e.g. Visa)", text: $name)
                    HStack(spacing: 6) {
                        Text("₱").foregroundStyle(HatiFormat.muted)
                        TextField("Credit limit (PHP)", text: $limitText).keyboardType(.decimalPad)
                    }
                }
                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Edit card" : "Add card")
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
                if let card {
                    name = card.name
                    limitText = pesoInput(card.credit_limit)
                }
            }
        }
    }

    private func save() async {
        errorText = nil
        guard let limit = parsePesoAmount(limitText) else {
            errorText = "Enter a credit limit greater than zero."
            return
        }
        saving = true
        defer { saving = false }
        do {
            if let card {
                try await model.updateCard(card, name: name, limit: limit)
            } else {
                try await model.addCard(name: name, limit: limit)
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - New / edit installment

struct InstallmentEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let plan: InstallmentRow?

    @State private var name = ""
    @State private var cardId = ""
    @State private var accountId = ""
    @State private var principalText = ""
    @State private var months = 12
    @State private var interestMode = "none"
    @State private var rateText = ""
    @State private var totalInterestText = ""
    @State private var firstDue = Date()
    @State private var autoPost = false
    @State private var errorText: String?
    @State private var saving = false
    @State private var loaded = false

    private let monthOptions = [3, 6, 9, 12, 15, 18, 24, 36, 48, 60]
    private var isEditing: Bool { plan != nil }

    var body: some View {
        NavigationStack {
            Form {
                if let plan {
                    Section("Installment") {
                        Text("\(model.cardName(plan.card_id)) · \(plan.months) months")
                            .font(.system(size: 13, weight: .medium))
                        Text("Principal \(HatiFormat.money(plan.principal)) · interest \(HatiFormat.money(plan.total_interest)) · \(HatiFormat.money(model.installmentMonthly(plan)))/month")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                        Text("Only the name, funding account and auto-post can be changed after the plan is created.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                    Section("Details") {
                        TextField("Name", text: $name)
                        Picker("Funding account", selection: $accountId) {
                            Text("Choose an account").tag("")
                            ForEach(model.activeAccounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                        Toggle("Auto-post payment on due date", isOn: $autoPost)
                    }
                } else {
                    Section("Purchase") {
                        TextField("Name (e.g. iPhone 16)", text: $name)
                        Picker("Card", selection: $cardId) {
                            Text("Choose a credit card").tag("")
                            ForEach(model.activeCards) { card in
                                Text(card.name).tag(card.id)
                            }
                        }
                        HStack(spacing: 6) {
                            Text("₱").foregroundStyle(HatiFormat.muted)
                            TextField("Purchase amount (PHP)", text: $principalText)
                                .keyboardType(.decimalPad)
                        }
                        Text("Recorded today as an expense on the card — it counts as spending now and uses up available credit.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                    Section("Plan") {
                        Picker("Months", selection: $months) {
                            ForEach(monthOptions, id: \.self) { option in
                                Text("\(option) months").tag(option)
                            }
                        }
                        Picker("Interest", selection: $interestMode) {
                            Text("None").tag("none")
                            Text("Monthly %").tag("monthly")
                            Text("Total ₱").tag("total")
                        }
                        .pickerStyle(.segmented)
                        if interestMode == "monthly" {
                            HStack(spacing: 6) {
                                TextField("Monthly add-on rate", text: $rateText)
                                    .keyboardType(.decimalPad)
                                Text("% per month").foregroundStyle(HatiFormat.muted)
                            }
                        }
                        if interestMode == "total" {
                            HStack(spacing: 6) {
                                Text("₱").foregroundStyle(HatiFormat.muted)
                                TextField("Total interest (PHP)", text: $totalInterestText)
                                    .keyboardType(.decimalPad)
                            }
                        }
                        DatePicker("First due date", selection: $firstDue, displayedComponents: .date)
                        Picker("Funding account", selection: $accountId) {
                            Text("Choose an account").tag("")
                            ForEach(model.activeAccounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        }
                        Toggle("Auto-post payment on due date", isOn: $autoPost)
                    }
                    Section("Preview") {
                        previewContent
                    }
                }

                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Edit installment" : "New installment")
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
            .onAppear { load() }
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        if let principal = parsedPrincipal, principal > 0 {
            let preview = InstallmentRow(
                id: "preview",
                user_id: nil,
                card_id: cardId,
                account_id: accountId,
                name: name,
                principal: principal,
                months: months,
                total_interest: computedInterest,
                first_due_date: HatiDate.string(from: firstDue),
                auto_post: autoPost,
                created_at: nil,
                updated_at: nil,
                deleted_at: nil
            )
            let periods = InstallmentMath.periods(preview)
            let first = periods.first
            VStack(alignment: .leading, spacing: 4) {
                Text("\(HatiFormat.money(first?.total ?? 0))/month × \(months) months")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(HatiFormat.deepInk)
                Text("Principal \(HatiFormat.money(principal)) + interest \(HatiFormat.money(computedInterest)). Each payment moves from the funding account to the card; the interest part (\(HatiFormat.money(first?.interest ?? 0))/month) is charged on the card as a spending expense.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HatiFormat.muted)
                if let first, let last = periods.last {
                    Text("First payment \(HatiFormat.dayLabel(first.dueDate)) · last \(HatiFormat.dayLabel(last.dueDate))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                }
            }
        } else {
            Text("Enter a purchase amount to see the monthly payment.")
                .font(.system(size: 11.5))
                .foregroundStyle(HatiFormat.muted)
        }
    }

    private var parsedPrincipal: Int? {
        parsePesoAmount(principalText)
    }

    private var parsedTotalInterest: Int {
        let cleaned = totalInterestText
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "₱", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Decimal(string: cleaned), value > 0 else { return 0 }
        var cents = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &cents, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    private var computedInterest: Int {
        guard let principal = parsedPrincipal, principal > 0 else { return 0 }
        switch interestMode {
        case "monthly":
            let cleaned = rateText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let rate = Double(cleaned), rate > 0 else { return 0 }
            return InstallmentMath.totalInterest(principal: principal, months: months, monthlyRatePercent: rate)
        case "total":
            return parsedTotalInterest
        default:
            return 0
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let plan {
            name = plan.name
            cardId = plan.card_id
            accountId = plan.account_id ?? model.activeAccounts.first?.id ?? ""
            autoPost = plan.auto_post
            months = plan.months
            return
        }
        accountId = model.activeAccounts.first?.id ?? ""
        if let firstCard = model.activeCards.first { cardId = firstCard.id }
        var comps = DateComponents()
        comps.month = 1
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Manila") ?? .current
        firstDue = cal.date(byAdding: comps, to: Date()) ?? Date()
    }

    private func save() async {
        errorText = nil
        saving = true
        defer { saving = false }
        do {
            guard let account = model.activeAccounts.first(where: { $0.id == accountId }) else {
                errorText = "Choose a funding account."
                return
            }
            if let plan {
                try await model.updateInstallment(plan, name: name, account: account, autoPost: autoPost)
                dismiss()
                return
            }
            guard let card = model.activeCards.first(where: { $0.id == cardId }) else {
                errorText = "Choose a credit card."
                return
            }
            guard let principal = parsedPrincipal, principal > 0 else {
                errorText = "Enter a purchase amount greater than zero."
                return
            }
            if interestMode == "monthly" {
                let cleaned = rateText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
                guard let rate = Double(cleaned), rate > 0 else {
                    errorText = "Enter the monthly add-on rate, e.g. 1.0 for 1%."
                    return
                }
            }
            if interestMode == "total" {
                let cleaned = totalInterestText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard Decimal(string: cleaned) != nil else {
                    errorText = "Enter the total interest amount, or choose None."
                    return
                }
            }
            try await model.addInstallment(
                card: card,
                name: name,
                principalCentavos: principal,
                months: months,
                totalInterestCentavos: computedInterest,
                firstDueDate: HatiDate.string(from: firstDue),
                account: account,
                autoPost: autoPost
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
