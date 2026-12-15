import SwiftUI

struct RemindersSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editReminder: ReminderRow?
    @State private var statementReminder: ReminderRow?
    @State private var confirm: ConfirmRequest?
    @State private var busyId: String?

    private var sorted: [ReminderRow] {
        model.activeReminders.sorted { ($0.due_date ?? "") < ($1.due_date ?? "") }
    }

    private var dueCount: Int { model.dueReminderCount }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                HatiPanel("PAYMENT CHECKLIST", "Remind me") {
                    Text("Reminders sync to your account. Add a notification time for an alert on the due date (Asia/Manila).")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                        .lineSpacing(2)

                    HStack(spacing: 10) {
                        Image(systemName: model.notificationsEnabled ? "bell.badge.fill" : "bell")
                            .foregroundStyle(HatiFormat.green)
                        Text(model.notificationsEnabled ? "Bill alerts are on for this iPhone." : "Turn on alerts for reminders and bills with a notify time.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.deepInk)
                        Spacer()
                        if !model.notificationsEnabled {
                            Button("Enable") { Task { await model.enableNotifications() } }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(HatiFormat.green)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                    .background(Color(red: 0xf7 / 255.0, green: 0xf9 / 255.0, blue: 0xf4 / 255.0))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    if dueCount > 0 {
                        NoticeBanner(message: "\(dueCount) payment\(dueCount == 1 ? "" : "s") due or overdue. Review your checklist below.")
                    }

                    Button {
                        showAdd = true
                    } label: {
                        HStack {
                            Text("Add reminder")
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

                if sorted.isEmpty {
                    HatiPanel("UPCOMING PAYMENTS", "Reminders") {
                        Text("No reminders yet. Add a bill or a card payment due date above.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                } else {
                    ForEach(grouped) { group in
                        HatiPanel(group.eyebrow, group.title) {
                            VStack(spacing: 0) {
                                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, reminder in
                                    reminderSwipeRow(reminder)
                                    if index < group.items.count - 1 {
                                        Divider().overlay(HatiFormat.line)
                                    }
                                }
                            }
                        }
                    }
                    Text("Swipe left for Edit / Delete, or tap a reminder to edit it.")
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
            ReminderEditorView(reminder: nil).environmentObject(model)
        }
        .sheet(item: $editReminder) { reminder in
            ReminderEditorView(reminder: reminder).environmentObject(model)
        }
        .sheet(item: $statementReminder) { reminder in
            StatementReviewView(reminder: reminder).environmentObject(model)
        }
        .hatiConfirm($confirm)
    }

    private struct ReminderMonthGroup: Identifiable {
        let id: String
        let eyebrow: String
        let title: String
        let items: [ReminderRow]
    }

    /// Splits reminders into this month (including any overdue from earlier months) and next month / later.
    private var grouped: [ReminderMonthGroup] {
        let current = HatiDate.monthKey()
        let next = HatiDate.shiftMonth(current, by: 1)
        let all = model.activeReminders.sorted { ($0.due_date ?? "") < ($1.due_date ?? "") }
        var currentMonth: [ReminderRow] = []
        var nextMonth: [ReminderRow] = []
        var later: [ReminderRow] = []
        for reminder in all {
            let prefix = String((reminder.due_date ?? "").prefix(7))
            if prefix <= current {
                currentMonth.append(reminder)
            } else if prefix == next {
                nextMonth.append(reminder)
            } else {
                later.append(reminder)
            }
        }
        var groups: [ReminderMonthGroup] = []
        if !currentMonth.isEmpty {
            groups.append(ReminderMonthGroup(
                id: "current",
                eyebrow: "THIS MONTH · \(HatiFormat.monthTitle(current).uppercased())",
                title: "\(currentMonth.count) due this month",
                items: currentMonth
            ))
        }
        if !nextMonth.isEmpty {
            groups.append(ReminderMonthGroup(
                id: "next",
                eyebrow: "NEXT MONTH · \(HatiFormat.monthTitle(next).uppercased())",
                title: "\(nextMonth.count) due next month",
                items: nextMonth
            ))
        }
        if !later.isEmpty {
            groups.append(ReminderMonthGroup(
                id: "later",
                eyebrow: "LATER",
                title: "\(later.count) upcoming later",
                items: later
            ))
        }
        return groups
    }

    private func reminderSwipeRow(_ reminder: ReminderRow) -> some View {
        HatiSwipeRow(
            actions: [
                HatiSwipeAction(title: "Edit", icon: "pencil", color: HatiFormat.green) {
                    editReminder = reminder
                },
                HatiSwipeAction(
                    title: "Delete",
                    icon: "trash",
                    color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                ) {
                    let willReplenish = reminder.paid && !(reminder.card_id ?? "").isEmpty
                    confirm = ConfirmRequest(
                        title: "Delete \(reminder.title)?",
                        message: willReplenish ? "Its payment will no longer replenish the card balance." : "",
                        actionTitle: "Delete",
                        action: { Task { await model.deleteReminder(reminder) } }
                    )
                },
            ],
            onTap: { editReminder = reminder }
        ) {
            reminderRow(reminder)
                .padding(.vertical, 10)
                .padding(.trailing, 2)
        }
    }

    private func reminderRow(_ reminder: ReminderRow) -> some View {
        let status = model.reminderStatus(reminder)
        let statusColor: Color = status == "Paid" ? HatiFormat.green : status == "Overdue" ? Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0) : HatiFormat.muted
        let cardId = reminder.card_id ?? ""
        let hasCard = !cardId.isEmpty
        var meta: [String] = [HatiFormat.dayLabel(reminder.due_date ?? "")]
        if model.isMonthlyReminder(reminder) {
            meta.append("Monthly")
        }
        if let sendAt = HatiDate.parseISO(reminder.send_at) {
            meta.append("alert \(HatiDate.manilaTimeLabel(sendAt))")
        }
        if hasCard {
            meta.append(model.cardName(cardId))
            meta.append(HatiFormat.money(reminder.amount ?? 0))
        }
        let isBusy = busyId == reminder.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(reminder.title)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(HatiFormat.deepInk)
                        Text(status.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(statusColor)
                    }
                    Text(meta.joined(separator: " · "))
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                    if let statement = reminder.statement_closing_date, !statement.isEmpty {
                        Text("Statement closes \(HatiFormat.dayLabel(statement))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                }
                Spacer(minLength: 6)
                if isBusy {
                    ProgressView()
                }
            }
            HStack(spacing: 8) {
                HatiActionChip(
                    title: reminder.paid ? "Undo payment" : "Mark paid",
                    icon: reminder.paid ? "arrow.uturn.backward" : "checkmark",
                    primary: !reminder.paid
                ) {
                    markPaid(reminder)
                }
                HatiActionChip(title: "Edit", icon: "pencil") {
                    editReminder = reminder
                }
            }
        }
    }

    private func markPaid(_ reminder: ReminderRow) {
        // Paying a card reminder with a statement closing date asks which purchases were covered.
        if !reminder.paid, let cardId = reminder.card_id, !cardId.isEmpty,
           let statement = reminder.statement_closing_date, !statement.isEmpty {
            statementReminder = reminder
            return
        }
        busyId = reminder.id
        Task {
            defer { busyId = nil }
            do {
                try await model.toggleReminderPaid(reminder)
            } catch {
                model.report(error)
            }
        }
    }
}

// MARK: - Add / edit reminder

struct ReminderEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let reminder: ReminderRow?

    @State private var title = ""
    @State private var dueDate = Date()
    @State private var hasNotify = false
    @State private var notifyTime = ReminderEditorView.defaultTime
    @State private var repeatMonthly = false
    @State private var cardId = ""
    @State private var amountText = ""
    @State private var hasStatement = false
    @State private var statementDate = Date()
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private static var defaultTime: Date {
        var comps = DateComponents()
        comps.hour = 9
        comps.minute = 0
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Manila") ?? .current
        return cal.date(from: comps) ?? Date()
    }

    private var isEditing: Bool { reminder != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Payment") {
                    TextField("Payment name (e.g. Internet bill)", text: $title)
                    DatePicker("Due date", selection: $dueDate, displayedComponents: .date)
                }

                Section("Alert") {
                    Toggle("Notify me (Asia/Manila)", isOn: $hasNotify)
                    if hasNotify {
                        DatePicker("Notification time", selection: $notifyTime, displayedComponents: .hourAndMinute)
                    }
                }

                Section("Repeat") {
                    Toggle("Repeat every month", isOn: $repeatMonthly)
                    Text("Marking it paid switches the button to Undo payment and moves the due date to next month (same day). When that month starts, it resets to unpaid for the new month. Undo payment brings back the previous due date.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                }

                Section("Credit card (optional)") {
                    Picker("Credit card", selection: $cardId) {
                        Text("No credit card").tag("")
                        ForEach(model.activeCards) { card in
                            Text(card.name).tag(card.id)
                        }
                    }
                    if !cardId.isEmpty {
                        HStack(spacing: 6) {
                            Text("₱").foregroundStyle(HatiFormat.muted)
                            TextField("Card payment amount (PHP)", text: $amountText).keyboardType(.decimalPad)
                        }
                        Toggle("Statement closing date", isOn: $hasStatement)
                        if hasStatement {
                            DatePicker("Statement closing date", selection: $statementDate, displayedComponents: .date)
                        }
                        Text("Statement closing date is required when paying a shared (supplementary) card.")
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
            .navigationTitle(isEditing ? "Edit reminder" : "Add reminder")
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
                load()
            }
        }
    }

    private func load() {
        guard let reminder else { return }
        title = reminder.title
        dueDate = HatiDate.date(from: reminder.due_date ?? "") ?? Date()
        if let sendAt = HatiDate.parseISO(reminder.send_at) {
            hasNotify = true
            notifyTime = sendAt
        }
        repeatMonthly = model.isMonthlyReminder(reminder)
        cardId = reminder.card_id ?? ""
        if let amount = reminder.amount, amount > 0 { amountText = pesoInput(amount) }
        if let statement = reminder.statement_closing_date, !statement.isEmpty, let date = HatiDate.date(from: statement) {
            hasStatement = true
            statementDate = date
        }
    }

    private func save() async {
        errorText = nil
        let card = model.activeCards.first { $0.id == cardId }
        var amount = 0
        if card != nil && !amountText.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let parsed = parsePesoAmount(amountText) else {
                errorText = "Enter a valid card payment amount."
                return
            }
            amount = parsed
        }
        let notifyTimeString = hasNotify ? HatiDate.manilaTime24(notifyTime) : ""
        let statementString = (card != nil && hasStatement) ? HatiDate.string(from: statementDate) : ""
        saving = true
        defer { saving = false }
        do {
            if let reminder {
                try await model.updateReminder(
                    reminder,
                    title: title,
                    dueDate: HatiDate.string(from: dueDate),
                    notifyTime: notifyTimeString,
                    card: card,
                    amountCentavos: amount,
                    statementDate: statementString,
                    repeatMonthly: repeatMonthly
                )
            } else {
                try await model.addReminder(
                    title: title,
                    dueDate: HatiDate.string(from: dueDate),
                    notifyTime: notifyTimeString,
                    card: card,
                    amountCentavos: amount,
                    statementDate: statementString,
                    repeatMonthly: repeatMonthly
                )
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Statement payment review

struct StatementReviewView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let reminder: ReminderRow

    @State private var selected: Set<String> = []
    @State private var saving = false
    @State private var errorText: String?

    private var candidates: [TxRow] {
        model.statementCandidates(cardId: reminder.card_id ?? "", closingDate: reminder.statement_closing_date ?? "")
    }

    private var selectedTotal: Int {
        candidates.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Select only purchases included in this bill. Earlier payments may not have recorded which purchases they covered. Later purchases remain outstanding.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                    Text("Payment: \(HatiFormat.money(reminder.amount ?? 0)) · Closing date: \(HatiFormat.dayLabel(reminder.statement_closing_date ?? ""))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(HatiFormat.deepInk)
                }

                Section {
                    if candidates.isEmpty {
                        Text("No unallocated purchases on this card up to the closing date.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                    } else {
                        Button("Select all listed") { selected = Set(candidates.map { $0.id }) }
                            .foregroundStyle(HatiFormat.green)
                        Button("Clear selection") { selected = [] }
                            .foregroundStyle(HatiFormat.green)
                        ForEach(candidates) { tx in
                            Button {
                                if selected.contains(tx.id) { selected.remove(tx.id) } else { selected.insert(tx.id) }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: selected.contains(tx.id) ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(selected.contains(tx.id) ? HatiFormat.green : HatiFormat.muted)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(HatiFormat.dayLabel(tx.date)) · \(tx.category.isEmpty ? "Uncategorized" : tx.category)")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(HatiFormat.deepInk)
                                        if let note = tx.note, !note.isEmpty {
                                            Text(note)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(HatiFormat.muted)
                                        }
                                    }
                                    Spacer()
                                    Text(HatiFormat.money(tx.amount))
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(HatiFormat.deepInk)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Text("Selected: \(HatiFormat.money(selectedTotal)). Only selected recorded purchases replenish estimated credit.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                    if selectedTotal > (reminder.amount ?? 0) {
                        HatiErrorText(message: "Selected purchases exceed the payment amount.")
                    }
                    if let errorText {
                        HatiErrorText(message: errorText)
                    }
                    Button {
                        Task { await confirm() }
                    } label: {
                        HStack {
                            Spacer()
                            if saving {
                                ProgressView()
                            } else {
                                Text("Confirm payment")
                                    .font(.system(size: 14, weight: .bold))
                            }
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(.vertical, 13)
                        .background(HatiFormat.green)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(saving || selectedTotal > (reminder.amount ?? 0))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle("Review statement payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(HatiFormat.green)
                }
            }
        }
    }

    private func confirm() async {
        errorText = nil
        let ids = candidates.filter { selected.contains($0.id) }.map { $0.id }
        if selectedTotal > (reminder.amount ?? 0) {
            errorText = "Selected purchases exceed the payment amount."
            return
        }
        saving = true
        defer { saving = false }
        do {
            try await model.toggleReminderPaid(reminder, primaryIds: ids)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
