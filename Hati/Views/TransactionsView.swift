import SwiftUI

struct TransactionsView: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var showSignOutConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                HatiFormat.cream.ignoresSafeArea()
                if model.transactions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 34))
                            .foregroundStyle(HatiFormat.sage)
                        Text(model.isLoading ? "Loading transactions…" : "No transactions yet")
                            .font(.system(size: 20, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                        if !model.isLoading {
                            Text("Tap + to record your first income or expense.")
                                .font(.system(size: 13))
                                .foregroundStyle(HatiFormat.muted)
                        }
                        if let error = model.error {
                            Text(error)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else {
                    List {
                        if let error = model.error {
                            Text(error)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0))
                                .listRowBackground(Color(red: 0xff / 255.0, green: 0xf5 / 255.0, blue: 0xde / 255.0))
                        }
                        ForEach(model.transactions) { tx in
                            TransactionRow(tx: tx)
                                .listRowBackground(Color.white)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        Task { await model.deleteTransaction(tx) }
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable { await model.refresh() }
                }
            }
            .navigationTitle("Transactions")
            .toolbarBackground(HatiFormat.cream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSignOutConfirm = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .foregroundStyle(HatiFormat.green)
                    }
                    .accessibilityLabel("Account")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(HatiFormat.green)
                    }
                    .accessibilityLabel("Add transaction")
                }
            }
            .sheet(isPresented: $showAdd) {
                AddTransactionView()
                    .environmentObject(model)
            }
            .task {
                if !model.didLoad { await model.refresh() }
            }
            .confirmationDialog("Sign out of Hati?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Task { await model.signOut() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

struct TransactionRow: View {
    let tx: TxRow

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tx.type == "income" ? HatiFormat.sage.opacity(0.18) : HatiFormat.amber.opacity(0.18))
                    .frame(width: 36, height: 36)
                Image(systemName: tx.type == "income" ? "arrow.down.left" : "arrow.up.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tx.type == "income" ? HatiFormat.green : Color(red: 0x8a / 255.0, green: 0x5c / 255.0, blue: 0x24 / 255.0))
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
                .foregroundStyle(tx.type == "income" ? HatiFormat.green : HatiFormat.deepInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        var parts = [HatiFormat.dayLabel(tx.date)]
        if let account = tx.account, !account.isEmpty { parts.append(account) }
        if let note = tx.note, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}
