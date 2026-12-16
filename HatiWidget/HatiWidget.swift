import WidgetKit
import SwiftUI

struct HatiEntry: TimelineEntry {
    let date: Date
    let snapshot: HatiSnapshot?
    let hasSession: Bool
}

struct HatiProvider: TimelineProvider {
    func placeholder(in context: Context) -> HatiEntry {
        HatiEntry(date: Date(), snapshot: .preview, hasSession: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (HatiEntry) -> Void) {
        if context.isPreview {
            completion(HatiEntry(date: Date(), snapshot: HatiStore.snapshot() ?? .preview, hasSession: true))
            return
        }
        Task { completion(await HatiProvider.loadEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HatiEntry>) -> Void) {
        Task {
            let entry = await HatiProvider.loadEntry()
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    static func loadEntry() async -> HatiEntry {
        var snapshot = HatiStore.snapshot()
        var hasSession = HatiStore.session() != nil
        // While changes are waiting to sync, keep showing the on-device snapshot.
        if !HatiStore.pendingOps().isEmpty {
            return HatiEntry(date: Date(), snapshot: snapshot, hasSession: hasSession)
        }
        if let session = HatiStore.session() {
            do {
                let (data, active) = try await HatiAPI().loadAll(session: session)
                HatiStore.save(session: active)
                let fresh = HatiBuilder.snapshot(from: data)
                HatiStore.save(fresh)
                snapshot = fresh
                hasSession = true
            } catch let error as HatiAPIError where error.message.lowercased().contains("sign in again") {
                HatiStore.clearSession()
                hasSession = false
            } catch {
                hasSession = true
            }
        }
        return HatiEntry(date: Date(), snapshot: snapshot, hasSession: hasSession)
    }
}

/// The small Hati logo doubles as a "secret" button: tapping it toggles hidden amounts on all
/// widgets (privacy mask "₱••••"); tap again to reveal. A plain deep link (not an App Intent
/// button) so it also works when the widget is placed inside a Home Screen widget stack.
private struct HatiSecretLogo: View {
    let size: CGFloat

    var body: some View {
        #if canImport(UIKit)
        Link(destination: HatiLink.privacyToggle) {
            HatiMark(size: size, color: HatiFormat.paleGreen)
        }
        #else
        HatiMark(size: size, color: HatiFormat.paleGreen)
        #endif
    }
}

// MARK: - Widget view

struct HatiWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HatiEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemMedium:
                    HatiMediumTabsView(snapshot: snapshot)
                case .systemLarge:
                    HatiLargeView(snapshot: snapshot)
                default:
                    HatiSmallView(snapshot: snapshot)
                        .widgetURL(HatiLink.tab("overview"))
                }
            } else {
                HatiEmptyWidgetView(hasSession: entry.hasSession)
            }
        }
        .containerBackground(for: .widget) {
            HatiFormat.green
        }
    }
}

private extension HatiSnapshot {
    var availableCreditTotal: Int { cards.reduce(0) { $0 + $1.available } }
    var nextReminder: ReminderSnapshot? { reminders?.first(where: { !$0.paid }) ?? reminders?.first }
}

private struct MiniStat: View {
    let label: String
    let value: Int
    let dot: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(dot).frame(width: 5, height: 5)
                Text(label)
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(HatiFormat.lightSage)
            }
            Text(HatiPrivacy.money(value, decimals: false))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }
}

private struct HatiWidgetHeader: View {
    let snapshot: HatiSnapshot
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            HatiSecretLogo(size: 11)
            Text(compact ? "HATI · \(HatiFormat.shortMonth(snapshot.month))" : "HATI · \(snapshot.monthTitle.uppercased())")
                .font(.system(size: 8.5, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(HatiFormat.paleGreen)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Spacer(minLength: 4)
            if let due = snapshot.dueCount, due > 0 {
                Text("\(due) DUE")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(HatiFormat.amber)
            }
            Text("Updated \(HatiFormat.timeLabel(snapshot.generatedAt))")
                .font(.system(size: 8))
                .foregroundStyle(HatiFormat.lightSage.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

/// One tab tile: tapping it opens Hati on that tab (hati://tab/<name>).
private struct TabTile<Content: View>: View {
    let link: URL
    @ViewBuilder var content: () -> Content

    @ViewBuilder
    var body: some View {
        #if canImport(UIKit)
        Link(destination: link) {
            tile
        }
        #else
        // macOS preview renderer can't draw Link; show the tile itself.
        tile
        #endif
    }

    private var tile: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct TileText: View {
    let eyebrow: String
    let value: String
    let detail: String
    var highlight: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrow)
                .font(.system(size: 7.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(highlight ? HatiFormat.amber : HatiFormat.lightSage)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text(detail)
                .font(.system(size: 8))
                .foregroundStyle(HatiFormat.paleGreen.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

// MARK: - Small (overview)

struct HatiSmallView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 13)
                Text("HATI")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(HatiFormat.paleGreen)
                Spacer(minLength: 4)
                if let due = snapshot.dueCount, due > 0 {
                    Text("\(due) DUE")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(HatiFormat.amber)
                }
                Text(HatiFormat.shortMonth(snapshot.month))
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.lightSage)
            }

            Spacer(minLength: 6)

            Text("NET THIS MONTH")
                .font(.system(size: 8.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(HatiFormat.lightSage)
            Text(HatiPrivacy.signedMoney(snapshot.net, decimals: false))
                .font(.system(size: 26, weight: .regular, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .padding(.top, 1)

            Spacer(minLength: 6)

            HStack(spacing: 12) {
                MiniStat(label: "IN", value: snapshot.income, dot: HatiFormat.sage)
                MiniStat(label: "OUT", value: snapshot.expenses, dot: HatiFormat.amber)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Medium (all tabs, tappable)

struct HatiMediumTabsView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HatiWidgetHeader(snapshot: snapshot)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    overviewTile
                    planTile
                    accountsTile
                }
                HStack(spacing: 6) {
                    transactionsTile
                    cardsTile
                    remindersTile
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var overviewTile: some View {
        TabTile(link: HatiLink.tab("overview")) {
            TileText(
                eyebrow: "OVERVIEW",
                value: HatiPrivacy.signedMoney(snapshot.net, decimals: false),
                detail: "Net · \(HatiFormat.shortMonth(snapshot.month))"
            )
        }
    }

    private var planTile: some View {
        TabTile(link: HatiLink.tab("plan")) {
            if let bill = snapshot.nextBill {
                TileText(
                    eyebrow: "PLAN",
                    value: HatiPrivacy.money(bill.amount, decimals: false),
                    detail: "\(bill.name) · \(HatiFormat.dayLabel(bill.date))"
                )
            } else {
                TileText(eyebrow: "PLAN", value: "No bills", detail: "Add a recurring bill")
            }
        }
    }

    private var accountsTile: some View {
        TabTile(link: HatiLink.tab("accounts")) {
            TileText(
                eyebrow: "ACCOUNTS",
                value: HatiPrivacy.money(snapshot.accountsTotal, decimals: false),
                detail: snapshot.accounts.isEmpty ? "No accounts yet" : "\(snapshot.accounts.count) account\(snapshot.accounts.count == 1 ? "" : "s")"
            )
        }
    }

    private var transactionsTile: some View {
        TabTile(link: HatiLink.tab("transactions")) {
            TileText(
                eyebrow: "TRANSACTIONS",
                value: "\(snapshot.txCount)",
                detail: snapshot.topCategories.first.map { "Top: \($0.name)" } ?? "No spending yet"
            )
        }
    }

    private var cardsTile: some View {
        TabTile(link: HatiLink.tab("cards")) {
            TileText(
                eyebrow: "CARDS",
                value: HatiPrivacy.money(snapshot.availableCreditTotal, decimals: false),
                detail: snapshot.cards.isEmpty ? "No cards yet" : "Available credit"
            )
        }
    }

    private var remindersTile: some View {
        TabTile(link: HatiLink.tab("reminders")) {
            if let due = snapshot.dueCount, due > 0 {
                TileText(eyebrow: "REMINDERS", value: "\(due) due", detail: snapshot.nextReminder.map { $0.title } ?? "Open reminders", highlight: true)
            } else if let next = snapshot.nextReminder {
                TileText(eyebrow: "REMINDERS", value: next.dueDate.map { HatiFormat.dayLabel($0) } ?? "Upcoming", detail: next.title)
            } else {
                TileText(eyebrow: "REMINDERS", value: "All clear", detail: "No reminders")
            }
        }
    }
}

// MARK: - Large (all tabs with detail)

struct HatiLargeView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HatiWidgetHeader(snapshot: snapshot)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    overviewCard
                    planCard
                }
                HStack(spacing: 6) {
                    accountsCard
                    transactionsCard
                }
                HStack(spacing: 6) {
                    cardsCard
                    remindersCard
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var overviewCard: some View {
        TabTile(link: HatiLink.tab("overview")) {
            VStack(alignment: .leading, spacing: 2) {
                Text("OVERVIEW")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(HatiFormat.lightSage)
                Text("NET THIS MONTH")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(HatiFormat.lightSage)
                Text(HatiPrivacy.signedMoney(snapshot.net))
                    .font(.system(size: 21, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                HStack(spacing: 10) {
                    MiniStat(label: "IN", value: snapshot.income, dot: HatiFormat.sage)
                    MiniStat(label: "OUT", value: snapshot.expenses, dot: HatiFormat.amber)
                }
            }
        }
    }

    private var planCard: some View {
        TabTile(link: HatiLink.tab("plan")) {
            VStack(alignment: .leading, spacing: 3) {
                Text("PLAN")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(HatiFormat.lightSage)
                if let bill = snapshot.nextBill {
                    Text(bill.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("\(HatiFormat.dayLabel(bill.date)) · \(HatiPrivacy.money(bill.amount, decimals: false))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(HatiFormat.paleGreen)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    if let due = snapshot.duePlanCount, due > 0 {
                        Text("\(due) bill\(due == 1 ? "" : "s") due now")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(HatiFormat.amber)
                            .lineLimit(1)
                    }
                } else {
                    Text("No bills")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Add a recurring bill in Plan")
                        .font(.system(size: 9))
                        .foregroundStyle(HatiFormat.paleGreen)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }

    private var accountsCard: some View {
        TabTile(link: HatiLink.tab("accounts")) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ACCOUNTS · \(HatiPrivacy.money(snapshot.accountsTotal, decimals: false))")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(HatiFormat.lightSage)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if snapshot.accounts.isEmpty {
                    Text("No accounts yet")
                        .font(.system(size: 10))
                        .foregroundStyle(HatiFormat.paleGreen)
                } else {
                    ForEach(snapshot.accounts.prefix(3)) { account in
                        HStack(spacing: 4) {
                            Text(account.name)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Spacer(minLength: 2)
                            Text(HatiPrivacy.money(account.balance, decimals: false))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(HatiFormat.paleGreen)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                    }
                }
            }
        }
    }

    private var transactionsCard: some View {
        TabTile(link: HatiLink.tab("transactions")) {
            VStack(alignment: .leading, spacing: 3) {
                Text("TRANSACTIONS")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(HatiFormat.lightSage)
                Text("\(snapshot.txCount) record\(snapshot.txCount == 1 ? "" : "s")")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                if let top = snapshot.topCategories.first {
                    Text("Top: \(top.name) · \(HatiPrivacy.money(top.amount, decimals: false))")
                        .font(.system(size: 9))
                        .foregroundStyle(HatiFormat.paleGreen)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                ForEach(snapshot.recent.prefix(2)) { tx in
                    HStack(spacing: 4) {
                        Text(tx.category)
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .truncationMode(.tail)
                        Spacer(minLength: 2)
                        Text("\(tx.type == "income" ? "+" : "-")\(HatiPrivacy.money(tx.amount, decimals: false))")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(tx.type == "income" ? HatiFormat.lightSage : HatiFormat.amber)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }
            }
        }
    }

    private var cardsCard: some View {
        TabTile(link: HatiLink.tab("cards")) {
            VStack(alignment: .leading, spacing: 3) {
                Text("CARDS")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(HatiFormat.lightSage)
                Text(HatiPrivacy.money(snapshot.availableCreditTotal, decimals: false))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(snapshot.cards.isEmpty ? "No cards yet" : "Available credit")
                    .font(.system(size: 9))
                    .foregroundStyle(HatiFormat.paleGreen)
                ForEach(snapshot.cards.prefix(2)) { card in
                    HStack(spacing: 4) {
                        Text(card.name)
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Spacer(minLength: 2)
                        Text("\(HatiPrivacy.money(card.available, decimals: false)) / \(HatiPrivacy.money(card.limit, decimals: false))")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(HatiFormat.paleGreen)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
            }
        }
    }

    private var remindersCard: some View {
        TabTile(link: HatiLink.tab("reminders")) {
            VStack(alignment: .leading, spacing: 3) {
                Text("REMINDERS")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(HatiFormat.lightSage)
                if let due = snapshot.dueCount, due > 0 {
                    Text("\(due) due now")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HatiFormat.amber)
                } else {
                    Text(snapshot.reminders?.isEmpty == false ? "Upcoming" : "All clear")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                if let list = snapshot.reminders, !list.isEmpty {
                    ForEach(list.prefix(3)) { reminder in
                        HStack(spacing: 4) {
                            Circle()
                                .fill((reminder.dueDate ?? "") <= HatiDate.today() ? HatiFormat.amber : HatiFormat.sage)
                                .frame(width: 4, height: 4)
                            Text(reminder.title)
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            Spacer(minLength: 2)
                            Text(reminder.dueDate.map { HatiFormat.dayLabel($0) } ?? "")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(HatiFormat.paleGreen)
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text("No reminders")
                        .font(.system(size: 9))
                        .foregroundStyle(HatiFormat.paleGreen)
                }
            }
        }
    }
}

struct HatiEmptyWidgetView: View {
    let hasSession: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 13)
                Text("HATI")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(HatiFormat.paleGreen)
            }
            Spacer(minLength: 4)
            Text(hasSession ? "Loading your budget" : "Sign in to Hati")
                .font(.system(size: 18, weight: .regular, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(hasSession ? "Open Hati to refresh." : "Open the Hati app and sign in to see your month at a glance.")
                .font(.system(size: 10.5))
                .foregroundStyle(HatiFormat.lightSage)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}


// MARK: - Overview widget

struct HatiOverviewWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HatiEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemMedium:
                    HatiOverviewMediumView(snapshot: snapshot)
                case .systemLarge:
                    HatiOverviewLargeView(snapshot: snapshot)
                default:
                    HatiSmallView(snapshot: snapshot)
                }
            } else {
                HatiEmptyWidgetView(hasSession: entry.hasSession)
            }
        }
        .containerBackground(for: .widget) {
            HatiFormat.green
        }
        .widgetURL(HatiLink.tab("overview"))
    }
}

private struct OverviewSideRow: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(HatiFormat.lightSage)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

struct HatiOverviewMediumView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HatiWidgetHeader(snapshot: snapshot, compact: true)
                Spacer(minLength: 6)
                Text("NET THIS MONTH")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.lightSage)
                Text(HatiPrivacy.signedMoney(snapshot.net))
                    .font(.system(size: 27, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                Spacer(minLength: 6)
                HStack(spacing: 14) {
                    MiniStat(label: "INCOME", value: snapshot.income, dot: HatiFormat.sage)
                    MiniStat(label: "SPENT", value: snapshot.expenses, dot: HatiFormat.amber)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 0) {
                OverviewSideRow(title: "ACCOUNTS", value: HatiPrivacy.money(snapshot.accountsTotal, decimals: false))
                Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1).padding(.vertical, 6)
                OverviewSideRow(title: "AVAILABLE CREDIT", value: HatiPrivacy.money(snapshot.availableCreditTotal, decimals: false))
                Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1).padding(.vertical, 6)
                OverviewSideRow(title: "SAVINGS RATE", value: "\(snapshot.savingsRate)%")
            }
            .padding(10)
            .frame(width: 108, alignment: .leading)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

struct HatiOverviewLargeView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HatiWidgetHeader(snapshot: snapshot)

            VStack(alignment: .leading, spacing: 4) {
                Text("NET THIS MONTH")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.lightSage)
                Text(HatiPrivacy.signedMoney(snapshot.net))
                    .font(.system(size: 30, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                HStack(spacing: 16) {
                    MiniStat(label: "INCOME", value: snapshot.income, dot: HatiFormat.sage)
                    MiniStat(label: "SPENT", value: snapshot.expenses, dot: HatiFormat.amber)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SAVINGS")
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(HatiFormat.lightSage)
                        Text("\(snapshot.savingsRate)%")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 6) {
                accountsCard
                categoriesCard
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var accountsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ACCOUNTS · \(HatiPrivacy.money(snapshot.accountsTotal, decimals: false))")
                .font(.system(size: 7.5, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(HatiFormat.lightSage)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if snapshot.accounts.isEmpty {
                Text("No accounts yet")
                    .font(.system(size: 10))
                    .foregroundStyle(HatiFormat.paleGreen)
            } else {
                ForEach(snapshot.accounts.prefix(4)) { account in
                    HStack(spacing: 4) {
                        Text(account.name)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 2)
                        Text(HatiPrivacy.money(account.balance, decimals: false))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(HatiFormat.paleGreen)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var categoriesCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TOP SPENDING")
                .font(.system(size: 7.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(HatiFormat.lightSage)
            if snapshot.topCategories.isEmpty {
                Text("No spending yet")
                    .font(.system(size: 10))
                    .foregroundStyle(HatiFormat.paleGreen)
            } else {
                ForEach(Array(snapshot.topCategories.prefix(4).enumerated()), id: \.element.id) { _, category in
                    HStack(spacing: 4) {
                        Text(category.name)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 2)
                        Text(HatiPrivacy.money(category.amount, decimals: false))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(HatiFormat.paleGreen)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Dues widget

private func dueLabel(_ date: String?) -> String {
    guard let date else { return "No date" }
    let today = HatiDate.today()
    if date < today { return "Overdue" }
    if date == today { return "Due today" }
    return HatiFormat.dayLabel(date)
}

private func dueColor(_ date: String?) -> Color {
    guard let date else { return HatiFormat.paleGreen }
    return date <= HatiDate.today() ? HatiFormat.amber : HatiFormat.sage
}

struct HatiDuesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HatiEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemMedium:
                    HatiDuesMediumView(snapshot: snapshot)
                case .systemLarge:
                    HatiDuesLargeView(snapshot: snapshot)
                default:
                    HatiDuesSmallView(snapshot: snapshot)
                }
            } else {
                HatiEmptyWidgetView(hasSession: entry.hasSession)
            }
        }
        .containerBackground(for: .widget) {
            HatiFormat.green
        }
        .widgetURL(HatiLink.tab("reminders"))
    }
}

struct HatiDuesSmallView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 12)
                Text("HATI · DUES")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(HatiFormat.paleGreen)
                Spacer(minLength: 4)
                Text(HatiFormat.shortMonth(snapshot.month))
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(HatiFormat.lightSage)
            }
            Spacer(minLength: 6)
            if let due = snapshot.dueCount, due > 0 {
                Text("\(due)")
                    .font(.system(size: 34, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(due == 1 ? "PAYMENT DUE" : "PAYMENTS DUE")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(HatiFormat.amber)
            } else if let next = snapshot.reminders?.first {
                Text(next.dueDate.map { HatiFormat.dayLabel($0) } ?? "—")
                    .font(.system(size: 26, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("NEXT UP")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(HatiFormat.sage)
            } else {
                Text("All clear")
                    .font(.system(size: 22, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                Text("NO REMINDERS")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(HatiFormat.sage)
            }
            Spacer(minLength: 6)
            if let next = snapshot.reminders?.first {
                Text(next.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HatiFormat.paleGreen)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(dueLabel(next.dueDate) + (next.amount > 0 ? " · \(HatiPrivacy.money(next.amount, decimals: false))" : ""))
                    .font(.system(size: 9.5))
                    .foregroundStyle(HatiFormat.lightSage)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text("Open reminders to add one")
                    .font(.system(size: 9.5))
                    .foregroundStyle(HatiFormat.lightSage)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct DuesRow: View {
    let reminder: ReminderSnapshot
    var showAmount: Bool = true

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(dueColor(reminder.dueDate)).frame(width: 5, height: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(reminder.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(dueLabel(reminder.dueDate) + (reminder.monthly ? " · Monthly" : ""))
                    .font(.system(size: 8.5))
                    .foregroundStyle(reminder.dueDate.map { $0 <= HatiDate.today() } == true ? HatiFormat.amber : HatiFormat.lightSage)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if showAmount, reminder.amount > 0 {
                Text(HatiPrivacy.money(reminder.amount, decimals: false))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(HatiFormat.paleGreen)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HatiDuesMediumView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 11)
                Text("HATI · DUES")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.paleGreen)
                Spacer(minLength: 4)
                if let due = snapshot.dueCount, due > 0 {
                    Text("\(due) DUE")
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(HatiFormat.amber)
                }
                Text("\(snapshot.reminders?.count ?? 0) upcoming")
                    .font(.system(size: 8))
                    .foregroundStyle(HatiFormat.lightSage.opacity(0.85))
            }
            let list = Array((snapshot.reminders ?? []).prefix(4))
            if list.isEmpty {
                Spacer(minLength: 0)
                Text("No reminders yet")
                    .font(.system(size: 14, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                Text("Add payment reminders in Hati and they will show up here.")
                    .font(.system(size: 10))
                    .foregroundStyle(HatiFormat.lightSage)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 9) {
                    ForEach(list) { reminder in
                        DuesRow(reminder: reminder)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

struct HatiDuesLargeView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 11)
                Text("HATI · DUES · \(snapshot.monthTitle.uppercased())")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(HatiFormat.paleGreen)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 4)
                if let due = snapshot.dueCount, due > 0 {
                    Text("\(due) DUE")
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(HatiFormat.amber)
                }
                Text("Updated \(HatiFormat.timeLabel(snapshot.generatedAt))")
                    .font(.system(size: 8))
                    .foregroundStyle(HatiFormat.lightSage.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            let list = Array((snapshot.reminders ?? []).prefix(7))
            if list.isEmpty {
                Spacer(minLength: 0)
                Text("All clear")
                    .font(.system(size: 24, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                Text("No reminders set.")
                    .font(.system(size: 11))
                    .foregroundStyle(HatiFormat.lightSage)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, reminder in
                        if index > 0 {
                            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                        }
                        DuesRow(reminder: reminder)
                            .padding(.vertical, 7)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

// MARK: - Transactions widget

struct HatiTransactionsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HatiEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemMedium:
                    HatiTransactionsMediumView(snapshot: snapshot)
                case .systemLarge:
                    HatiTransactionsLargeView(snapshot: snapshot)
                default:
                    HatiTransactionsSmallView(snapshot: snapshot)
                }
            } else {
                HatiEmptyWidgetView(hasSession: entry.hasSession)
            }
        }
        .containerBackground(for: .widget) {
            HatiFormat.green
        }
        .widgetURL(HatiLink.tab("transactions"))
    }
}

private struct TxRowView: View {
    let tx: TxSnapshot
    var showDate: Bool = true

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tx.type == "income" ? HatiFormat.sage : HatiFormat.amber)
                .frame(width: 5, height: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(tx.category.isEmpty ? "Uncategorized" : tx.category)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.tail)
                Text(txDetail(tx))
                    .font(.system(size: 8.5))
                    .foregroundStyle(HatiFormat.lightSage)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(tx.type == "income" ? "+" : "-")\(HatiPrivacy.money(tx.amount, decimals: false))")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tx.type == "income" ? HatiFormat.paleGreen : HatiFormat.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .fixedSize(horizontal: true, vertical: false)
                if showDate {
                    Text(HatiFormat.dayLabel(tx.date))
                        .font(.system(size: 8))
                        .foregroundStyle(HatiFormat.lightSage.opacity(0.85))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func txDetail(_ tx: TxSnapshot) -> String {
        if !tx.cardId.isEmpty { return tx.note.isEmpty ? "Credit card" : tx.note }
        return tx.account.isEmpty ? (tx.note.isEmpty ? "—" : tx.note) : tx.account
    }
}

struct HatiTransactionsSmallView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 12)
                Text("HATI · SPENDING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(HatiFormat.paleGreen)
                Spacer(minLength: 4)
                Text("\(snapshot.txCount)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(HatiFormat.lightSage)
            }
            Spacer(minLength: 6)
            if let tx = snapshot.recent.first {
                Text("LATEST")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.lightSage)
                Text(tx.category.isEmpty ? "Uncategorized" : tx.category)
                    .font(.system(size: 16, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("\(tx.type == "income" ? "+" : "-")\(HatiPrivacy.signedMoney(tx.amount, decimals: false).replacingOccurrences(of: "-", with: ""))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tx.type == "income" ? HatiFormat.paleGreen : HatiFormat.amber)
                    .lineLimit(1)
                Text(HatiFormat.dayLabel(tx.date))
                    .font(.system(size: 9))
                    .foregroundStyle(HatiFormat.lightSage)
            } else {
                Text("No transactions")
                    .font(.system(size: 16, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            HStack(spacing: 12) {
                MiniStat(label: "SPENT", value: snapshot.expenses, dot: HatiFormat.amber)
                MiniStat(label: "IN", value: snapshot.income, dot: HatiFormat.sage)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct HatiTransactionsMediumView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                HatiSecretLogo(size: 11)
                Text("HATI · TRANSACTIONS")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.paleGreen)
                Spacer(minLength: 4)
                Text("\(snapshot.txCount) records")
                    .font(.system(size: 8))
                    .foregroundStyle(HatiFormat.lightSage.opacity(0.85))
                Text("OUT \(HatiPrivacy.money(snapshot.expenses, decimals: false))")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(HatiFormat.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            let list = Array(snapshot.recent.prefix(4))
            if list.isEmpty {
                Spacer(minLength: 0)
                Text("No transactions yet")
                    .font(.system(size: 14, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                Text("Add one in Hati and it will show up here.")
                    .font(.system(size: 10))
                    .foregroundStyle(HatiFormat.lightSage)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 5) {
                    ForEach(list) { tx in
                        TxRowView(tx: tx)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

struct HatiTransactionsLargeView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HatiWidgetHeader(snapshot: snapshot)
            HStack(spacing: 14) {
                MiniStat(label: "SPENT", value: snapshot.expenses, dot: HatiFormat.amber)
                MiniStat(label: "INCOME", value: snapshot.income, dot: HatiFormat.sage)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Circle().fill(HatiFormat.lightSage).frame(width: 5, height: 5)
                        Text("RECORDS")
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(HatiFormat.lightSage)
                    }
                    Text("\(snapshot.txCount)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            let list = Array(snapshot.recent.prefix(8))
            if list.isEmpty {
                Spacer(minLength: 0)
                Text("No transactions yet")
                    .font(.system(size: 16, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, tx in
                        if index > 0 {
                            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                        }
                        TxRowView(tx: tx)
                            .padding(.vertical, 5.5)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

// MARK: - Widget configuration

struct HatiSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HatiSummaryWidget", provider: HatiProvider()) { entry in
            HatiWidgetView(entry: entry)
        }
        .configurationDisplayName("Hati Budget")
        .description("All your tabs — overview, plan, accounts, transactions, cards and reminders. Tap a tab to open it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HatiOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HatiOverviewWidget", provider: HatiProvider()) { entry in
            HatiOverviewWidgetView(entry: entry)
        }
        .configurationDisplayName("Hati Overview")
        .description("Net this month, income and spending, accounts, credit and top categories.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HatiDuesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HatiDuesWidget", provider: HatiProvider()) { entry in
            HatiDuesWidgetView(entry: entry)
        }
        .configurationDisplayName("Hati Dues")
        .description("Your upcoming payment reminders and how many are due.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HatiTransactionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HatiTransactionsWidget", provider: HatiProvider()) { entry in
            HatiTransactionsWidgetView(entry: entry)
        }
        .configurationDisplayName("Hati Transactions")
        .description("Your latest transactions and this month's spending totals.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct HatiWidgetBundle: WidgetBundle {
    var body: some Widget {
        HatiSummaryWidget()
        HatiOverviewWidget()
        HatiDuesWidget()
        HatiTransactionsWidget()
    }
}

#Preview(as: .systemMedium) {
    HatiOverviewWidget()
} timeline: {
    HatiEntry(date: .now, snapshot: .preview, hasSession: true)
}

#Preview(as: .systemMedium) {
    HatiDuesWidget()
} timeline: {
    HatiEntry(date: .now, snapshot: .preview, hasSession: true)
}

#Preview(as: .systemMedium) {
    HatiTransactionsWidget()
} timeline: {
    HatiEntry(date: .now, snapshot: .preview, hasSession: true)
}
