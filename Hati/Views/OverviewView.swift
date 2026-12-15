import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var model: AppModel
    @State private var showSignOutConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                HatiFormat.cream.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header

                        if let error = model.error {
                            errorBanner(error)
                        }

                        if let snap = model.snapshot {
                            netCard(snap)
                            HStack(spacing: 12) {
                                miniStat(
                                    title: "ACCOUNTS",
                                    value: HatiFormat.money(snap.accountsTotal, decimals: false),
                                    caption: snap.accounts.isEmpty ? "No accounts yet" : "\(snap.accounts.count) account\(snap.accounts.count == 1 ? "" : "s")"
                                )
                                miniStat(
                                    title: "AVAILABLE CREDIT",
                                    value: HatiFormat.money(snap.cards.reduce(0) { $0 + $1.available }, decimals: false),
                                    caption: snap.cards.isEmpty ? "No cards yet" : "\(snap.cards.count) card\(snap.cards.count == 1 ? "" : "s")"
                                )
                            }
                            if !snap.topCategories.isEmpty { categoriesPanel(snap) }
                            if !snap.accounts.isEmpty { accountsPanel(snap) }
                            if !snap.cards.isEmpty { cardsPanel(snap) }
                            if !snap.recent.isEmpty { recentPanel(snap) }
                        } else if model.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.top, 80)
                        } else {
                            emptyState
                        }

                        if model.isLoading && model.snapshot != nil {
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 32)
                }
                .refreshable { await model.refresh() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                if !model.didLoad { await model.refresh() }
            }
            .confirmationDialog("Sign out of Hati?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Task { await model.signOut() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            HatiLogoBadge(size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text("HATI BUDGET")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(HatiFormat.muted)
                Text(model.snapshot?.monthTitle ?? HatiFormat.monthTitle(HatiFormat.monthKey(Date())))
                    .font(.system(size: 25, weight: .regular, design: .serif))
                    .foregroundStyle(HatiFormat.deepInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HatiFormat.green)
                    .frame(width: 40, height: 40)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(HatiFormat.line, lineWidth: 1))
            }
            .accessibilityLabel("Refresh")
            Menu {
                if let email = model.session?.email {
                    Text(email)
                }
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Button(role: .destructive) {
                    showSignOutConfirm = true
                } label: {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HatiFormat.green)
                    .frame(width: 40, height: 40)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(HatiFormat.line, lineWidth: 1))
            }
            .accessibilityLabel("More")
        }
    }

    // MARK: Cards

    private func netCard(_ snap: HatiSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("NET THIS MONTH")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(HatiFormat.lightSage)
                Spacer()
                Text("\(snap.savingsRate)% saved")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HatiFormat.paleGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
            }

            Text(HatiFormat.signedMoney(snap.net))
                .font(.system(size: 40, weight: .regular, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)

            HStack(spacing: 26) {
                inlineStat(label: "INCOME", value: snap.income, dot: HatiFormat.sage)
                inlineStat(label: "EXPENSES", value: snap.expenses, dot: HatiFormat.amber)
            }

            HStack {
                Text("Updated \(HatiFormat.timeLabel(snap.generatedAt))")
                Spacer()
                Text("\(snap.txCount) transaction\(snap.txCount == 1 ? "" : "s")")
            }
            .font(.system(size: 11))
            .foregroundStyle(HatiFormat.lightSage.opacity(0.9))
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(HatiFormat.green)
        )
    }

    private func inlineStat(label: String, value: Int, dot: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(dot).frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.lightSage)
            }
            Text(HatiFormat.money(value, decimals: false))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func miniStat(title: String, value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(HatiFormat.muted)
            Text(value)
                .font(.system(size: 21, weight: .regular, design: .serif))
                .foregroundStyle(HatiFormat.deepInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(HatiFormat.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HatiFormat.line, lineWidth: 1))
    }

    // MARK: Panels

    private func panel<Content: View>(_ eyebrow: String, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(HatiFormat.muted)
                Text(title)
                    .font(.system(size: 21, weight: .regular, design: .serif))
                    .foregroundStyle(HatiFormat.deepInk)
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HatiFormat.line, lineWidth: 1))
    }

    private func categoriesPanel(_ snap: HatiSnapshot) -> some View {
        panel("THIS MONTH", "Where it goes") {
            VStack(spacing: 13) {
                ForEach(snap.topCategories) { item in
                    let share = snap.expenses > 0 ? min(1, Double(item.amount) / Double(snap.expenses)) : 0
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
                                Capsule()
                                    .fill(HatiFormat.sage)
                                    .frame(width: max(5, geo.size.width * share))
                            }
                        }
                        .frame(height: 7)
                    }
                }
            }
        }
    }

    private func accountsPanel(_ snap: HatiSnapshot) -> some View {
        panel("BALANCES", "Accounts") {
            VStack(spacing: 0) {
                ForEach(Array(snap.accounts.enumerated()), id: \.element.id) { index, account in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            HStack(spacing: 7) {
                                Text(account.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(HatiFormat.deepInk)
                                Text(typeLabel(account.type))
                                    .font(.system(size: 9, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(HatiFormat.muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color(red: 0xee / 255.0, green: 0xf2 / 255.0, blue: 0xed / 255.0))
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            Text(HatiFormat.money(account.balance))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(account.balance < 0 ? Color(red: 0xa3 / 255.0, green: 0x4f / 255.0, blue: 0x4f / 255.0) : HatiFormat.deepInk)
                        }
                        if let target = account.target, target > 0 {
                            let progress = max(0, min(1, Double(account.balance) / Double(target)))
                            VStack(alignment: .leading, spacing: 4) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color(red: 0xee / 255.0, green: 0xf2 / 255.0, blue: 0xed / 255.0))
                                        Capsule().fill(HatiFormat.sage).frame(width: max(4, geo.size.width * progress))
                                    }
                                }
                                .frame(height: 6)
                                Text("\(Int((progress * 100).rounded()))% of \(HatiFormat.money(target, decimals: false)) goal")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(HatiFormat.muted)
                            }
                        }
                    }
                    .padding(.vertical, 11)
                    if index < snap.accounts.count - 1 {
                        Divider().overlay(HatiFormat.line)
                    }
                }
            }
        }
    }

    private func cardsPanel(_ snap: HatiSnapshot) -> some View {
        panel("CREDIT", "Cards") {
            VStack(spacing: 0) {
                ForEach(Array(snap.cards.enumerated()), id: \.element.id) { index, card in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(card.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(HatiFormat.deepInk)
                            Spacer()
                            Text(HatiFormat.money(card.available))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(card.available < 0 ? Color(red: 0xa3 / 255.0, green: 0x4f / 255.0, blue: 0x4f / 255.0) : HatiFormat.green)
                        }
                        Text("available of \(HatiFormat.money(card.limit, decimals: false)) limit")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HatiFormat.muted)
                    }
                    .padding(.vertical, 11)
                    if index < snap.cards.count - 1 {
                        Divider().overlay(HatiFormat.line)
                    }
                }
            }
        }
    }

    private func recentPanel(_ snap: HatiSnapshot) -> some View {
        panel("LATEST ACTIVITY", "Recent") {
            VStack(spacing: 12) {
                ForEach(snap.recent) { item in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(item.type == "income" ? HatiFormat.sage.opacity(0.18) : HatiFormat.amber.opacity(0.18))
                                .frame(width: 32, height: 32)
                            Image(systemName: item.type == "income" ? "arrow.down.left" : "arrow.up.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(item.type == "income" ? HatiFormat.green : Color(red: 0x8a / 255.0, green: 0x5c / 255.0, blue: 0x24 / 255.0))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.category.isEmpty ? "Uncategorized" : item.category)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(HatiFormat.deepInk)
                            Text(compactSubtitle(item))
                                .font(.system(size: 11.5))
                                .foregroundStyle(HatiFormat.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text((item.type == "income" ? "+" : "−") + HatiFormat.money(item.amount))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(item.type == "income" ? HatiFormat.green : HatiFormat.deepInk)
                    }
                }
            }
        }
    }

    private func compactSubtitle(_ item: TxSnapshot) -> String {
        var parts = [HatiFormat.dayLabel(item.date)]
        if !item.account.isEmpty { parts.append(item.account) }
        if !item.note.isEmpty { parts.append(item.note) }
        return parts.joined(separator: " · ")
    }

    private func typeLabel(_ type: String) -> String {
        switch type {
        case "cash": return "CASH"
        case "ewallet": return "E-WALLET"
        case "bank": return "BANK"
        case "savings": return "SAVINGS"
        default: return type.uppercased()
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
            Text("Pull to refresh, or add your first transaction from the Transactions tab.")
                .font(.system(size: 13))
                .foregroundStyle(HatiFormat.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private func errorBanner(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12.5))
            .foregroundStyle(Color(red: 0x73 / 255.0, green: 0x5c / 255.0, blue: 0x31 / 255.0))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0xff / 255.0, green: 0xf5 / 255.0, blue: 0xde / 255.0))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0xea / 255.0, green: 0xd9 / 255.0, blue: 0xae / 255.0), lineWidth: 1))
    }
}
