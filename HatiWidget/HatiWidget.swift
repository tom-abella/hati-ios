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
                    HatiMediumView(snapshot: snapshot)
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
    }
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

struct HatiMediumView: View {
    let snapshot: HatiSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    HatiMark(size: 12, color: HatiFormat.paleGreen)
                    Text("HATI · \(snapshot.monthTitle.uppercased())")
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(HatiFormat.paleGreen)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 6)

                Text("NET THIS MONTH")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(HatiFormat.lightSage)
                Text(HatiFormat.signedMoney(snapshot.net))
                    .font(.system(size: 28, weight: .regular, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)

                Spacer(minLength: 6)

                HStack(spacing: 14) {
                    MiniStat(label: "INCOME", value: snapshot.income, dot: HatiFormat.sage)
                    MiniStat(label: "SPENT", value: snapshot.expenses, dot: HatiFormat.amber)
                }

                Text("Updated \(HatiFormat.timeLabel(snapshot.generatedAt))")
                    .font(.system(size: 9))
                    .foregroundStyle(HatiFormat.lightSage.opacity(0.85))
                    .padding(.top, 5)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 0) {
                rightRow(title: "ACCOUNTS", value: HatiFormat.money(snapshot.accountsTotal, decimals: false))
                Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1).padding(.vertical, 8)
                rightRow(title: "AVAILABLE CREDIT", value: HatiFormat.money(snapshot.cards.reduce(0) { $0 + $1.available }, decimals: false))
                if let bill = snapshot.nextBill {
                    Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1).padding(.vertical, 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NEXT BILL")
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(HatiFormat.lightSage)
                            .lineLimit(1)
                        Text(bill.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("\(HatiFormat.dayLabel(bill.date)) · \(HatiFormat.money(bill.amount, decimals: false))")
                            .font(.system(size: 10))
                            .foregroundStyle(HatiFormat.paleGreen)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    }
                } else if let top = snapshot.topCategories.first {
                    Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1).padding(.vertical, 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TOP SPEND")
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(HatiFormat.lightSage)
                            .lineLimit(1)
                        Text(top.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(HatiFormat.money(top.amount, decimals: false))
                            .font(.system(size: 10.5))
                            .foregroundStyle(HatiFormat.paleGreen)
                            .lineLimit(1)
                    }
                }
            }
            .padding(11)
            .frame(width: 116, alignment: .leading)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rightRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(HatiFormat.lightSage)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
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
        .configurationDisplayName("Hati Summary")
        .description("Your monthly net, income, spending, accounts and credit at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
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
