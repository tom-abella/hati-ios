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
            Text(HatiFormat.money(value, decimals: false))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }
}

private struct HatiWidgetHeader: View {
    let snapshot: HatiSnapshot

    var body: some View {
        HStack(spacing: 5) {
            HatiMark(size: 11, color: HatiFormat.paleGreen)
            Text("HATI · \(snapshot.monthTitle.uppercased())")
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
                HatiMark(size: 13, color: HatiFormat.paleGreen)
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
            Text(HatiFormat.signedMoney(snapshot.net, decimals: false))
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
                value: HatiFormat.signedMoney(snapshot.net, decimals: false),
                detail: "Net · \(HatiFormat.shortMonth(snapshot.month))"
            )
        }
    }

    private var planTile: some View {
        TabTile(link: HatiLink.tab("plan")) {
            if let bill = snapshot.nextBill {
                TileText(
                    eyebrow: "PLAN",
                    value: HatiFormat.money(bill.amount, decimals: false),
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
                value: HatiFormat.money(snapshot.accountsTotal, decimals: false),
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
                value: HatiFormat.money(snapshot.availableCreditTotal, decimals: false),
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
                Text(HatiFormat.signedMoney(snapshot.net))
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
                    Text("\(HatiFormat.dayLabel(bill.date)) · \(HatiFormat.money(bill.amount, decimals: false))")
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
                Text("ACCOUNTS · \(HatiFormat.money(snapshot.accountsTotal, decimals: false))")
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
                            Text(HatiFormat.money(account.balance, decimals: false))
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
                    Text("Top: \(top.name) · \(HatiFormat.money(top.amount, decimals: false))")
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
                        Spacer(minLength: 2)
                        Text("\(tx.type == "income" ? "+" : "-")\(HatiFormat.money(tx.amount, decimals: false))")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(tx.type == "income" ? HatiFormat.lightSage : HatiFormat.amber)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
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
                Text(HatiFormat.money(snapshot.availableCreditTotal, decimals: false))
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
                        Text("\(HatiFormat.money(card.available, decimals: false)) / \(HatiFormat.money(card.limit, decimals: false))")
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
                HatiMark(size: 13, color: HatiFormat.paleGreen)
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

@main
struct HatiWidgetBundle: WidgetBundle {
    var body: some Widget {
        HatiSummaryWidget()
    }
}

#Preview(as: .systemSmall) {
    HatiSummaryWidget()
} timeline: {
    HatiEntry(date: .now, snapshot: .preview, hasSession: true)
}

#Preview(as: .systemMedium) {
    HatiSummaryWidget()
} timeline: {
    HatiEntry(date: .now, snapshot: .preview, hasSession: true)
}

#Preview(as: .systemLarge) {
    HatiSummaryWidget()
} timeline: {
    HatiEntry(date: .now, snapshot: .preview, hasSession: true)
}
