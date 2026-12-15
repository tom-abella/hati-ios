import SwiftUI

struct ForecastItem: Identifiable {
    let id: String
    let date: String
    let kind: String
    let name: String
    let amount: Int
}

struct PlanSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editPlan: PlanRow?
    @State private var payingPlan: PlanRow?
    @State private var confirm: ConfirmRequest?

    private var bills: [PlanRow] { model.activePlans.filter { $0.kind == "bill" }.sorted { $0.next_date < $1.next_date } }
    private var salaries: [PlanRow] { model.activePlans.filter { $0.kind == "income" }.sorted { $0.next_date < $1.next_date } }

    private var forecast: [ForecastItem] {
        let today = HatiDate.today()
        let through = HatiDate.addDays(today, 30)
        var items: [ForecastItem] = []
        for plan in model.activePlans where !plan.paused {
            let dates = HatiRecurrence.forecastOccurrences(PlanSchedule(plan: plan), from: today, throughDate: through)
            for date in dates {
                items.append(ForecastItem(id: "\(plan.id)-\(date)", date: date, kind: plan.kind, name: plan.name, amount: plan.amount))
            }
        }
        return items.sorted { left, right in
            left.date == right.date ? left.name < right.name : left.date < right.date
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.error {
                    HatiErrorBanner(message: error)
                }

                HatiPanel("PLAN AHEAD", "Recurring plans") {
                    Text("Bills add an expense only when you confirm them. Salary posts automatically on or after its cutoff date. Bills can also schedule a local alert.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                        .lineSpacing(2)
                    Button {
                        showAdd = true
                    } label: {
                        HStack {
                            Text("Add a plan")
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

                HatiPanel("NEXT 30 DAYS", "Expected money flow") {
                    if forecast.isEmpty {
                        Text("Nothing scheduled. Add a bill or salary plan above.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HatiFormat.muted)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(forecast.enumerated()), id: \.element.id) { index, item in
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(HatiFormat.deepInk)
                                        Text("\(HatiFormat.dayLabel(item.date)) · \(item.kind == "income" ? "Salary" : "Bill")")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(HatiFormat.muted)
                                    }
                                    Spacer()
                                    Text((item.kind == "income" ? "+" : "−") + HatiFormat.money(item.amount, decimals: false))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(item.kind == "income" ? HatiFormat.green : HatiFormat.deepInk)
                                }
                                .padding(.vertical, 9)
                                if index < forecast.count - 1 {
                                    Divider().overlay(HatiFormat.line)
                                }
                            }
                        }
                    }
                }

                planList(eyebrow: "BILLS", title: "Bills", items: bills, empty: "No bills yet. Add one with the button above.")
                planList(eyebrow: "SALARY", title: "Salary plans", items: salaries, empty: "No salary plans yet.")
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showAdd) {
            PlanEditorView(plan: nil).environmentObject(model)
        }
        .sheet(item: $editPlan) { plan in
            PlanEditorView(plan: plan).environmentObject(model)
        }
        .sheet(item: $payingPlan) { plan in
            PayBillView(plan: plan).environmentObject(model)
        }
        .hatiConfirm($confirm)
    }

    private func planList(eyebrow: String, title: String, items: [PlanRow], empty: String) -> some View {
        HatiPanel(eyebrow, title) {
            if items.isEmpty {
                Text(empty)
                    .font(.system(size: 12.5))
                    .foregroundStyle(HatiFormat.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, plan in
                        HatiSwipeRow(
                            actions: [
                                HatiSwipeAction(
                                    title: plan.paused ? "Resume" : "Pause",
                                    icon: plan.paused ? "play.fill" : "pause.fill",
                                    color: Color(red: 0x53 / 255.0, green: 0x66 / 255.0, blue: 0x5a / 255.0)
                                ) {
                                    Task { await model.togglePlanPause(plan) }
                                },
                                HatiSwipeAction(
                                    title: "Delete",
                                    icon: "trash",
                                    color: Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0)
                                ) {
                                    confirm = ConfirmRequest(
                                        title: "Delete \(plan.name)?",
                                        message: "Existing transactions will be kept.",
                                        actionTitle: "Delete",
                                        action: { Task { await model.deletePlan(plan) } }
                                    )
                                },
                            ],
                            onTap: { editPlan = plan }
                        ) {
                            planRow(plan)
                                .padding(.vertical, 10)
                                .padding(.trailing, 2)
                        }
                        if index < items.count - 1 {
                            Divider().overlay(HatiFormat.line)
                        }
                    }
                }
                Text("Swipe left for Pause / Delete, or tap a plan to edit it.")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.muted)
            }
        }
    }

    private func planRow(_ plan: PlanRow) -> some View {
        let today = HatiDate.today()
        let overdue = plan.kind == "bill" && !plan.paused && plan.next_date < today
        let status = plan.paused ? "Paused" : overdue ? "Overdue" : plan.next_date == today ? "Today" : "Upcoming"
        let funding: String = {
            if let cardId = plan.card_id, !cardId.isEmpty { return model.cardName(cardId) }
            if let accountId = plan.account_id, !accountId.isEmpty { return model.accountName(accountId) }
            return "No funding source"
        }()
        let schedule = HatiRecurrence.scheduleLabel(frequency: plan.frequency, dayOne: plan.day_one, dayTwo: plan.day_two, weekday: plan.weekday)
        let alertLine: String = {
            if plan.kind == "income" { return plan.auto_post ? "Auto-post on" : "Auto-post off" }
            if let time = plan.send_time, !time.isEmpty { return "Alert \(time)" }
            return "No alert"
        }()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(plan.name)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(HatiFormat.deepInk)
                        TypeBadge(text: plan.kind == "income" ? "Salary" : "Bill")
                    }
                    Text("\(schedule) · Next \(HatiFormat.dayLabel(plan.next_date)) · \(status)\(plan.end_date != nil ? " · Ends \(HatiFormat.dayLabel(plan.end_date ?? ""))" : "")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                    Text("\(funding) · \(alertLine)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HatiFormat.muted)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(HatiFormat.money(plan.amount))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HatiFormat.deepInk)
                    Text(plan.kind == "income" ? "Income" : "Bill")
                        .font(.system(size: 11))
                        .foregroundStyle(HatiFormat.muted)
                }
            }
            if overdue {
                Text("This occurrence is overdue.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(red: 0x8a / 255.0, green: 0x6a / 255.0, blue: 0x33 / 255.0))
            }
            HStack(spacing: 8) {
                if plan.kind == "bill" {
                    HatiActionChip(
                        title: plan.paused ? "Resume" : "Mark paid",
                        icon: plan.paused ? "play.fill" : "checkmark",
                        primary: !plan.paused
                    ) {
                        if plan.paused { Task { await model.togglePlanPause(plan) } } else { payingPlan = plan }
                    }
                }
                HatiActionChip(title: "Skip", icon: "forward.end") {
                    Task { await model.skipPlan(plan) }
                }
                HatiActionChip(title: "Edit", icon: "pencil") {
                    editPlan = plan
                }
            }
        }
    }
}

// MARK: - Add / edit plan

struct PlanEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let plan: PlanRow?

    @State private var kind = "bill"
    @State private var name = ""
    @State private var amountText = ""
    @State private var category = "Bill"
    @State private var frequency = "monthly"
    @State private var dayOne = 1
    @State private var dayTwo = 31
    @State private var weekday = 1
    @State private var startDate = Date()
    @State private var hasEndDate = false
    @State private var endDate = Date()
    @State private var funding = "account"
    @State private var accountId = ""
    @State private var cardId = ""
    @State private var hasAlert = false
    @State private var alertTime = Date()
    @State private var autoPost = false
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isEditing: Bool { plan != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") {
                    Picker("Type", selection: $kind) {
                        Text("Bill").tag("bill")
                        Text("Salary").tag("income")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, newValue in
                        if newValue == "income" {
                            category = "Salary"
                            funding = "account"
                        } else if category == "Salary" {
                            category = "Bill"
                        }
                    }
                    TextField(kind == "income" ? "Name (e.g. Salary)" : "Name (e.g. Internet)", text: $name)
                    HStack(spacing: 6) {
                        Text("₱").foregroundStyle(HatiFormat.muted)
                        TextField("0.00", text: $amountText).keyboardType(.decimalPad)
                    }
                    TextField("Category", text: $category)
                }

                Section("Schedule") {
                    DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                    Toggle("End date", isOn: $hasEndDate)
                    if hasEndDate {
                        DatePicker("Ends", selection: $endDate, displayedComponents: .date)
                    }
                    Picker("Frequency", selection: $frequency) {
                        Text("Monthly").tag("monthly")
                        Text("Twice a month").tag("semimonthly")
                        Text("Weekly").tag("weekly")
                    }
                    if frequency == "weekly" {
                        Picker("Weekday", selection: $weekday) {
                            ForEach(0..<7, id: \.self) { index in
                                Text(HatiRecurrence.weekdays[index]).tag(index)
                            }
                        }
                    } else {
                        Stepper("\(frequency == "semimonthly" ? "First day" : "Day of month"): \(dayOne)", value: $dayOne, in: 1...31)
                        if frequency == "semimonthly" {
                            Stepper("Second day: \(dayTwo == 31 ? "last day" : "\(dayTwo)")", value: $dayTwo, in: 1...31)
                        }
                    }
                }

                Section("Funding") {
                    if kind == "bill" {
                        Picker("Paid from", selection: $funding) {
                            Text("Account").tag("account")
                            Text("Credit card").tag("card")
                        }
                        .pickerStyle(.segmented)
                    }
                    if kind == "income" || funding == "account" {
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
                    if kind == "income" {
                        Toggle("Post salary automatically", isOn: $autoPost)
                    } else {
                        Toggle("Alert on the due date", isOn: $hasAlert)
                        if hasAlert {
                            DatePicker("Alert time (Manila)", selection: $alertTime, displayedComponents: .hourAndMinute)
                        }
                    }
                }

                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle(isEditing ? "Edit plan" : "Add a plan")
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
                if !loaded {
                    loaded = true
                    load()
                }
            }
        }
    }

    private func load() {
        guard let plan else { return }
        kind = plan.kind
        name = plan.name
        amountText = pesoInput(plan.amount)
        category = plan.category
        frequency = plan.frequency
        dayOne = plan.day_one
        dayTwo = plan.day_two > 0 ? plan.day_two : 31
        weekday = plan.weekday ?? 1
        startDate = HatiDate.date(from: plan.start_date) ?? Date()
        if let end = plan.end_date, let date = HatiDate.date(from: end) {
            hasEndDate = true
            endDate = date
        }
        if let card = plan.card_id, !card.isEmpty {
            funding = "card"
            cardId = card
        } else if let account = plan.account_id, !account.isEmpty {
            funding = "account"
            accountId = account
        }
        if let time = plan.send_time, time.count == 5, let date = HatiDate.manilaDateTime(date: plan.next_date, time: time) {
            hasAlert = true
            alertTime = date
        }
        autoPost = plan.auto_post
    }

    private func save() async {
        errorText = nil
        guard let centavos = parsePesoAmount(amountText) else {
            errorText = "Enter an amount greater than zero."
            return
        }
        var values = PlanValues()
        values.kind = kind
        values.name = name
        values.amountCentavos = centavos
        values.category = category
        values.frequency = frequency
        values.dayOne = dayOne
        values.dayTwo = dayTwo
        values.weekday = frequency == "weekly" ? weekday : nil
        values.startDate = HatiDate.string(from: startDate)
        values.endDate = hasEndDate ? HatiDate.string(from: endDate) : ""
        if kind == "income" {
            values.accountId = accountId
            values.cardId = ""
            values.sendTime = ""
            values.autoPost = autoPost
        } else {
            values.accountId = funding == "account" ? accountId : ""
            values.cardId = funding == "card" ? cardId : ""
            values.sendTime = hasAlert ? HatiDate.manilaTime24(alertTime) : ""
            values.autoPost = false
        }
        saving = true
        defer { saving = false }
        do {
            if let plan {
                try await model.updatePlan(plan, values: values)
            } else {
                try await model.addPlan(values)
            }
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Record a bill payment

struct PayBillView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let plan: PlanRow

    @State private var amountText: String
    @State private var date = Date()
    @State private var note: String
    @State private var saving = false
    @State private var errorText: String?

    init(plan: PlanRow) {
        self.plan = plan
        _amountText = State(initialValue: pesoInput(plan.amount))
        _note = State(initialValue: plan.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Due \(HatiFormat.dayLabel(plan.next_date)). Change the payment date if you paid on a different day.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HatiFormat.muted)
                    TextField("Amount (PHP)", text: $amountText)
                        .keyboardType(.decimalPad)
                    DatePicker("Payment date", selection: $date, displayedComponents: .date)
                    TextField("Note (optional)", text: $note)
                }
                if let errorText {
                    Section { HatiErrorText(message: errorText) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle("Record \(plan.name)")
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
                            Text("Record").bold().foregroundStyle(HatiFormat.green)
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
        saving = true
        defer { saving = false }
        do {
            try await model.payBill(plan, amountCentavos: centavos, date: HatiDate.string(from: date), note: note)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
