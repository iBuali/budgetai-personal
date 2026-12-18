import Foundation
import UserNotifications

enum Notifier {
    private static let sentInsightsAlertsKey = "falak.notifications.sentInsightsAlerts.v1"
    private static let foregroundDelegate = ForegroundNotificationDelegate()

    final class ForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            willPresent notification: UNNotification
        ) async -> UNNotificationPresentationOptions {
            [.banner, .list, .sound, .badge]
        }
    }

    static func configureDelegate() {
        UNUserNotificationCenter.current().delegate = foregroundDelegate
    }

    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func requestAuthorizationIfNeeded() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = await requestAuthorization()
        }
    }

    static func post(title: String, body: String, id: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }

    /// Posts local notifications for new high/critical Insights & Alerts items when enabled in Settings.
    /// Deduplicates by alert ID per calendar day so foreground refreshes never spam the user.
    static func notifyInsightsAlertsIfNeeded(
        _ alerts: [FinancialAlert],
        now: Date = .now,
        defaults: UserDefaults = .standard
    ) async {
        guard AppSettings.insightsAlerts else { return }
        let eligible = alerts.filter { alert in
            guard alert.priority == .critical || alert.priority == .high else { return false }
            // Dedicated toggles handle wishlist price changes, bill due reminders, and budget thresholds.
            switch alert.category {
            case .wishlistOpportunity, .billDue, .budgetWarning:
                return false
            default:
                return true
            }
        }
        guard !eligible.isEmpty else { return }

        let comps = Calendar.current.dateComponents([.year, .month, .day], from: now)
        let dayKey = "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
        var sentMap = (defaults.dictionary(forKey: sentInsightsAlertsKey) as? [String: String]) ?? [:]
        var postedAny = false
        var checkedAuth = false

        // Keep map compact by pruning entries from previous days.
        sentMap = sentMap.filter { $0.value == dayKey }

        for alert in eligible {
            guard sentMap[alert.id] != dayKey else { continue }
            if !checkedAuth {
                await requestAuthorizationIfNeeded()
                checkedAuth = true
            }
            sentMap[alert.id] = dayKey
            postedAny = true
            post(
                title: alert.title,
                body: alert.explanation,
                id: "insight-\(alert.id)-\(dayKey)"
            )
        }

        if postedAny {
            defaults.set(sentMap, forKey: sentInsightsAlertsKey)
        }
    }

    /// One reminder per bill at 9:00 the day before it's due.
    static func rescheduleBills(_ bills: [Bill]) {
        let center = UNUserNotificationCenter.current()
        let items = bills.map { (id: $0.id.uuidString, name: $0.name, amount: $0.amount, due: $0.nextDueDate, on: $0.remindersOn) }
        let enabled = AppSettings.billReminders
        let code = AppSettings.currency
        Task {
            let requests = await center.pendingNotificationRequests()
            let old = requests.map(\.identifier).filter { $0.hasPrefix("bill-") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard enabled else { return }
            let cal = Calendar.current
            for item in items where item.on {
                guard let dayBefore = cal.date(byAdding: .day, value: -1, to: item.due) else { continue }
                var comps = cal.dateComponents([.year, .month, .day], from: dayBefore)
                comps.hour = 9
                guard let fire = cal.date(from: comps), fire > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = "\(item.name) is due tomorrow"
                content.body = "\(Money.format(item.amount, code)) will be due. Tap to review your bills."
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: "bill-\(item.id)", content: content, trigger: trigger))
            }
        }
    }

    /// Schedules monthly payment due reminders for Visa / credit card and loan accounts.
    static func rescheduleCreditCards(_ accounts: [Account]) {
        let center = UNUserNotificationCenter.current()
        struct LiabilityReminderItem {
            let id: String
            let name: String
            let kind: AccountKind
            let balance: Double
            let monthlyInstallment: Double
            let daysBefore: Int
            let dueDates: [Date]
        }
        let items: [LiabilityReminderItem] = accounts
            .filter { $0.kind.isLiability && $0.paymentDueReminder }
            .map {
                LiabilityReminderItem(
                    id: $0.id.uuidString,
                    name: $0.name.isEmpty ? ($0.kind == .loan ? "Loan" : "Visa Card") : $0.name,
                    kind: $0.kind,
                    balance: $0.balance,
                    monthlyInstallment: $0.loanMonthlyInstallment,
                    daysBefore: max(0, $0.paymentReminderDaysBefore),
                    dueDates: $0.upcomingDueDates(count: 6)
                )
            }
        let enabled = AppSettings.paymentDueAlerts
        let code = AppSettings.currency
        Task {
            let requests = await center.pendingNotificationRequests()
            let old = requests.map(\.identifier).filter { $0.hasPrefix("cc-due-") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard enabled, !items.isEmpty else { return }
            let cal = Calendar.current
            let now = Date()
            for item in items {
                for (idx, due) in item.dueDates.enumerated() {
                    let dueLabel = due.formatted(.dateTime.month(.abbreviated).day())
                    if let fireDay = cal.date(byAdding: .day, value: -item.daysBefore, to: due) {
                        var comps = cal.dateComponents([.year, .month, .day], from: fireDay)
                        comps.hour = 9
                        comps.minute = 0
                        if let fire = cal.date(from: comps), fire > now {
                            let content = UNMutableNotificationContent()
                            let what = item.kind == .loan ? "installment" : "payment"
                            if item.daysBefore == 0 {
                                content.title = "\(item.name) \(what) due today"
                            } else {
                                content.title = "\(item.name) \(what) due in \(item.daysBefore) day\(item.daysBefore == 1 ? "" : "s")"
                            }
                            if item.kind == .loan {
                                if item.monthlyInstallment > 0.0005 && idx == 0 && item.balance > 0.0005 {
                                    content.body = "Installment: \(Money.format(item.monthlyInstallment, code)) · Remaining: \(Money.format(item.balance, code)). Due by \(dueLabel)."
                                } else if idx == 0 && item.balance > 0.0005 {
                                    content.body = "Remaining loan balance: \(Money.format(item.balance, code)). Due by \(dueLabel)."
                                } else {
                                    content.body = "Your \(item.name) loan installment is due by \(dueLabel)."
                                }
                            } else {
                                if idx == 0 && item.balance > 0.0005 {
                                    content.body = "Balance owed: \(Money.format(item.balance, code)). Pay by \(dueLabel) before the bank deducts late fees."
                                } else {
                                    content.body = "Pay your \(item.name) balance by \(dueLabel) before the bank deducts late fees."
                                }
                            }
                            content.sound = .default
                            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                            try? await center.add(UNNotificationRequest(identifier: "cc-due-\(item.id)-\(idx)", content: content, trigger: trigger))
                        }
                    }
                    // Also add a same-day morning reminder on the due date itself if the primary alert was days earlier
                    if item.daysBefore > 0 {
                        var dueComps = cal.dateComponents([.year, .month, .day], from: due)
                        dueComps.hour = 9
                        dueComps.minute = 0
                        if let dueFire = cal.date(from: dueComps), dueFire > now {
                            let content = UNMutableNotificationContent()
                            content.title = "\(item.name) payment is due today"
                            content.body = "Complete your \(item.name) payment today before the bank deducts fees."
                            content.sound = .default
                            let trigger = UNCalendarNotificationTrigger(dateMatching: dueComps, repeats: false)
                            try? await center.add(UNNotificationRequest(identifier: "cc-due-today-\(item.id)-\(idx)", content: content, trigger: trigger))
                        }
                    }
                }
            }
        }
    }
}
