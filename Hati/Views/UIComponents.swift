import SwiftUI

// MARK: - Shared UI pieces

struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(1.4)
            .foregroundStyle(HatiFormat.muted)
    }
}

struct HatiPanel<Content: View>: View {
    let eyebrow: String?
    let title: String?
    private let content: Content

    init(_ eyebrow: String? = nil, _ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.eyebrow = eyebrow
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if eyebrow != nil || title != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if let eyebrow { Eyebrow(eyebrow) }
                    if let title {
                        Text(title)
                            .font(.system(size: 21, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                    }
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HatiFormat.line, lineWidth: 1))
    }
}

struct ChipButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(selected ? HatiFormat.green : Color(red: 0xf2 / 255.0, green: 0xf5 / 255.0, blue: 0xf0 / 255.0))
                .foregroundStyle(selected ? .white : HatiFormat.deepInk)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct HatiErrorText: View {
    let message: String
    var body: some View {
        Text(message)
            .font(.system(size: 12.5))
            .foregroundStyle(Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HatiErrorBanner: View {
    let message: String
    var body: some View {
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

struct NoticeBanner: View {
    let message: String
    var body: some View {
        Text(message)
            .font(.system(size: 12.5))
            .foregroundStyle(HatiFormat.deepInk)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0xe8 / 255.0, green: 0xef / 255.0, blue: 0xe7 / 255.0))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct TypeBadge: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(HatiFormat.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color(red: 0xee / 255.0, green: 0xf2 / 255.0, blue: 0xed / 255.0))
            .clipShape(Capsule())
    }
}

struct MonthStepper: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.selectedMonth = HatiDate.shiftMonth(model.selectedMonth, by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(HatiFormat.line, lineWidth: 1))
                    .foregroundStyle(HatiFormat.green)
            }
            .accessibilityLabel("Previous month")
            Text(HatiFormat.monthTitle(model.selectedMonth))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(HatiFormat.deepInk)
                .frame(minWidth: 118)
            Button {
                model.selectedMonth = HatiDate.shiftMonth(model.selectedMonth, by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(HatiFormat.line, lineWidth: 1))
                    .foregroundStyle(HatiFormat.green)
            }
            .accessibilityLabel("Next month")
        }
    }
}

/// Parses "1,234.50" or "₱1,234.50" into centavos; nil when invalid or <= 0.
func parsePesoAmount(_ text: String) -> Int? {
    let cleaned = text
        .replacingOccurrences(of: ",", with: "")
        .replacingOccurrences(of: "₱", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let value = Decimal(string: cleaned), value > 0 else { return nil }
    var cents = value * 100
    var rounded = Decimal()
    NSDecimalRound(&rounded, &cents, 0, .plain)
    let intValue = NSDecimalNumber(decimal: rounded).intValue
    return intValue > 0 ? intValue : nil
}

func pesoInput(_ centavos: Int) -> String {
    String(format: "%.2f", Double(centavos) / 100)
}

extension Array where Element == TxRow {
    func excludingDeleted() -> [TxRow] { filter { $0.deleted_at == nil } }
}

// MARK: - Confirmation alerts

/// A single centered confirmation alert per screen. Using one alert driven by an optional
/// request avoids SwiftUI dropping stacked `confirmationDialog`/`alert` modifiers.
struct ConfirmRequest: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void
}

extension View {
    func hatiConfirm(_ item: Binding<ConfirmRequest?>) -> some View {
        let isPresented = Binding<Bool>(
            get: { item.wrappedValue != nil },
            set: { newValue in if !newValue { item.wrappedValue = nil } }
        )
        return self.alert(
            item.wrappedValue?.title ?? "",
            isPresented: isPresented,
            presenting: item.wrappedValue
        ) { request in
            Button(request.actionTitle, role: .destructive) { request.action() }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            if !request.message.isEmpty { Text(request.message) }
        }
    }
}

/// Presents a confirmation after the currently open menu has had time to dismiss, so the
/// menu never sits on top of the alert.
@MainActor
func afterMenuDismiss(_ work: @escaping @MainActor () -> Void) {
    Task {
        try? await Task.sleep(nanoseconds: 180_000_000)
        work()
    }
}

/// The consistent row action button: an ellipsis in a tinted rounded square, top-right of a row.
struct HatiMenuLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(HatiFormat.green)
            .frame(width: 34, height: 30)
            .background(Color(red: 0xf2 / 255.0, green: 0xf5 / 255.0, blue: 0xf0 / 255.0))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Swipe-to-reveal row actions

struct HatiSwipeAction {
    let title: String
    let icon: String
    let color: Color
    let handler: () -> Void
}

/// A row whose content slides left to reveal trailing action buttons. Works inside a
/// vertical ScrollView (vertical drags still scroll; horizontal drags reveal the actions).
/// A plain tap runs `onTap` when the row is closed, or closes it when open.
struct HatiSwipeRow<Content: View>: View {
    let actions: [HatiSwipeAction]
    var onTap: (() -> Void)?
    private let content: Content
    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat = 0

    init(actions: [HatiSwipeAction], onTap: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.actions = actions
        self.onTap = onTap
        self.content = content()
    }

    private var actionsWidth: CGFloat {
        CGFloat(actions.count) * 66 + CGFloat(max(0, actions.count - 1)) * 5
    }

    /// Actions width plus a breathing gap so the slid row's right-side text doesn't touch them.
    private var revealWidth: CGFloat {
        actionsWidth + 10
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 5) {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    Button {
                        close()
                        action.handler()
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: action.icon)
                                .font(.system(size: 13, weight: .semibold))
                            Text(action.title)
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .frame(width: 66, height: 52)
                        .foregroundStyle(.white)
                        .background(action.color)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .opacity(offset < -2 ? 1 : 0)

            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                .contentShape(Rectangle())
                .onTapGesture {
                    if offset == 0 {
                        onTap?()
                    } else {
                        close()
                    }
                }
                .offset(x: offset)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            offset = min(0, max(-revealWidth, dragStart + value.translation.width))
                        }
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            let projected = dragStart + value.predictedEndTranslation.width
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                offset = projected < -revealWidth * 0.45 ? -revealWidth : 0
                            }
                            dragStart = offset
                        }
                )
        }
        .clipped()
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: offset)
    }

    private func close() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { offset = 0 }
        dragStart = 0
    }
}

/// Small inline press button used for primary row actions (Mark paid, Skip, Edit...).
struct HatiActionChip: View {
    let title: String
    let icon: String
    var primary: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(primary ? Color.white : HatiFormat.green)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(primary ? HatiFormat.green : Color(red: 0xf2 / 255.0, green: 0xf5 / 255.0, blue: 0xf0 / 255.0))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
