import SwiftUI

struct AddTransactionView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var type = "expense"
    @State private var amountText = ""
    @State private var category = ""
    @State private var date = Date()
    @State private var payment: PaymentChoice = .none
    @State private var note = ""
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        Text("Expense").tag("expense")
                        Text("Income").tag("income")
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 6) {
                        Text("₱")
                            .font(.system(size: 26, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.muted)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 28, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                    }
                }

                Section("Details") {
                    TextField("Category", text: $category)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.categorySuggestions.prefix(10), id: \.self) { item in
                                let selected = category.lowercased() == item.lowercased()
                                Button {
                                    category = item
                                } label: {
                                    Text(item)
                                        .font(.system(size: 12, weight: .medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(selected ? HatiFormat.green : Color(red: 0xf2 / 255.0, green: 0xf5 / 255.0, blue: 0xf0 / 255.0))
                                        .foregroundStyle(selected ? .white : HatiFormat.deepInk)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 0))

                    DatePicker("Date", selection: $date, displayedComponents: .date)

                    Picker("Paid with", selection: $payment) {
                        Text("Unassigned").tag(PaymentChoice.none)
                        ForEach(model.accounts) { account in
                            Text(account.name).tag(PaymentChoice.account(id: account.id, name: account.name))
                        }
                        ForEach(model.cards) { card in
                            Text("\(card.name) (card)").tag(PaymentChoice.card(id: card.id, name: card.name))
                        }
                    }

                    TextField("Note (optional)", text: $note)
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HatiFormat.cream)
            .navigationTitle("New transaction")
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
        let cleaned = amountText
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "₱", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Decimal(string: cleaned), value > 0 else {
            errorText = "Enter an amount greater than zero."
            return
        }
        var cents = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &cents, 0, .plain)
        let centavos = NSDecimalNumber(decimal: rounded).intValue

        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCategory.isEmpty else {
            errorText = "Enter a category."
            return
        }
        guard trimmedCategory.count <= 80 else {
            errorText = "Keep the category to 80 characters or fewer."
            return
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedNote.count <= 250 else {
            errorText = "Keep the note to 250 characters or fewer."
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"

        saving = true
        defer { saving = false }
        do {
            try await model.addTransaction(
                type: type,
                amountCentavos: centavos,
                category: trimmedCategory,
                date: formatter.string(from: date),
                payment: payment,
                note: trimmedNote
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
