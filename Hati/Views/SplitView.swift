import SwiftUI

// MARK: - Split tab (expense breakdowns)

struct BreakdownRef: Identifiable {
    let id: String
}

struct SplitSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showNew = false
    @State private var editing: BreakdownRow?
    @State private var detail: BreakdownRef?
    @State private var confirm: ConfirmRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                HatiPanel("SPLIT A BILL", "Shared expenses") {
                    Text("Create a breakdown for a trip, groceries or a shared bill. Add the people involved, then keep logging expenses — totals, fair shares and who-owes-who update automatically. Works offline and syncs when you're back online.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                        .lineSpacing(2)

                    Button {
                        showNew = true
                    } label: {
                        HStack {
                            Text("New breakdown")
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

                if model.activeBreakdowns.isEmpty && model.archivedBreakdowns.isEmpty {
                    HatiPanel("BREAKDOWNS", "Nothing to split yet") {
                        Text("Start a breakdown above, add the people involved, then log who paid what. Each breakdown keeps its own history and settlement.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                            .lineSpacing(2)
                    }
                } else {
                    if !model.activeBreakdowns.isEmpty {
                        HatiPanel("BREAKDOWNS", "Active") {
                            VStack(spacing: 0) {
                                ForEach(Array(model.activeBreakdowns.enumerated()), id: \.element.id) { index, breakdown in
                                    breakdownRow(breakdown, archived: false)
                                    if index < model.activeBreakdowns.count - 1 {
                                        Divider().overlay(HatiFormat.line)
                                    }
                                }
                            }
                        }
                    }

                    if !model.archivedBreakdowns.isEmpty {
                        HatiPanel("ARCHIVED", "Read-only history") {
                            VStack(spacing: 0) {
                                ForEach(Array(model.archivedBreakdowns.enumerated()), id: \.element.id) { index, breakdown in
                                    breakdownRow(breakdown, archived: true)
                                    if index < model.archivedBreakdowns.count - 1 {
                                        Divider().overlay(HatiFormat.line)
                                    }
                                }
                            }
                        }
                    }

                    Text("Swipe left for Edit / Archive / Delete, or tap a breakdown to open it.")
                        .font(.system(size: 11))
                        .foregroundStyle(HatiFormat.muted)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showNew) {
            BreakdownNameSheet(breakdown: nil) { newId in
                detail = BreakdownRef(id: newId)
            }
            .environmentObject(model)
        }
        .sheet(item: $editing) { breakdown in
            BreakdownNameSheet(breakdown: breakdown, onCreated: nil)
                .environmentObject(model)
        }
        .sheet(item: $detail) { ref in
            BreakdownDetailView(breakdownId: ref.id)
                .environmentObject(model)
        }
        .hatiConfirm($confirm)
    }

    private func breakdownRow(_ breakdown: BreakdownRow, archived: Bool) -> some View {
        let people = model.splitParticipants(for: breakdown.id)
        let expenses = model.splitExpenses(for: breakdown.id)
        let total = model.splitTotal(for: breakdown.id)
        return HatiSwipeRow(actions: swipeActions(breakdown, archived: archived), onTap: { detail = BreakdownRef(id: breakdown.id) }) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(breakdown.name)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(HatiFormat.deepInk)
                        Text(archived ? "ARCHIVED" : "ACTIVE")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(archived ? HatiFormat.muted : HatiFormat.green)
                    }
                    Text("\(people.count) \(people.count == 1 ? "person" : "people") · \(expenses.count) \(expenses.count == 1 ? "expense" : "expenses")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                    if let created = breakdown.created_at, let date = HatiDate.parseISO(created) {
                        Text("Started \(HatiFormat.dayLabel(HatiDate.string(from: date)))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(HatiFormat.money(total))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(HatiFormat.deepInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(breakdown.currency)
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(HatiFormat.muted)
                }
            }
            .padding(.vertical, 10)
            .padding(.trailing, 2)
        }
    }

    private func swipeActions(_ breakdown: BreakdownRow, archived: Bool) -> [HatiSwipeAction] {
        var actions: [HatiSwipeAction] = [
            HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                editing = breakdown
            },
        ]
        actions.append(HatiSwipeAction(
            title: archived ? "Reopen" : "Archive",
            icon: archived ? "arrow.uturn.backward" : "archivebox",
            color: HatiFormat.sage
        ) {
            Task { try? await model.setBreakdownArchived(breakdown, archived: !archived) }
        })
        actions.append(HatiSwipeAction(
            title: "Delete",
            icon: "trash",
            color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
        ) {
            confirm = ConfirmRequest(
                title: "Delete \(breakdown.name)?",
                message: "Its participants and \(model.splitExpenses(for: breakdown.id).count) expense(s) will be removed.",
                actionTitle: "Delete",
                action: { Task { await model.deleteBreakdown(breakdown) } }
            )
        })
        return actions
    }
}

// MARK: - Create / rename breakdown

struct BreakdownNameSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let breakdown: BreakdownRow?
    let onCreated: ((String) -> Void)?

    @State private var name = ""
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isEditing: Bool { breakdown != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Breakdown") {
                    TextField("Name (e.g. Mindoro Trip)", text: $name)
                }
                Section {
                    Text("Currency: PHP. You can add expenses any time — the breakdown stays open.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                }
                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Rename breakdown" : "New breakdown")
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
                if let breakdown { name = breakdown.name }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            if let breakdown {
                try await model.renameBreakdown(breakdown, name: name)
                dismiss()
            } else {
                let id = try await model.addBreakdown(name: name)
                dismiss()
                onCreated?(id)
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Breakdown detail

struct BreakdownDetailView: View {
    @EnvironmentObject var model: AppModel
    let breakdownId: String
    @Environment(\.dismiss) private var dismiss

    @State private var showExpense = false
    @State private var editExpense: BreakdownExpenseRow?
    @State private var showPerson = false
    @State private var editPerson: ParticipantRow?
    @State private var showSettlement = false
    @State private var confirm: ConfirmRequest?

    private var breakdown: BreakdownRow? { model.breakdowns.first { $0.id == breakdownId } }
    private var people: [ParticipantRow] { model.splitParticipants(for: breakdownId) }
    private var expenses: [BreakdownExpenseRow] { model.splitExpenses(for: breakdownId) }
    private var archived: Bool { breakdown?.isArchived ?? false }

    private struct ExpenseGroup: Identifiable {
        let date: String
        let items: [BreakdownExpenseRow]
        var id: String { date }
    }

    private var groupedExpenses: [ExpenseGroup] {
        var order: [String] = []
        var buckets: [String: [BreakdownExpenseRow]] = [:]
        for expense in expenses {
            let key = expense.expense_date
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(expense)
        }
        return order.map { ExpenseGroup(date: $0, items: buckets[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = model.error {
                        HatiErrorBanner(message: error)
                    }

                    summaryPanel

                    if archived {
                        NoticeBanner(message: "This breakdown is archived and read-only. Reopen it to add expenses or change people.")
                    }

                    participantsPanel
                    expensesPanel

                    if expenses.isEmpty {
                        Text("Add your first expense — each new one is appended to this breakdown and every total updates.")
                            .font(.system(size: 11))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
            .background(HatiFormat.cream.ignoresSafeArea())
            .navigationTitle(breakdown?.name ?? "Breakdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(HatiFormat.green)
                }
            }
            .refreshable { await model.refresh() }
            .sheet(isPresented: $showExpense) {
                BreakdownExpenseEditor(breakdownId: breakdownId, expense: nil)
                    .environmentObject(model)
            }
            .sheet(item: $editExpense) { expense in
                BreakdownExpenseEditor(breakdownId: breakdownId, expense: expense)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showPerson) {
                BreakdownPersonSheet(breakdownId: breakdownId, participant: nil)
                    .environmentObject(model)
            }
            .sheet(item: $editPerson) { person in
                BreakdownPersonSheet(breakdownId: breakdownId, participant: person)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showSettlement) {
                BreakdownSettlementView(breakdownId: breakdownId)
                    .environmentObject(model)
            }
            .hatiConfirm($confirm)
        }
    }

    private var summaryPanel: some View {
        HatiPanel("BREAKDOWN", breakdown?.name ?? "Breakdown") {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TOTAL EXPENSES")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(HatiFormat.muted)
                    Text(HatiFormat.money(model.splitTotal(for: breakdownId)))
                        .font(.system(size: 28, weight: .regular, design: .serif))
                        .foregroundStyle(HatiFormat.deepInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(archived ? "ARCHIVED" : "ACTIVE")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(archived ? HatiFormat.muted : HatiFormat.green)
                    Text("\(people.count) \(people.count == 1 ? "person" : "people")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                }
            }

            HStack(spacing: 8) {
                if archived {
                    HatiActionChip(title: "Reopen", icon: "arrow.uturn.backward", primary: true) {
                        guard let breakdown else { return }
                        Task { try? await model.setBreakdownArchived(breakdown, archived: false) }
                    }
                } else {
                    HatiActionChip(title: "Add expense", icon: "plus", primary: true) {
                        showExpense = true
                    }
                    .disabled(people.isEmpty)
                    .opacity(people.isEmpty ? 0.5 : 1)
                }
                HatiActionChip(title: "Settlement", icon: "arrow.left.arrow.right") {
                    showSettlement = true
                }
                .disabled(people.isEmpty)
                .opacity(people.isEmpty ? 0.5 : 1)
            }
        }
    }

    private var participantsPanel: some View {
        HatiPanel("PEOPLE", "Paid · share · balance") {
            if people.isEmpty {
                Text("Add the people involved to start splitting.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(HatiFormat.muted)
            } else {
                let totals = model.splitTotals(for: breakdownId)
                VStack(spacing: 0) {
                    ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                        let total = totals.first { $0.participantId == person.id }
                        participantRow(person, totals: total)
                        if index < people.count - 1 {
                            Divider().overlay(HatiFormat.line)
                        }
                    }
                }
            }

            if !archived {
                HatiActionChip(title: "Add person", icon: "person.badge.plus") {
                    showPerson = true
                }
            }
        }
    }

    private func participantRow(_ person: ParticipantRow, totals: SplitParticipantTotals?) -> some View {
        HatiSwipeRow(
            actions: archived ? [] : [
                HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                    editPerson = person
                },
                HatiSwipeAction(
                    title: "Remove",
                    icon: "trash",
                    color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                ) {
                    guard let breakdown else { return }
                    Task {
                        do {
                            try await model.removeSplitParticipant(person, in: breakdown)
                        } catch {
                            model.report(error)
                        }
                    }
                },
            ],
            onTap: archived ? nil : { editPerson = person }
        ) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(HatiFormat.deepInk)
                    if let totals {
                        Text("Paid \(HatiFormat.money(totals.paid, decimals: false)) · share \(HatiFormat.money(totals.share, decimals: false))")
                            .font(.system(size: 11))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }
                Spacer(minLength: 6)
                if let totals {
                    Text(balanceLabel(totals.balance))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(balanceColor(totals.balance))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(.vertical, 9)
            .padding(.trailing, 2)
        }
    }

    private func balanceLabel(_ centavos: Int) -> String {
        if centavos == 0 { return "Settled" }
        return (centavos > 0 ? "+" : "-") + HatiFormat.money(abs(centavos))
    }

    private func balanceColor(_ centavos: Int) -> Color {
        if centavos > 0 { return HatiFormat.green }
        if centavos < 0 { return Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0) }
        return HatiFormat.muted
    }

    private var expensesPanel: some View {
        HatiPanel("EXPENSES", "\(expenses.count) recorded") {
            if expenses.isEmpty {
                Text("No expenses yet.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(HatiFormat.muted)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groupedExpenses) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(HatiFormat.dayLabel(group.date).uppercased())
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(1.0)
                                .foregroundStyle(HatiFormat.muted)
                                .padding(.bottom, 4)
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, expense in
                                expenseRow(expense)
                                if index < group.items.count - 1 {
                                    Divider().overlay(HatiFormat.line)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func expenseRow(_ expense: BreakdownExpenseRow) -> some View {
        HatiSwipeRow(
            actions: [
                HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                    editExpense = expense
                },
                HatiSwipeAction(
                    title: "Delete",
                    icon: "trash",
                    color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                ) {
                    guard let breakdown else { return }
                    confirm = ConfirmRequest(
                        title: "Delete \(expense.name)?",
                        message: "The totals and settlement will update automatically.",
                        actionTitle: "Delete",
                        action: { Task { await model.deleteBreakdownExpense(expense, in: breakdown) } }
                    )
                },
            ],
            onTap: { editExpense = expense }
        ) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(expense.name)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(HatiFormat.deepInk)
                    Text("Paid by \(model.splitParticipantName(expense.payer_id)) · split \(expense.participant_ids.count)")
                        .font(.system(size: 11))
                        .foregroundStyle(HatiFormat.muted)
                }
                Spacer(minLength: 6)
                Text(HatiFormat.money(expense.amount))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HatiFormat.deepInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.vertical, 9)
            .padding(.trailing, 2)
        }
    }
}

// MARK: - Add / edit expense

struct BreakdownExpenseEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let breakdownId: String
    let expense: BreakdownExpenseRow?

    @State private var name = ""
    @State private var amountText = ""
    @State private var payerId = ""
    @State private var splitIds: Set<String> = []
    @State private var date = Date()
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var people: [ParticipantRow] { model.splitParticipants(for: breakdownId) }
    private var isEditing: Bool { expense != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Expense") {
                    TextField("What was it for? (e.g. Dinner)", text: $name)
                    HStack(spacing: 6) {
                        Text("₱").foregroundStyle(HatiFormat.muted)
                        TextField("Amount (PHP)", text: $amountText)
                            .keyboardType(.decimalPad)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                Section("Paid by") {
                    Picker("Paid by", selection: $payerId) {
                        Text("Choose…").tag("")
                        ForEach(people) { person in
                            Text(person.name).tag(person.id)
                        }
                    }
                }

                Section("Split among") {
                    HStack(spacing: 12) {
                        Button("Select all") { splitIds = Set(people.map { $0.id }) }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HatiFormat.green)
                            .buttonStyle(.plain)
                        Button("Clear") { splitIds = [] }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HatiFormat.muted)
                            .buttonStyle(.plain)
                        Spacer()
                    }
                    ForEach(people) { person in
                        Button {
                            if splitIds.contains(person.id) { splitIds.remove(person.id) } else { splitIds.insert(person.id) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: splitIds.contains(person.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(splitIds.contains(person.id) ? HatiFormat.green : HatiFormat.muted)
                                Text(person.name)
                                    .foregroundStyle(HatiFormat.deepInk)
                                Spacer()
                                if let cents = shareFor(person.id), splitIds.count > 1 {
                                    Text(HatiFormat.money(cents))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(HatiFormat.muted)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let amount = parsePesoAmount(amountText), splitIds.count > 1 {
                        Text(shareSummary(amount: amount))
                            .font(.system(size: 11))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }

                if people.count < 2 {
                    Section {
                        Text("Add at least two people in the breakdown to split an expense.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }

                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Edit expense" : "Add expense")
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
                if let expense {
                    name = expense.name
                    amountText = pesoInput(expense.amount)
                    payerId = expense.payer_id
                    splitIds = Set(expense.participant_ids)
                    date = HatiDate.date(from: expense.expense_date) ?? Date()
                } else {
                    payerId = people.first?.id ?? ""
                    splitIds = Set(people.map { $0.id })
                }
            }
        }
    }

    private func shareFor(_ participantId: String) -> Int? {
        guard let amount = parsePesoAmount(amountText) else { return nil }
        return SplitMath.shares(amount: amount, participantIds: Array(splitIds))[participantId]
    }

    private func shareSummary(amount: Int) -> String {
        let shares = SplitMath.shares(amount: amount, participantIds: Array(splitIds))
        let values = Set(shares.values)
        if values.count == 1, let each = values.first {
            return "Each of \(splitIds.count) pays \(HatiFormat.money(each)). Centavos are distributed evenly."
        }
        return "Centavos are distributed to the first people so the shares add up to \(HatiFormat.money(amount))."
    }

    private func save() async {
        errorText = nil
        guard let breakdown = model.breakdowns.first(where: { $0.id == breakdownId }) else {
            errorText = "This breakdown is no longer available."
            return
        }
        guard let amount = parsePesoAmount(amountText) else {
            errorText = "Enter an amount greater than zero."
            return
        }
        saving = true
        defer { saving = false }
        do {
            if let expense {
                try await model.updateBreakdownExpense(
                    expense,
                    in: breakdown,
                    name: name,
                    amountCentavos: amount,
                    payerId: payerId,
                    participantIds: Array(splitIds),
                    date: HatiDate.string(from: date)
                )
            } else {
                try await model.addBreakdownExpense(
                    to: breakdown,
                    name: name,
                    amountCentavos: amount,
                    payerId: payerId,
                    participantIds: Array(splitIds),
                    date: HatiDate.string(from: date)
                )
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Add / edit participant

struct BreakdownPersonSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let breakdownId: String
    let participant: ParticipantRow?

    @State private var name = ""
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isEditing: Bool { participant != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Person") {
                    TextField("Name", text: $name)
                }
                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Edit person" : "Add person")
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
                if let participant { name = participant.name }
            }
        }
    }

    private func save() async {
        errorText = nil
        guard let breakdown = model.breakdowns.first(where: { $0.id == breakdownId }) else {
            errorText = "This breakdown is no longer available."
            return
        }
        saving = true
        defer { saving = false }
        do {
            if let participant {
                try await model.renameSplitParticipant(participant, name: name)
            } else {
                try await model.addSplitParticipant(to: breakdown, name: name)
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Settlement

struct BreakdownSettlementView: View {
    @EnvironmentObject var model: AppModel
    let breakdownId: String
    @Environment(\.dismiss) private var dismiss

    private var breakdown: BreakdownRow? { model.breakdowns.first { $0.id == breakdownId } }
    private var totals: [SplitParticipantTotals] { model.splitTotals(for: breakdownId) }
    private var transfers: [SplitTransfer] { model.splitSettlements(for: breakdownId) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HatiPanel("SETTLEMENT", "Who owes whom") {
                        Text("Total expenses \(HatiFormat.money(model.splitTotal(for: breakdownId)))")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                        if transfers.isEmpty {
                            Text("Everyone is settled — no transfers needed.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(HatiFormat.deepInk)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(transfers.enumerated()), id: \.element.id) { index, transfer in
                                    HStack(spacing: 8) {
                                        Text("\(model.splitParticipantName(transfer.fromId)) pays \(model.splitParticipantName(transfer.toId))")
                                            .font(.system(size: 13))
                                            .foregroundStyle(HatiFormat.deepInk)
                                        Spacer()
                                        Text(HatiFormat.money(transfer.amount))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(HatiFormat.green)
                                    }
                                    .padding(.vertical, 9)
                                    if index < transfers.count - 1 {
                                        Divider().overlay(HatiFormat.line)
                                    }
                                }
                            }
                        }
                    }

                    HatiPanel("PER PERSON", "Paid · fair share · balance") {
                        if totals.isEmpty {
                            Text("Add people and expenses first.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(HatiFormat.muted)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(totals.enumerated()), id: \.element.id) { index, item in
                                    HStack(alignment: .center, spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(model.splitParticipantName(item.participantId))
                                                .font(.system(size: 13.5, weight: .medium))
                                                .foregroundStyle(HatiFormat.deepInk)
                                            Text("Paid \(HatiFormat.money(item.paid, decimals: false)) · share \(HatiFormat.money(item.share, decimals: false))")
                                                .font(.system(size: 11))
                                                .foregroundStyle(HatiFormat.muted)
                                        }
                                        Spacer(minLength: 6)
                                        Text(balanceLabel(item.balance))
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(balanceColor(item.balance))
                                    }
                                    .padding(.vertical, 9)
                                    if index < totals.count - 1 {
                                        Divider().overlay(HatiFormat.line)
                                    }
                                }
                            }
                        }
                    }

                    ShareLink(item: summaryText) {
                        HStack {
                            Text("Share summary")
                                .font(.system(size: 14, weight: .bold))
                            Spacer()
                            Image(systemName: "square.and.arrow.up").font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(HatiFormat.green)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
            .background(HatiFormat.cream.ignoresSafeArea())
            .navigationTitle("Settlement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(HatiFormat.green)
                }
            }
        }
    }

    private func balanceLabel(_ centavos: Int) -> String {
        if centavos == 0 { return "Settled" }
        return (centavos > 0 ? "+" : "-") + HatiFormat.money(abs(centavos))
    }

    private func balanceColor(_ centavos: Int) -> Color {
        if centavos > 0 { return HatiFormat.green }
        if centavos < 0 { return Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0) }
        return HatiFormat.muted
    }

    private var summaryText: String {
        var lines: [String] = []
        let title = breakdown.map { "\($0.name) — settlement" } ?? "Settlement"
        lines.append(title)
        lines.append("Total expenses: \(HatiFormat.money(model.splitTotal(for: breakdownId)))")
        lines.append("")
        for item in totals {
            lines.append("\(model.splitParticipantName(item.participantId)): paid \(HatiFormat.money(item.paid)) · share \(HatiFormat.money(item.share)) · balance \(balanceLabel(item.balance))")
        }
        lines.append("")
        if transfers.isEmpty {
            lines.append("Everyone is settled.")
        } else {
            lines.append("Transfers:")
            for transfer in transfers {
                lines.append("• \(model.splitParticipantName(transfer.fromId)) pays \(model.splitParticipantName(transfer.toId)) \(HatiFormat.money(transfer.amount))")
            }
        }
        return lines.joined(separator: "\n")
    }
}
