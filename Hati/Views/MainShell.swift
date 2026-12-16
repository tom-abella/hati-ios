import SwiftUI

enum HatiSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case plan = "Plan"
    case accounts = "Accounts"
    case transactions = "Transactions"
    case cards = "Cards"
    case reminders = "Reminders"
    case split = "Split"

    var id: String { rawValue }
}

struct MainShell: View {
    @EnvironmentObject var model: AppModel
    @State private var section: HatiSection = .overview
    @State private var showSignOutConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 10)
            sectionBar
            if model.isOffline || model.pendingCount > 0 {
                offlineBar
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
            if let info = model.info {
                NoticeBanner(message: info)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
            switch section {
            case .overview:
                OverviewSection()
            case .plan:
                PlanSection()
            case .accounts:
                AccountsSection()
            case .transactions:
                TransactionsSection()
            case .cards:
                CardsSection()
            case .reminders:
                RemindersSection()
            case .split:
                SplitSection()
            }
        }
        .background(HatiFormat.cream.ignoresSafeArea())
        .onAppear { applyRequestedTab() }
        .onChange(of: model.requestedTab) { _, _ in applyRequestedTab() }
        .confirmationDialog("Sign out of Hati?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await model.signOut() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            HatiLogoBadge(size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow("HATI BUDGET")
                Text(headerTitle)
                    .font(.system(size: 25, weight: .regular, design: .serif))
                    .foregroundStyle(HatiFormat.deepInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            Button {
                model.toggleAppPrivacy()
            } label: {
                Image(systemName: model.appPrivacyHidden ? "eye.slash" : "eye")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HatiFormat.green)
                    .frame(width: 40, height: 40)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(HatiFormat.line, lineWidth: 1))
            }
            .accessibilityLabel(model.appPrivacyHidden ? "Show amounts" : "Hide amounts")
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
                Button {
                    model.toggleAppPrivacy()
                } label: {
                    Label(model.appPrivacyHidden ? "Show in-app amounts" : "Hide in-app amounts", systemImage: model.appPrivacyHidden ? "eye" : "eye.slash")
                }
                Button {
                    model.toggleWidgetPrivacy()
                } label: {
                    Label(HatiStore.privacyHidden() ? "Show widget amounts" : "Hide widget amounts", systemImage: HatiStore.privacyHidden() ? "eye" : "eye.slash")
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

    private var headerTitle: String {
        switch section {
        case .overview, .transactions:
            return HatiFormat.monthTitle(model.selectedMonth)
        default:
            return section.rawValue
        }
    }

    private var sectionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(HatiSection.allCases) { item in
                    let selected = section == item
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { section = item }
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.rawValue)
                            if item == .reminders && model.dueReminderCount > 0 {
                                countBadge(model.dueReminderCount)
                            }
                            if item == .plan && model.duePlanCount > 0 {
                                countBadge(model.duePlanCount)
                            }
                        }
                        .font(.system(size: 13, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? .white : HatiFormat.deepInk)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(selected ? HatiFormat.green : Color.white)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(selected ? Color.clear : HatiFormat.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
    }

    private func applyRequestedTab() {
        guard let tab = model.requestedTab else { return }
        withAnimation(.easeInOut(duration: 0.15)) { section = tab }
        model.requestedTab = nil
    }

    private var offlineBar: some View {
        HStack(spacing: 8) {
            Image(systemName: model.isOffline ? "wifi.slash" : "arrow.triangle.2.circlepath")
                .font(.system(size: 12, weight: .semibold))
            Text(offlineBarText)
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 8)
            if model.pendingCount > 0 {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Text(model.isOffline ? "Retry" : "Sync now")
                        .font(.system(size: 12, weight: .semibold))
                        .underline()
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(HatiFormat.deepInk)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(red: 0xff / 255.0, green: 0xf5 / 255.0, blue: 0xde / 255.0))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0xea / 255.0, green: 0xd9 / 255.0, blue: 0xae / 255.0), lineWidth: 1))
    }

    private var offlineBarText: String {
        let count = model.pendingCount
        let changes = "\(count) change\(count == 1 ? "" : "s") waiting to sync"
        if model.isOffline {
            return count > 0 ? "Offline · \(changes)" : "Offline · showing data saved on this phone"
        }
        return changes
    }

    private func countBadge(_ count: Int) -> some View {
        Text("\(count)")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(HatiFormat.deepInk)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(HatiFormat.amber)
            .clipShape(Capsule())
    }
}
