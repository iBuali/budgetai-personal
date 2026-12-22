import Foundation

// MARK: - Shared App Group & Snapshot Models (Main App + FALAKWidgets)

public enum FALAKWidgetGroup {
    public static let suiteName = "group.com.personal.budgetai.h6klv4u0xbpkhe31v9hk0"
    public static let snapshotKey = "falak.widget.snapshot.v1"
    public static let snapshotFileName = "falak_widget_snapshot_v1.json"
    public static let buyNowTestAmountKey = "falak.widget.buyNowTestAmount.v1"

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    public static var sharedFileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: suiteName)?
            .appendingPathComponent(snapshotFileName)
    }
}

public enum FALAKWidgetRoute: String {
    case home = "falak://home"
    case addExpense = "falak://add-expense"
    case addIncome = "falak://add-income"
    case timeMachine = "falak://time-machine"
    case wishlist = "falak://wishlist"
    case alerts = "falak://alerts"
    case bills = "falak://bills"
    case budgets = "falak://budgets"
    case accounts = "falak://accounts"

    public var url: URL? { URL(string: rawValue) }
}

public enum FALAKWidgetStatus: String, Codable, Sendable {
    case safe
    case caution
    case risk
}

public struct FALAKWidgetPoint: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var date: Date
    public var balance: Double
    public var isActual: Bool

    public init(id: Int, date: Date, balance: Double, isActual: Bool) {
        self.id = id
        self.date = date
        self.balance = balance
        self.isActual = isActual
    }
}

public struct FALAKWidgetAccount: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var kindLabel: String
    public var balance: Double
    public var isLiability: Bool

    public init(id: String, name: String, kindLabel: String, balance: Double, isLiability: Bool) {
        self.id = id
        self.name = name
        self.kindLabel = kindLabel
        self.balance = balance
        self.isLiability = isLiability
    }
}

public struct FALAKWidgetBill: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var amount: Double
    public var dueDate: Date
    public var isCard: Bool

    public init(id: String, title: String, amount: Double, dueDate: Date, isCard: Bool) {
        self.id = id
        self.title = title
        self.amount = amount
        self.dueDate = dueDate
        self.isCard = isCard
    }
}

public struct FALAKWidgetBudget: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var spent: Double
    public var limit: Double

    public var ratio: Double {
        guard limit > 0 else { return 0 }
        return spent / limit
    }

    public var remaining: Double { limit - spent }

    public init(id: String, name: String, spent: Double, limit: Double) {
        self.id = id
        self.name = name
        self.spent = spent
        self.limit = limit
    }
}

public struct FALAKWidgetWishlistItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var currentPrice: Double
    public var targetPrice: Double?
    public var priceDropPercent: Double
    public var verdictTitle: String
    public var verdictStatus: FALAKWidgetStatus

    public init(
        id: String,
        name: String,
        currentPrice: Double,
        targetPrice: Double?,
        priceDropPercent: Double,
        verdictTitle: String,
        verdictStatus: FALAKWidgetStatus
    ) {
        self.id = id
        self.name = name
        self.currentPrice = currentPrice
        self.targetPrice = targetPrice
        self.priceDropPercent = priceDropPercent
        self.verdictTitle = verdictTitle
        self.verdictStatus = verdictStatus
    }
}

public struct FALAKWidgetAlertSummary: Codable, Hashable, Sendable {
    public var unreadCount: Int
    public var totalCount: Int
    public var topTitle: String?
    public var topMessage: String?
    public var topStatus: FALAKWidgetStatus

    public init(unreadCount: Int, totalCount: Int, topTitle: String?, topMessage: String?, topStatus: FALAKWidgetStatus) {
        self.unreadCount = unreadCount
        self.totalCount = totalCount
        self.topTitle = topTitle
        self.topMessage = topMessage
        self.topStatus = topStatus
    }
}

public struct FALAKWidgetSnapshot: Codable, Hashable, Sendable {
    public var updatedAt: Date
    public var currency: String
    public var hasData: Bool
    public var isSynced: Bool = true

    // Payday & Safe to Spend
    public var safeToSpendPerDay: Double
    public var spentToday: Double
    public var dailyLimit: Double
    public var remainingToday: Double
    public var safeMonthlyTotal: Double
    public var safeDaysLeft: Int
    public var startingBalance: Double
    public var projectedEndBalance: Double
    public var expectedEndBalance: Double
    public var lowestBalance: Double
    public var bandLowEndBalance: Double
    public var bandHighEndBalance: Double
    public var hasVariableBand: Bool
    public var daysUntilPayday: Int
    public var horizonEnd: Date
    public var cycleStatus: FALAKWidgetStatus
    public var cycleStatusTitle: String
    public var projectionPoints: [FALAKWidgetPoint]

    // Net Worth & Accounts
    public var netWorth: Double
    public var totalAssets: Double
    public var totalLiabilities: Double
    public var topAccounts: [FALAKWidgetAccount]

    // Upcoming Bills
    public var upcomingBills: [FALAKWidgetBill]

    // Budgets
    public var totalBudgetSpent: Double
    public var totalBudgetLimit: Double
    public var topBudgets: [FALAKWidgetBudget]

    // Wishlist
    public var topWishlistItem: FALAKWidgetWishlistItem?

    // Alerts
    public var alertSummary: FALAKWidgetAlertSummary

    public init(
        updatedAt: Date,
        currency: String,
        hasData: Bool,
        isSynced: Bool = true,
        safeToSpendPerDay: Double,
        spentToday: Double = 0,
        dailyLimit: Double = 0,
        remainingToday: Double = 0,
        safeMonthlyTotal: Double = 0,
        safeDaysLeft: Int = 1,
        startingBalance: Double,
        projectedEndBalance: Double,
        expectedEndBalance: Double,
        lowestBalance: Double,
        bandLowEndBalance: Double,
        bandHighEndBalance: Double,
        hasVariableBand: Bool,
        daysUntilPayday: Int,
        horizonEnd: Date,
        cycleStatus: FALAKWidgetStatus,
        cycleStatusTitle: String,
        projectionPoints: [FALAKWidgetPoint],
        netWorth: Double,
        totalAssets: Double,
        totalLiabilities: Double,
        topAccounts: [FALAKWidgetAccount],
        upcomingBills: [FALAKWidgetBill],
        totalBudgetSpent: Double,
        totalBudgetLimit: Double,
        topBudgets: [FALAKWidgetBudget],
        topWishlistItem: FALAKWidgetWishlistItem?,
        alertSummary: FALAKWidgetAlertSummary
    ) {
        self.updatedAt = updatedAt
        self.currency = currency
        self.hasData = hasData
        self.isSynced = isSynced
        self.safeToSpendPerDay = safeToSpendPerDay
        self.spentToday = spentToday
        self.dailyLimit = dailyLimit
        self.remainingToday = remainingToday
        self.safeMonthlyTotal = safeMonthlyTotal
        self.safeDaysLeft = safeDaysLeft
        self.startingBalance = startingBalance
        self.projectedEndBalance = projectedEndBalance
        self.expectedEndBalance = expectedEndBalance
        self.lowestBalance = lowestBalance
        self.bandLowEndBalance = bandLowEndBalance
        self.bandHighEndBalance = bandHighEndBalance
        self.hasVariableBand = hasVariableBand
        self.daysUntilPayday = daysUntilPayday
        self.horizonEnd = horizonEnd
        self.cycleStatus = cycleStatus
        self.cycleStatusTitle = cycleStatusTitle
        self.projectionPoints = projectionPoints
        self.netWorth = netWorth
        self.totalAssets = totalAssets
        self.totalLiabilities = totalLiabilities
        self.topAccounts = topAccounts
        self.upcomingBills = upcomingBills
        self.totalBudgetSpent = totalBudgetSpent
        self.totalBudgetLimit = totalBudgetLimit
        self.topBudgets = topBudgets
        self.topWishlistItem = topWishlistItem
        self.alertSummary = alertSummary
    }

    public static func load() -> FALAKWidgetSnapshot? {
        // Prefer the shared App Group container file (more reliable than CFPreferences cache across processes).
        if let url = FALAKWidgetGroup.sharedFileURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(FALAKWidgetSnapshot.self, from: data) {
            return decoded
        }
        guard let data = FALAKWidgetGroup.defaults.data(forKey: FALAKWidgetGroup.snapshotKey) else {
            return nil
        }
        return try? JSONDecoder().decode(FALAKWidgetSnapshot.self, from: data)
    }

    public func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        FALAKWidgetGroup.defaults.set(data, forKey: FALAKWidgetGroup.snapshotKey)
        FALAKWidgetGroup.defaults.synchronize()
        if let url = FALAKWidgetGroup.sharedFileURL {
            try? data.write(to: url, options: [.atomic])
        }
    }

    /// Empty truthful snapshot shown on real Home/Lock Screen widgets before the app writes real data.
    public static var empty: FALAKWidgetSnapshot {
        let now = Date()
        return FALAKWidgetSnapshot(
            updatedAt: now,
            currency: "BHD",
            hasData: false,
            isSynced: false,
            safeToSpendPerDay: 0,
            spentToday: 0,
            dailyLimit: 0,
            remainingToday: 0,
            safeMonthlyTotal: 0,
            safeDaysLeft: 0,
            startingBalance: 0,
            projectedEndBalance: 0,
            expectedEndBalance: 0,
            lowestBalance: 0,
            bandLowEndBalance: 0,
            bandHighEndBalance: 0,
            hasVariableBand: false,
            daysUntilPayday: 0,
            horizonEnd: now,
            cycleStatus: .safe,
            cycleStatusTitle: "Sync",
            projectionPoints: [],
            netWorth: 0,
            totalAssets: 0,
            totalLiabilities: 0,
            topAccounts: [],
            upcomingBills: [],
            totalBudgetSpent: 0,
            totalBudgetLimit: 0,
            topBudgets: [],
            topWishlistItem: nil,
            alertSummary: FALAKWidgetAlertSummary(unreadCount: 0, totalCount: 0, topTitle: nil, topMessage: nil, topStatus: .safe)
        )
    }

    public var dailyProgress: Double {
        if dailyLimit <= 0.0005 { return spentToday > 0.0005 ? 1.0 : 0.0 }
        return max(0, spentToday / dailyLimit)
    }

    /// Maximum purchase amount before payday that keeps committed & lowest balances >= 0.
    public var maxSafePurchase: Double {
        max(0, min(projectedEndBalance, lowestBalance))
    }

    /// Quick 1-month verdict matching Time Machine's inline Buy Now? formula.
    public func evaluateBuyNow(amount: Double) -> (status: FALAKWidgetStatus, title: String, expectedAfter: Double) {
        let a = max(0, amount)
        let committedAfter = projectedEndBalance - a
        let lowestAfter = lowestBalance - a
        let expectedAfter = expectedEndBalance - a
        let bandLowAfter = bandLowEndBalance - a
        let safePerDayAfter = max(0, committedAfter) / Double(max(1, daysUntilPayday))
        let buffer = max(10.0, max(0, startingBalance) * 0.15)

        if lowestAfter < -0.0005 || committedAfter < -0.0005 {
            return (.risk, "Risky", expectedAfter)
        } else if hasVariableBand && expectedAfter < -0.0005 {
            return (.caution, "Caution", expectedAfter)
        } else if hasVariableBand && bandLowAfter < -0.0005 {
            return (.caution, "Caution", expectedAfter)
        } else if committedAfter < buffer || safePerDayAfter < 2.0 {
            return (.caution, "Caution", expectedAfter)
        } else {
            return (.safe, "Safe to buy", expectedAfter)
        }
    }

    public static var placeholder: FALAKWidgetSnapshot {
        let now = Date()
        let cal = Calendar.current
        let horizon = cal.date(byAdding: .day, value: 9, to: now) ?? now
        let points: [FALAKWidgetPoint] = (-6...9).map { offset in
            let d = cal.date(byAdding: .day, value: offset, to: now) ?? now
            let bal = offset <= 0 ? 480.0 - Double(offset + 6) * 28.0 : max(85.0, 312.0 - Double(offset) * 18.0)
            return FALAKWidgetPoint(id: offset + 10, date: d, balance: bal, isActual: offset <= 0)
        }
        return FALAKWidgetSnapshot(
            updatedAt: now,
            currency: "BHD",
            hasData: true,
            safeToSpendPerDay: 18.450,
            spentToday: 12.250,
            dailyLimit: 18.450,
            remainingToday: 6.200,
            safeMonthlyTotal: 166.050,
            safeDaysLeft: 9,
            startingBalance: 312.500,
            projectedEndBalance: 166.050,
            expectedEndBalance: 124.800,
            lowestBalance: 166.050,
            bandLowEndBalance: 92.400,
            bandHighEndBalance: 151.200,
            hasVariableBand: true,
            daysUntilPayday: 9,
            horizonEnd: horizon,
            cycleStatus: .safe,
            cycleStatusTitle: "On track",
            projectionPoints: points,
            netWorth: 2450.250,
            totalAssets: 3120.750,
            totalLiabilities: 670.500,
            topAccounts: [
                FALAKWidgetAccount(id: "a1", name: "BisB Main", kindLabel: "Bank", balance: 1820.500, isLiability: false),
                FALAKWidgetAccount(id: "a2", name: "Savings", kindLabel: "Savings", balance: 1300.250, isLiability: false),
                FALAKWidgetAccount(id: "a3", name: "Visa Infinite", kindLabel: "Card", balance: 670.500, isLiability: true)
            ],
            upcomingBills: [
                FALAKWidgetBill(id: "b1", title: "Internet", amount: 22.000, dueDate: cal.date(byAdding: .day, value: 2, to: now) ?? now, isCard: false),
                FALAKWidgetBill(id: "b2", title: "Mobile Plan", amount: 14.500, dueDate: cal.date(byAdding: .day, value: 5, to: now) ?? now, isCard: false),
                FALAKWidgetBill(id: "b3", title: "Visa Due", amount: 75.000, dueDate: cal.date(byAdding: .day, value: 7, to: now) ?? now, isCard: true)
            ],
            totalBudgetSpent: 285.000,
            totalBudgetLimit: 450.000,
            topBudgets: [
                FALAKWidgetBudget(id: "g1", name: "Groceries", spent: 92.000, limit: 120.000),
                FALAKWidgetBudget(id: "g2", name: "Dining", spent: 54.000, limit: 60.000),
                FALAKWidgetBudget(id: "g3", name: "Shopping", spent: 45.000, limit: 100.000)
            ],
            topWishlistItem: FALAKWidgetWishlistItem(
                id: "w1",
                name: "AirPods Pro",
                currentPrice: 89.000,
                targetPrice: 80.000,
                priceDropPercent: 11,
                verdictTitle: "Safe to buy",
                verdictStatus: .safe
            ),
            alertSummary: FALAKWidgetAlertSummary(
                unreadCount: 2,
                totalCount: 3,
                topTitle: "Dining at 90%",
                topMessage: "BD 6.000 left in your monthly budget.",
                topStatus: .caution
            )
        )
    }
}

public enum FALAKWidgetFormat {
    public static func digits(for currency: String) -> Int {
        switch currency.uppercased() {
        case "BHD", "KWD", "OMR": return 3
        case "JPY": return 0
        default: return 2
        }
    }

    public static func symbol(for currency: String) -> String {
        switch currency.uppercased() {
        case "BHD": return "BD"
        case "SAR": return "SAR"
        case "AED": return "AED"
        case "KWD": return "KD"
        case "QAR": return "QR"
        case "OMR": return "OMR"
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return currency.uppercased()
        }
    }

    public static func money(_ value: Double, _ currency: String, decimals: Int? = nil) -> String {
        let d = decimals ?? digits(for: currency)
        let rounded = (abs(value) * pow(10, Double(d))).rounded() / pow(10, Double(d))
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = d
        f.maximumFractionDigits = d
        let num = f.string(from: NSNumber(value: rounded)) ?? String(format: "%.\(d)f", rounded)
        let sign = (value < 0 && rounded > 0) ? "−" : ""
        let sym = symbol(for: currency)
        let gap = sym.count == 1 ? "" : " "
        return "\(sign)\(sym)\(gap)\(num)"
    }

    public static func compact(_ value: Double, _ currency: String) -> String {
        let d = abs(value) >= 1000 ? 0 : (abs(value) >= 100 ? 0 : 1)
        return money(value, currency, decimals: d)
    }
}
