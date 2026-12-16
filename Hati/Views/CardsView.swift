import SwiftUI

struct CardsSection: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editCard: CardRow?
    @State private var confirm: ConfirmRequest?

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
        .hatiConfirm($confirm)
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
