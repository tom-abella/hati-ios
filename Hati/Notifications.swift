import Foundation
import UserNotifications

enum HatiNotifications {
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    private static func schedule(id: String, title: String, body: String, at date: Date) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Manila") ?? .current
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func reschedule(reminders: [ReminderRow], plans: [PlanRow]) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        center.removeAllPendingNotificationRequests()
        let now = Date()
        for reminder in reminders where reminder.deleted_at == nil && !reminder.paid {
            guard let sendAt = HatiDate.parseISO(reminder.send_at), sendAt > now else { continue }
            await schedule(id: "hati.reminder.\(reminder.id)", title: "Hati reminder", body: "\(reminder.title) is due today.", at: sendAt)
        }
        for plan in plans where plan.deleted_at == nil && plan.kind == "bill" && !plan.paused {
            guard let time = plan.send_time, time.count == 5,
                  let sendAt = HatiDate.manilaDateTime(date: plan.next_date, time: time),
                  sendAt > now else { continue }
            await schedule(id: "hati.bill.\(plan.id).\(plan.next_date)", title: "Hati bill", body: "\(plan.name) is due.", at: sendAt)
        }
    }

    static func clear() async {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
