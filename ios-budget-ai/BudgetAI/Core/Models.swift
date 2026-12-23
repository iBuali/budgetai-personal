import Foundation
import SwiftData
import SwiftUI

// MARK: - Categories

/// A category key. Built-ins are static constants; custom categories and sub-categories
/// are user-created (`CustomCategory`) and resolved through `CategoryRegistry`.
struct SpendCategory: Hashable, Identifiable {
    let rawValue: String
    var id: String { rawValue }

    private init(key: String) { rawValue = key }

    /// Returns nil for unknown keys (e.g. a deleted custom category).
    init?(rawValue: String) {
        guard SpendCategory.builtInInfo[rawValue] != nil || CategoryRegistry.shared.info(rawValue) != nil else { return nil }
        self.rawValue = rawValue
    }

    /// Resolves any category key or label (including "unknown" / empty) to a valid `SpendCategory`,
    /// defaulting to `.other` without requiring user review.
    static func resolve(_ raw: String?) -> SpendCategory {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed.caseInsensitiveCompare("unknown") == .orderedSame {
            return .other
        }
        if let direct = SpendCategory(rawValue: trimmed) {
            return direct
        }
        let lower = trimmed.lowercased()
        if let lowerDirect = SpendCategory(rawValue: lower) {
            return lowerDirect
        }
        if let byTitle = allCases.first(where: { $0.title.caseInsensitiveCompare(trimmed) == .orderedSame || $0.shortTitle.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return byTitle
        }
        return .other
    }

    static func unchecked(_ key: String) -> SpendCategory { SpendCategory(key: key) }

    static let groceries = SpendCategory(key: "groceries")
    static let dining = SpendCategory(key: "dining")
    static let transport = SpendCategory(key: "transport")
    static let shopping = SpendCategory(key: "shopping")
    static let bills = SpendCategory(key: "bills")
    static let housing = SpendCategory(key: "housing")
    static let health = SpendCategory(key: "health")
    static let entertainment = SpendCategory(key: "entertainment")
    static let subscriptions = SpendCategory(key: "subscriptions")
    static let education = SpendCategory(key: "education")
    static let travel = SpendCategory(key: "travel")
    static let visaTransfer = SpendCategory(key: "visa_transfer")
    static let internalTransfer = SpendCategory(key: "internal_transfer")
    static let transfers = SpendCategory(key: "transfers")
    static let transferIn = SpendCategory(key: "transfer_in")
    static let income = SpendCategory(key: "income")
    static let other = SpendCategory(key: "other")

    static let builtIns: [SpendCategory] = [.groceries, .dining, .transport, .shopping, .bills, .housing, .health,
                                            .entertainment, .subscriptions, .education, .travel, .transfers, .transferIn, .internalTransfer, .visaTransfer, .income, .other]

    struct Info {
        var title: String
        var shortTitle: String
        var symbol: String
        var emoji: String
        var color: Color
        var isEssential: Bool
        var isIncome: Bool
        var isTransfer: Bool = false
        var parentKey: String
    }

    static let builtInHex: [String: Int] = [
        "groceries": 0x22A565,
        "dining": 0xF08A24,
        "transport": 0x2F6BFF,
        "shopping": 0x8B5CF6,
        "bills": 0xE9A23B,
        "housing": 0x0EA5A4,
        "health": 0xEC4899,
        "entertainment": 0x6366F1,
        "subscriptions": 0xF05252,
        "education": 0x0891B2,
        "travel": 0x0EA5E9,
        "visa_transfer": 0xF08A24,
        "internal_transfer": 0x1E3FAE,
        "transfers": 0x6B7385,
        "transfer_in": 0x0EA5A4,
        "income": 0x2BB673,
        "other": 0x8A93A6,
    ]

    static let internalTransferColor = Color(light: Color(hex: 0x2563EB), dark: Color(hex: 0xB44CFF))

    static let builtInInfo: [String: Info] = [
        "groceries": Info(title: "Groceries", shortTitle: "Groceries", symbol: "cart.fill", emoji: "", color: Color(hex: 0x22A565), isEssential: true, isIncome: false, parentKey: ""),
        "dining": Info(title: "Food & Dining", shortTitle: "Food", symbol: "fork.knife", emoji: "", color: Color(hex: 0xF08A24), isEssential: false, isIncome: false, parentKey: ""),
        "transport": Info(title: "Transport", shortTitle: "Transport", symbol: "car.fill", emoji: "", color: Color(hex: 0x2F6BFF), isEssential: true, isIncome: false, parentKey: ""),
        "shopping": Info(title: "Shopping", shortTitle: "Shopping", symbol: "bag.fill", emoji: "", color: Color(hex: 0x8B5CF6), isEssential: false, isIncome: false, parentKey: ""),
        "bills": Info(title: "Bills & Utilities", shortTitle: "Bills", symbol: "bolt.fill", emoji: "", color: Color(hex: 0xE9A23B), isEssential: true, isIncome: false, parentKey: ""),
        "housing": Info(title: "Rent & Housing", shortTitle: "Housing", symbol: "house.fill", emoji: "", color: Color(hex: 0x0EA5A4), isEssential: true, isIncome: false, parentKey: ""),
        "health": Info(title: "Health", shortTitle: "Health", symbol: "cross.case.fill", emoji: "", color: Color(hex: 0xEC4899), isEssential: true, isIncome: false, parentKey: ""),
        "entertainment": Info(title: "Entertainment", shortTitle: "Entertainment", symbol: "popcorn.fill", emoji: "", color: Color(hex: 0x6366F1), isEssential: false, isIncome: false, parentKey: ""),
        "subscriptions": Info(title: "Subscriptions", shortTitle: "Subscriptions", symbol: "play.rectangle.fill", emoji: "", color: Color(hex: 0xF05252), isEssential: false, isIncome: false, parentKey: ""),
        "education": Info(title: "Education", shortTitle: "Education", symbol: "graduationcap.fill", emoji: "", color: Color(hex: 0x0891B2), isEssential: true, isIncome: false, parentKey: ""),
        "travel": Info(title: "Travel", shortTitle: "Travel", symbol: "airplane", emoji: "", color: Color(hex: 0x0EA5E9), isEssential: false, isIncome: false, parentKey: ""),
        "visa_transfer": Info(title: "Transfer to Visa Card", shortTitle: "Visa Card", symbol: "creditcard.fill", emoji: "", color: Color(hex: 0xF08A24), isEssential: false, isIncome: false, isTransfer: true, parentKey: ""),
        "internal_transfer": Info(title: "Internal Transfer", shortTitle: "Internal", symbol: "arrow.left.arrow.right.circle.fill", emoji: "", color: internalTransferColor, isEssential: false, isIncome: false, isTransfer: true, parentKey: ""),
        "transfers": Info(title: "Transfer Out", shortTitle: "Transfer Out", symbol: "arrow.up.right", emoji: "", color: Color(hex: 0x6B7385), isEssential: false, isIncome: false, isTransfer: true, parentKey: ""),
        "transfer_in": Info(title: "Transfer In", shortTitle: "Transfer In", symbol: "arrow.down.left", emoji: "", color: Color(hex: 0x0EA5A4), isEssential: false, isIncome: false, isTransfer: true, parentKey: ""),
        "income": Info(title: "Income", shortTitle: "Income", symbol: "arrow.down", emoji: "", color: Color(hex: 0x2BB673), isEssential: false, isIncome: true, parentKey: ""),
        "other": Info(title: "Other", shortTitle: "Other", symbol: "square.grid.2x2.fill", emoji: "", color: Color(hex: 0x8A93A6), isEssential: false, isIncome: false, parentKey: ""),
    ]

    var info: Info {
        CategoryRegistry.shared.info(rawValue) ?? SpendCategory.builtInInfo[rawValue]
            ?? Info(title: "Other", shortTitle: "Other", symbol: "square.grid.2x2.fill", emoji: "", color: Color(hex: 0x8A93A6), isEssential: false, isIncome: false, parentKey: "")
    }

    var title: String { info.title }
    var shortTitle: String { info.shortTitle }
    var symbol: String { info.symbol }
    var emoji: String { info.emoji }
    var color: Color { info.color }
    /// Essential spending is protected when calculating Safe to Spend.
    var isEssential: Bool { info.isEssential }
    var isIncomeCategory: Bool { info.isIncome }
    var isTransferCategory: Bool { info.isTransfer }
    var isBuiltIn: Bool { SpendCategory.builtInInfo[rawValue] != nil }
    var isSubcategory: Bool { false }
    var parent: SpendCategory? { nil }
    var subcategories: [SpendCategory] { [] }

    /// Top-level categories (built-in + custom).
    static var allCases: [SpendCategory] {
        builtIns + CategoryRegistry.shared.topLevel.filter { c in SpendCategory.builtInInfo[c.rawValue] == nil && !c.isIncomeCategory } + CategoryRegistry.shared.topLevel.filter { c in SpendCategory.builtInInfo[c.rawValue] == nil && c.isIncomeCategory }
    }
    static func isTransferKey(_ raw: String) -> Bool {
        if raw == "transfers" || raw == "transfer_in" || raw == "internal_transfer" || raw == "visa_transfer" {
            return true
        }
        return CategoryRegistry.shared.info(raw)?.isTransfer ?? false
    }

    static var expenseCases: [SpendCategory] { allCases.filter { !$0.isIncomeCategory && !$0.isTransferCategory } }
    static var incomeCases: [SpendCategory] { allCases.filter { $0.isIncomeCategory && !$0.isTransferCategory } }
    static var transferCases: [SpendCategory] { allCases.filter(\.isTransferCategory) }
}

/// User-created category or sub-category (parentKey set).
@Model
final class CustomCategory {
    var id: UUID = UUID()
    var key: String = ""
    var name: String = ""
    var emoji: String = ""
    var colorHex: Int = 0x1E3FAE
    var parentKey: String = ""
    var isIncome: Bool = false
    var isTransfer: Bool = false
    var isEssential: Bool = false
    var createdAt: Date = Date()

    init(name: String, emoji: String, colorHex: Int, parentKey: String = "", isIncome: Bool = false, isTransfer: Bool = false, isEssential: Bool = false, key: String? = nil) {
        let id = UUID()
        self.id = id
        self.key = key ?? ("c-" + id.uuidString.prefix(8).lowercased())
        self.name = name
        self.emoji = emoji
        self.colorHex = colorHex
        self.parentKey = parentKey
        self.isIncome = isIncome
        self.isTransfer = isTransfer
        self.isEssential = isEssential
        self.createdAt = Date()
    }
}

/// In-memory, observable cache of custom categories so lookups are cheap everywhere.
@Observable
final class CategoryRegistry {
    static let shared = CategoryRegistry()

    private(set) var infos: [String: SpendCategory.Info] = [:]
    private(set) var order: [String] = []

    func info(_ key: String) -> SpendCategory.Info? { infos[key] }

    var topLevel: [SpendCategory] {
        order.filter { infos[$0]?.parentKey.isEmpty == true }.map(SpendCategory.unchecked)
    }

    func children(of key: String) -> [SpendCategory] {
        order.filter { infos[$0]?.parentKey == key }.map(SpendCategory.unchecked)
    }

    func reload(context: ModelContext) {
        let items = (try? context.fetch(FetchDescriptor<CustomCategory>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        var map: [String: SpendCategory.Info] = [:]
        var topKeys: [String] = []
        for c in items where c.parentKey.isEmpty {
            let symbol = SpendCategory.builtInInfo[c.key]?.symbol ?? "tag.fill"
            map[c.key] = SpendCategory.Info(
                title: c.name, shortTitle: c.name, symbol: symbol,
                emoji: c.emoji,
                color: Color(hex: UInt32(c.colorHex)),
                isEssential: c.isEssential,
                isIncome: c.isIncome,
                isTransfer: c.isTransfer,
                parentKey: "")
            topKeys.append(c.key)
        }
        infos = map
        order = topKeys
    }
}

// MARK: - Accounts

enum AccountKind: String, CaseIterable, Identifiable {
    case cash, bank, investment, property, otherAsset, loan, creditCard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cash: "Cash"
        case .bank: "Bank account"
        case .investment: "Investment"
        case .property: "Property & vehicles"
        case .otherAsset: "Other asset"
        case .loan: "Loan"
        case .creditCard: "Credit card"
        }
    }

    var symbol: String {
        switch self {
        case .cash: "banknote.fill"
        case .bank: "building.columns.fill"
        case .investment: "chart.line.uptrend.xyaxis"
        case .property: "car.fill"
        case .otherAsset: "shippingbox.fill"
        case .loan: "doc.text.fill"
        case .creditCard: "creditcard.fill"
        }
    }

    var color: Color {
        switch self {
        case .cash: Color(hex: 0x22A565)
        case .bank: Theme.cobalt
        case .investment: Color(hex: 0x8B5CF6)
        case .property: Color(hex: 0x0EA5A4)
        case .otherAsset: Color(hex: 0x8A93A6)
        case .loan: Theme.negative
        case .creditCard: Color(hex: 0xF08A24)
        }
    }

    var isLiability: Bool { self == .loan || self == .creditCard }
    /// Money that can actually be spent today.
    var isLiquid: Bool { self == .cash || self == .bank }
}

@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = AccountKind.bank.rawValue
    var institution: String = ""
    /// For liabilities this is the amount owed (positive).
    var balance: Double = 0
    var createdAt: Date = Date()
    var emoji: String = ""
    /// Last digits of the card/account as they appear in bank SMS, used to route imports.
    var smsMatch: String = ""
    /// Full or masked IBAN stored on the account (e.g. BH85BIBB00100001233876) for accurate full/masked/suffix IBAN recognition.
    var iban: String = ""
    /// Whether this account's balance is included in Net Worth calculations.
    var includeInNetWorth: Bool = true
    /// Whether to notify the user before the payment due date (Visa card or Loan) so they can pay on time.
    var paymentDueReminder: Bool = false
    /// Next payment due date for a credit card or loan (repeats monthly).
    var paymentDueDate: Date = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    /// How many days before `paymentDueDate` to send the payment reminder notification.
    var paymentReminderDaysBefore: Int = 3
    /// Total credit limit for a Visa / credit card account.
    var creditLimit: Double = 0
    /// Total original principal amount for a loan account.
    var loanTotalAmount: Double = 0
    /// Scheduled monthly installment amount for a loan account.
    var loanMonthlyInstallment: Double = 0
    /// Comma-separated keywords or loan numbers to match in bank SMS (e.g. "400001377387, Murabaha").
    var loanKeywordsRaw: String = ""
    /// Automatically record and deduct the monthly loan installment on the chosen due date even without SMS.
    var loanAutoDeduct: Bool = false
    /// Optional source bank/cash account to deduct the automatic monthly loan installment from.
    var loanAutoDeductAccountID: UUID? = nil
    /// Timestamp when the current cycle's loan installment was paid (via SMS, manual payment, or auto-deduct).
    var lastLoanInstallmentPaidAt: Date? = nil
    /// Transaction ID of the recorded loan installment for the current cycle (prevents double deduction).
    var lastLoanInstallmentTxID: UUID? = nil
    /// True if the current cycle's loan installment was created by automatic date-based deduction.
    var lastLoanInstallmentWasAuto: Bool = false

    init(name: String, kind: AccountKind, institution: String = "", balance: Double, emoji: String = "", includeInNetWorth: Bool = true) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.institution = institution
        self.balance = balance
        self.createdAt = Date()
        self.emoji = emoji
        self.includeInNetWorth = includeInNetWorth
        self.paymentDueDate = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .bank }
        set { kindRaw = newValue.rawValue }
    }

    // MARK: - Visa Card & Loan Metrics

    /// Used (owed) balance on a Visa / credit card.
    var cardUsedBalance: Double { max(0, balance) }

    /// Configured credit limit on a Visa / credit card.
    var cardLimit: Double { max(0, creditLimit) }

    /// Remaining available credit on a Visa / credit card.
    var cardRemainingBalance: Double {
        cardLimit > 0 ? max(0, cardLimit - cardUsedBalance) : 0
    }

    /// Fraction of the credit card limit currently used (0...1).
    var cardUsedProgress: Double {
        cardLimit > 0 ? min(1, max(0, cardUsedBalance / cardLimit)) : 0
    }

    /// Remaining balance owed on a loan.
    var loanRemainingBalance: Double { max(0, balance) }

    /// Total loan amount (defaults to remaining balance if not explicitly configured).
    var loanOriginalAmount: Double { max(loanTotalAmount, loanRemainingBalance) }

    /// Amount already paid toward the loan.
    var loanPaidAmount: Double { max(0, loanOriginalAmount - loanRemainingBalance) }

    /// Fraction of the loan already paid off (0...1).
    var loanPaidProgress: Double {
        loanOriginalAmount > 0 ? min(1, max(0, loanPaidAmount / loanOriginalAmount)) : 0
    }

    /// Number of calendar days from `now` until `nextUpcomingDueDate`.
    func daysUntilDue(from now: Date = .now, calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: now)
        let due = nextUpcomingDueDate(from: today, calendar: calendar)
        return calendar.dateComponents([.day], from: today, to: due).day ?? 0
    }

    /// Returns the next upcoming monthly due date on or after `now` (preserving the chosen day of month).
    func nextUpcomingDueDate(from now: Date = .now, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let anchorDay = calendar.component(.day, from: paymentDueDate)
        var candidate = calendar.startOfDay(for: paymentDueDate)
        if candidate >= today {
            return candidate
        }
        var monthCursor = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
        for _ in 0..<24 {
            let maxDay = calendar.range(of: .day, in: .month, for: monthCursor)?.upperBound.advanced(by: -1) ?? 28
            var comps = calendar.dateComponents([.year, .month], from: monthCursor)
            comps.day = min(max(1, anchorDay), maxDay)
            if let d = calendar.date(from: comps), d >= today {
                candidate = d
                break
            }
            monthCursor = calendar.date(byAdding: .month, value: 1, to: monthCursor) ?? monthCursor
        }
        return candidate
    }

    /// Upcoming monthly due dates starting from `nextUpcomingDueDate`, used to schedule notifications across variable-length months.
    func upcomingDueDates(count: Int = 6, from now: Date = .now, calendar: Calendar = .current) -> [Date] {
        guard count > 0 else { return [] }
        let first = nextUpcomingDueDate(from: now, calendar: calendar)
        let anchorDay = max(calendar.component(.day, from: paymentDueDate), calendar.component(.day, from: first))
        let baseMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: first)) ?? first
        var dates: [Date] = []
        for offset in 0..<count {
            guard let targetMonth = calendar.date(byAdding: .month, value: offset, to: baseMonth) else { continue }
            let maxDay = calendar.range(of: .day, in: .month, for: targetMonth)?.upperBound.advanced(by: -1) ?? 28
            var comps = calendar.dateComponents([.year, .month], from: targetMonth)
            comps.day = min(max(1, anchorDay), maxDay)
            if let d = calendar.date(from: comps) {
                dates.append(d)
            }
        }
        return dates
    }

    /// When a credit card's balance is paid in full (or a loan installment is paid) within 20 days before its upcoming due date, move the due date to next month.
    func advanceDueDateIfPaid(on paymentDate: Date = .now, paymentAmount: Double = 0, calendar: Calendar = .current) {
        guard paymentDueReminder else { return }
        let shouldAdvance: Bool
        switch kind {
        case .creditCard:
            shouldAdvance = balance <= 0.0005
        case .loan:
            shouldAdvance = balance <= 0.0005 || (loanMonthlyInstallment > 0 && paymentAmount + 0.0005 >= loanMonthlyInstallment)
        default:
            shouldAdvance = false
        }
        guard shouldAdvance else { return }
        let payDay = calendar.startOfDay(for: paymentDate)
        let upcoming = nextUpcomingDueDate(from: payDay, calendar: calendar)
        let daysUntilDue = calendar.dateComponents([.day], from: payDay, to: upcoming).day ?? 99
        if daysUntilDue >= 0 && daysUntilDue <= 20 {
            let anchorDay = calendar.component(.day, from: paymentDueDate)
            if let nextMonth = calendar.date(byAdding: .month, value: 1, to: upcoming) {
                let maxDay = calendar.range(of: .day, in: .month, for: nextMonth)?.upperBound.advanced(by: -1) ?? 28
                var comps = calendar.dateComponents([.year, .month], from: nextMonth)
                comps.day = min(max(1, anchorDay), maxDay)
                if let advanced = calendar.date(from: comps) {
                    paymentDueDate = advanced
                }
            }
        }
    }

    /// Parsed SMS keywords / loan numbers for matching incoming loan installment SMS.
    var loanKeywords: [String] {
        get {
            let parts = (loanKeywordsRaw + "," + smsMatch)
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            var seen = Set<String>()
            return parts.filter { seen.insert($0.lowercased()).inserted }
        }
        set {
            loanKeywordsRaw = newValue.joined(separator: ", ")
        }
    }

    /// Returns true if this loan's monthly installment has already been paid for the current cycle.
    func isLoanInstallmentPaidForCurrentCycle(now: Date = .now) -> Bool {
        guard kind == .loan, let paidAt = lastLoanInstallmentPaidAt else { return false }
        return Cycle.interval(containing: now).contains(paidAt)
    }

    /// Liability amount counted directly toward Net Worth.
    /// Loans are NOT deducted directly from Net Worth before the installment transaction is received (via SMS, manual payment, or auto-deduct).
    var netWorthLiabilityAmount: Double {
        guard kind.isLiability, balance > 0 else { return 0 }
        if kind == .loan {
            return 0
        }
        return max(0, balance)
    }

    /// Liability amount reserved in Safe to Spend (unpaid monthly loan installment or credit card balance).
    func safeToSpendLiabilityAmount(now: Date = .now) -> Double {
        guard kind.isLiability, balance > 0 else { return 0 }
        if kind == .loan {
            if isLoanInstallmentPaidForCurrentCycle(now: now) { return 0 }
            return min(balance, max(0, loanMonthlyInstallment))
        }
        return max(0, balance)
    }
}

// MARK: - Transactions

enum TxSource: String, CaseIterable {
    case manual, sms, bank, bill, transfer
    case bankNotification = "BANK_NOTIFICATION"

    var isBankAlert: Bool {
        self == .sms || self == .bankNotification
    }

    var title: String {
        switch self {
        case .manual: "Added manually"
        case .sms: "Imported from bank SMS"
        case .bankNotification: "Imported from bank notification"
        case .bank: "Synced from bank"
        case .bill: "Bill payment"
        case .transfer: "Transfer"
        }
    }

    var symbol: String {
        switch self {
        case .manual: "hand.tap.fill"
        case .sms: "message.fill"
        case .bankNotification: "app.badge.fill"
        case .bank: "building.columns.fill"
        case .bill: "calendar"
        case .transfer: "arrow.left.arrow.right"
        }
    }
}

/// Fine-grained classification for bank SMS transactions.
enum SMSTransactionType: String, CaseIterable, Codable, Identifiable {
    case income = "income"
    case expense = "expense"
    case transferIn = "transfer_in"
    case transferOut = "transfer_out"
    case internalTransfer = "internal_transfer"
    case fee = "fee"
    case refund = "refund"
    case unknown = "unknown"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .income: "Income"
        case .expense: "Expense"
        case .transferIn: "Transfer In"
        case .transferOut: "Transfer Out"
        case .internalTransfer: "Internal Transfer"
        case .fee: "Fee"
        case .refund: "Refund"
        case .unknown: "Unknown (Needs Review)"
        }
    }

    /// Cases shown in the Transaction Type picker (Internal Transfer is selected as a Category instead).
    static let pickerCases: [SMSTransactionType] = [
        .income, .expense, .transferIn, .transferOut, .fee, .refund, .unknown
    ]

    var isTransferType: Bool {
        self == .transferIn || self == .transferOut || self == .internalTransfer
    }

    var isIncomeDirection: Bool {
        self == .income || self == .transferIn || self == .refund
    }

    var countsAsIncome: Bool {
        self == .income
    }

    var countsAsExpense: Bool {
        self == .expense || self == .fee
    }
}

/// Confidence level assigned by the SMS parser or user rule.
enum SMSConfidence: String, CaseIterable, Codable, Identifiable {
    case high = "high"
    case medium = "medium"
    case low = "low"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low (Review Required)"
        }
    }
}

@Model
final class MoneyTransaction {
    var id: UUID = UUID()
    var amount: Double = 0
    var isIncome: Bool = false
    var merchant: String = ""
    var categoryRaw: String = SpendCategory.other.rawValue
    var date: Date = Date()
    var note: String = ""
    var sourceRaw: String = TxSource.manual.rawValue
    var accountID: UUID?
    var isPossibleDuplicate: Bool = false
    var aiCategorized: Bool = false
    var rawText: String?
    /// Imported from SMS and waiting for the user's approval; not applied to balances yet.
    var isPending: Bool = false
    /// Destination account for transfers.
    var toAccountID: UUID?
    var subcategoryKey: String = ""
    /// Available balance reported by the bank SMS for the source account (accountID), if any.
    var smsBalance: Double?
    /// Available balance reported by the bank SMS for the destination account (toAccountID), if any.
    var smsToBalance: Double?
    /// How much the source account balance was corrected to match the bank SMS.
    var balanceAdjustment: Double = 0
    /// How much the destination account balance was corrected to match the bank SMS.
    var toBalanceAdjustment: Double = 0
    /// Detected or user-assigned SMS sender bank (kept separate from the accountID involved in the transaction).
    var smsBank: String?
    /// Raw SMS sender ID or phone number, if provided.
    var smsSender: String?
    /// Stored raw value of `SMSTransactionType`.
    var smsTransactionTypeRaw: String = ""
    /// Stored raw value of `SMSConfidence`.
    var smsConfidenceRaw: String = ""
    /// Human-readable reason explaining how the transaction was classified.
    var smsClassificationReason: String = ""
    /// Transaction reference number extracted from the SMS (e.g. BIB103KAK000KZUM).
    var smsReference: String?
    /// Card or source account suffix extracted from the SMS.
    var smsAccountSuffix: String?
    /// Recipient IBAN or destination account suffix extracted from the SMS (e.g. 0846).
    var smsRecipientSuffix: String?
    /// Linked savings goal that receives this transfer's amount automatically.
    var goalID: UUID?
    /// Linked recurring bill or subscription matched by the Subscription Matching Engine or user.
    var billID: UUID?
    /// Expected bill/subscription price at the time of matching (used to show price increase/decrease indicators).
    var billExpectedAmount: Double?
    /// Subscription review state: "", "suggestedNewBill", "confirmedBill", "rejectedBill".
    var billReviewStatusRaw: String = ""
    /// Weighted confidence score (0...1) from the Subscription Matching Engine.
    var billMatchConfidence: Double = 0
    /// Concise human-readable explanation of the subscription/bill match.
    var billMatchReason: String = ""
    /// Comma-separated UUIDs of equal-specificity conflicting TransactionRules awaiting user review.
    var ruleConflictIDsRaw: String = ""
    /// True when `smsBalance` in the SMS represents a credit card's available credit limit rather than a bank deposit balance.
    var smsBalanceIsCardLimit: Bool = false
    /// Name of the place of purchase or location (e.g. "City Centre Bahrain", "Manama").
    var locationName: String?
    /// Formatted street/city address for the transaction location, if available.
    var locationAddress: String?
    /// Latitude coordinate for the transaction location.
    var latitude: Double?
    /// Longitude coordinate for the transaction location.
    var longitude: Double?
    /// Counterparty person/entity sending funds in an incoming transfer (distinct from SMS sender ID/bank).
    var counterpartySenderName: String? = nil
    /// Counterparty person/entity receiving funds in an outgoing transfer or Fawri+.
    var counterpartyRecipientName: String? = nil
    /// Full or masked sender account number / IBAN extracted from SMS or bank notification.
    var senderAccountOrIBAN: String? = nil
    /// Full or masked recipient account number / IBAN extracted from SMS or bank notification.
    var recipientAccountOrIBAN: String? = nil
    /// Merchant or counterparty contact phone number extracted from bank notification (e.g. "+97335172088").
    var counterpartyPhone: String? = nil
    /// Sender bank name resolved from sender IBAN or notification metadata.
    var senderBankName: String? = nil
    /// Recipient bank name resolved from recipient IBAN or notification metadata.
    var recipientBankName: String? = nil
    /// Reference number(s) captured from bank app notifications (kept alongside `smsReference` so neither is lost).
    var notificationReference: String? = nil
    /// Original title from an iOS Shortcuts bank notification automation, if any.
    var notificationTitle: String? = nil
    /// Original body from an iOS Shortcuts bank notification automation, if any.
    var notificationBody: String? = nil
    /// Source application bundle identifier / name captured for a bank notification.
    var notificationAppID: String? = nil
    /// Timestamp when the bank notification was received.
    var notificationReceivedAt: Date? = nil
    /// Compact JSON dictionary mapping enriched field names to source provenance ("sms" / "BANK_NOTIFICATION").
    var fieldProvenanceRaw: String = ""

    var hasLocation: Bool {
        if let lat = latitude, let lon = longitude, abs(lat) > 0.0001 || abs(lon) > 0.0001 {
            return true
        }
        if let name = locationName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return true
        }
        return false
    }

    init(amount: Double, isIncome: Bool, merchant: String, category: SpendCategory, date: Date = .now,
         note: String = "", source: TxSource = .manual, accountID: UUID? = nil) {
        self.id = UUID()
        self.amount = abs(amount)
        self.isIncome = isIncome
        self.merchant = merchant
        self.categoryRaw = category.rawValue
        self.date = date
        self.note = note
        self.sourceRaw = source.rawValue
        self.accountID = accountID
    }

    var category: SpendCategory {
        get { SpendCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var subcategory: SpendCategory? {
        get { nil }
        set { subcategoryKey = "" }
    }

    var smsTransactionType: SMSTransactionType? {
        get { smsTransactionTypeRaw.isEmpty ? nil : SMSTransactionType(rawValue: smsTransactionTypeRaw) }
        set { smsTransactionTypeRaw = newValue?.rawValue ?? "" }
    }

    var smsConfidence: SMSConfidence? {
        get { smsConfidenceRaw.isEmpty ? nil : SMSConfidence(rawValue: smsConfidenceRaw) }
        set { smsConfidenceRaw = newValue?.rawValue ?? "" }
    }

    var effectiveTransactionType: SMSTransactionType {
        if category == .internalTransfer || category == .visaTransfer { return .internalTransfer }
        if category == .transferIn { return .transferIn }
        if let t = smsTransactionType { return t }
        if category.isTransferCategory {
            if toAccountID != nil { return .internalTransfer }
            return isIncome ? .transferIn : .transferOut
        }
        return isIncome ? .income : .expense
    }

    /// Most specific category for display (sub-category if set).
    var displayCategory: SpendCategory { subcategory ?? category }

    var isCardLimitBalance: Bool {
        smsBalanceIsCardLimit || category == .visaTransfer
    }

    var isTransfer: Bool {
        if SpendCategory.isTransferKey(categoryRaw) { return true }
        if !smsTransactionTypeRaw.isEmpty, let t = SMSTransactionType(rawValue: smsTransactionTypeRaw) { return t.isTransferType }
        return false
    }

    /// External outgoing transfer (Transfer Out or custom outgoing transfer category — excludes Internal Transfer & Visa Card Transfer).
    var isTransferOut: Bool {
        guard isTransfer, category != .internalTransfer, category != .visaTransfer, effectiveTransactionType != .internalTransfer else {
            return false
        }
        if category == .transferIn || effectiveTransactionType == .transferIn { return false }
        return category == .transfers || effectiveTransactionType == .transferOut || !isIncome
    }

    /// External incoming transfer (Transfer In — excludes Internal Transfer & Visa Card Transfer).
    var isTransferIn: Bool {
        guard isTransfer, category != .internalTransfer, category != .visaTransfer, effectiveTransactionType != .internalTransfer else {
            return false
        }
        return category == .transferIn || effectiveTransactionType == .transferIn || isIncome
    }

    var source: TxSource {
        get { TxSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var signedAmount: Double { isIncome ? amount : -amount }

    var isSpending: Bool {
        if SpendCategory.isTransferKey(categoryRaw) { return false }
        if !smsTransactionTypeRaw.isEmpty, let t = SMSTransactionType(rawValue: smsTransactionTypeRaw) {
            if t == .unknown { return !isIncome }
            return t.countsAsExpense
        }
        return !isIncome
    }

    var isOrdinaryIncome: Bool {
        if SpendCategory.isTransferKey(categoryRaw) { return false }
        if !smsTransactionTypeRaw.isEmpty, let t = SMSTransactionType(rawValue: smsTransactionTypeRaw) {
            if t == .unknown { return isIncome }
            return t.countsAsIncome
        }
        return isIncome
    }

    /// Specific review reasons if this SMS transaction needs attention before approval.
    func reviewReasons(accounts: [Account]) -> [String] {
        guard source.isBankAlert else { return isPending ? ["Waiting for approval"] : [] }
        var reasons: [String] = []
        let hasMatchedAccount = accountID != nil && (accounts.isEmpty || accounts.contains(where: { $0.id == accountID }))

        // Unknown bank sender (only if no user account matched)
        let bankClean = smsBank?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hasMatchedAccount && (bankClean == nil || bankClean?.isEmpty == true || bankClean?.lowercased().contains("unknown") == true) {
            reasons.append("Unknown sender bank")
        }

        // Unmatched account
        if accountID == nil {
            reasons.append("Unmatched account")
        }

        if reasons.isEmpty && isPending {
            reasons.append("Waiting for approval")
        }
        return reasons
    }

    /// True if this transaction is flagged in Review to be confirmed or rejected as a recurring bill/subscription.
    var needsBillReview: Bool {
        billReviewStatusRaw == "suggestedNewBill" && billID == nil
    }

    /// Conflicting equal-specificity TransactionRule IDs awaiting user selection.
    var ruleConflictIDs: [UUID] {
        get {
            ruleConflictIDsRaw.split(separator: ",")
                .compactMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        set {
            ruleConflictIDsRaw = newValue.map(\.uuidString).joined(separator: ",")
        }
    }

    /// True if multiple equally specific rules matched this transaction with different outcomes.
    var hasRuleConflict: Bool {
        !ruleConflictIDs.isEmpty
    }

    /// Difference between paid amount and expected bill/subscription amount (`> 0` price increase, `< 0` price decrease).
    var billPriceDelta: Double? {
        guard let expected = billExpectedAmount, expected > 0 else { return nil }
        let delta = amount - expected
        return abs(delta) >= 0.005 ? delta : nil
    }

    /// True if this transaction meets the quarantine criteria (unknown bank or unmatched account).
    var isUnmatchedOrUncertain: Bool {
        guard source.isBankAlert else { return isPending }
        let bankClean = smsBank?.trimmingCharacters(in: .whitespacesAndNewlines)
        let bankUnknown = accountID == nil && (bankClean == nil || bankClean?.isEmpty == true || bankClean?.lowercased().contains("unknown") == true)
        let accountUnmatched = accountID == nil
        return bankUnknown || accountUnmatched || isPending
    }
}

// MARK: - Budgets & goals

@Model
final class Budget {
    var id: UUID = UUID()
    var name: String = ""
    var categoryRaw: String = SpendCategory.groceries.rawValue
    /// Comma-separated list of SpendCategory rawValues assigned to this budget.
    var categoryKeysRaw: String = ""
    var limit: Double = 0
    var createdAt: Date = Date()

    init(name: String = "", categories: [SpendCategory], limit: Double) {
        self.id = UUID()
        let list = categories.isEmpty ? [.other] : categories
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.categoryRaw = list[0].rawValue
        self.categoryKeysRaw = list.map(\.rawValue).joined(separator: ",")
        self.limit = limit
        self.createdAt = Date()
    }

    convenience init(category: SpendCategory, limit: Double) {
        self.init(name: category.title, categories: [category], limit: limit)
    }

    var category: SpendCategory {
        get { categories.first ?? SpendCategory(rawValue: categoryRaw) ?? .other }
        set {
            categoryRaw = newValue.rawValue
            if categoryKeysRaw.isEmpty {
                categoryKeysRaw = newValue.rawValue
            }
        }
    }

    var categories: [SpendCategory] {
        get {
            let parsed = categoryKeysRaw
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .compactMap { SpendCategory(rawValue: $0) }
            if !parsed.isEmpty { return parsed }
            if let single = SpendCategory(rawValue: categoryRaw) { return [single] }
            return [.other]
        }
        set {
            let unique = Array(NSOrderedSet(array: newValue)) as? [SpendCategory] ?? newValue
            let list = unique.isEmpty ? [.other] : unique
            categoryRaw = list[0].rawValue
            categoryKeysRaw = list.map(\.rawValue).joined(separator: ",")
        }
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let cats = categories
        if cats.count == 1 { return cats[0].title }
        return cats.map(\.shortTitle).joined(separator: " & ")
    }

    func includes(_ cat: SpendCategory) -> Bool {
        categories.contains(cat)
    }
}

@Model
final class SavingsGoal {
    var id: UUID = UUID()
    var name: String = ""
    var symbol: String = "star.fill"
    var target: Double = 0
    var saved: Double = 0
    var targetDate: Date = Date()
    var monthlyCommitment: Double = 0
    var monthKey: String = ""
    var monthContributed: Double = 0
    var createdAt: Date = Date()
    /// Optional savings account linked to this goal so transfers into that account automatically add to `saved`.
    var linkedAccountID: UUID?
    /// Optional IBAN or account suffix (e.g. "0846") so SMS transfers to this suffix automatically add to `saved`.
    var smsMatch: String = ""

    init(name: String, symbol: String, target: Double, saved: Double, targetDate: Date, monthlyCommitment: Double,
         linkedAccountID: UUID? = nil, smsMatch: String = "") {
        self.id = UUID()
        self.name = name
        self.symbol = symbol
        self.target = target
        self.saved = saved
        self.targetDate = targetDate
        self.monthlyCommitment = monthlyCommitment
        self.createdAt = Date()
        self.linkedAccountID = linkedAccountID
        self.smsMatch = smsMatch
    }

    var progress: Double { target > 0 ? min(saved / target, 1) : 0 }
    var isComplete: Bool { saved >= target && target > 0 }

    func contributedThisMonth(now: Date = .now) -> Double {
        let cycleKey = DateKeys.month(Cycle.interval(containing: now).start)
        return (monthKey == cycleKey || monthKey == DateKeys.month(now)) ? monthContributed : 0
    }

    func remainingCommitment(now: Date = .now) -> Double {
        guard !isComplete else { return 0 }
        return max(0, monthlyCommitment - contributedThisMonth(now: now))
    }
}

// MARK: - Bills

enum BillFrequency: String, CaseIterable, Identifiable {
    case weekly, monthly, quarterly, yearly
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    func next(after date: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .weekly: calendar.date(byAdding: .day, value: 7, to: date) ?? date
        case .monthly: calendar.date(byAdding: .month, value: 1, to: date) ?? date
        case .quarterly: calendar.date(byAdding: .month, value: 3, to: date) ?? date
        case .yearly: calendar.date(byAdding: .year, value: 1, to: date) ?? date
        }
    }

    func previous(before date: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .weekly: calendar.date(byAdding: .day, value: -7, to: date) ?? date
        case .monthly: calendar.date(byAdding: .month, value: -1, to: date) ?? date
        case .quarterly: calendar.date(byAdding: .month, value: -3, to: date) ?? date
        case .yearly: calendar.date(byAdding: .year, value: -1, to: date) ?? date
        }
    }

    /// Normalised monthly cost multiplier.
    var monthlyFactor: Double {
        switch self {
        case .weekly: 52.0 / 12.0
        case .monthly: 1
        case .quarterly: 1.0 / 3.0
        case .yearly: 1.0 / 12.0
        }
    }
}

enum BillPaymentMethod: String, Codable {
    case autoSMS = "auto_sms"
    case manual = "manual"

    var title: String {
        switch self {
        case .autoSMS: return "Auto-paid via SMS"
        case .manual: return "Manually paid"
        }
    }

    var badgeText: String {
        switch self {
        case .autoSMS: return "Auto-paid via SMS"
        case .manual: return "Manually paid"
        }
    }

    var icon: String {
        switch self {
        case .autoSMS: return "sparkles"
        case .manual: return "checkmark.circle.fill"
        }
    }
}

@Model
final class Bill {
    var id: UUID = UUID()
    var name: String = ""
    var amount: Double = 0
    var categoryRaw: String = SpendCategory.bills.rawValue
    var nextDueDate: Date = Date()
    var frequencyRaw: String = BillFrequency.monthly.rawValue
    var isSubscription: Bool = false
    var remindersOn: Bool = true
    var lastPaidAt: Date?
    var lastPaidMethodRaw: String?
    var lastPaidAmount: Double?
    var lastPaidTxID: UUID?
    var previousDueDate: Date?
    /// Comma-separated custom keywords to match in incoming bank SMS (e.g. "Batelco, Fiber, SADAD").
    var keywordsRaw: String = ""
    /// Optional provider / vendor name shared across multiple subscriptions (e.g. "Batelco", "Zain", "Netflix").
    var providerName: String = ""
    /// Comma-separated learned reference prefixes, account numbers, or subscriber identifiers.
    var referenceHintsRaw: String = ""

    init(name: String, amount: Double, category: SpendCategory, nextDueDate: Date,
         frequency: BillFrequency = .monthly, isSubscription: Bool = false, keywords: String = "",
         providerName: String = "") {
        self.id = UUID()
        self.name = name
        self.amount = amount
        self.categoryRaw = category.rawValue
        self.nextDueDate = nextDueDate
        self.frequencyRaw = frequency.rawValue
        self.isSubscription = isSubscription
        self.keywordsRaw = keywords
        self.providerName = providerName
    }

    var referenceHints: [String] {
        get {
            referenceHintsRaw.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        set {
            referenceHintsRaw = newValue.joined(separator: ", ")
        }
    }

    /// Difference between the paid amount and expected bill price for the current cycle (`> 0` increase, `< 0` decrease).
    var lastPaidPriceDelta: Double? {
        guard isPaidForCurrentCycle(), let paid = lastPaidAmount, amount > 0 else { return nil }
        let delta = paid - amount
        return abs(delta) >= 0.005 ? delta : nil
    }

    var keywords: [String] {
        get {
            keywordsRaw.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        set {
            keywordsRaw = newValue.joined(separator: ", ")
        }
    }

    var category: SpendCategory {
        get { SpendCategory(rawValue: categoryRaw) ?? .bills }
        set { categoryRaw = newValue.rawValue }
    }

    var frequency: BillFrequency {
        get { BillFrequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    var monthlyCost: Double { amount * frequency.monthlyFactor }

    var lastPaidMethod: BillPaymentMethod? {
        get { lastPaidMethodRaw.flatMap(BillPaymentMethod.init(rawValue:)) }
        set { lastPaidMethodRaw = newValue?.rawValue }
    }

    /// Returns true if this bill has already been paid for the current cycle / period.
    func isPaidForCurrentCycle(now: Date = .now) -> Bool {
        guard let lastPaidAt else { return false }
        let calendar = Calendar.current
        switch frequency {
        case .weekly:
            if let interval = calendar.dateInterval(of: .weekOfYear, for: now) {
                guard lastPaidAt >= interval.start && lastPaidAt < interval.end else { return false }
                if nextDueDate >= interval.start && nextDueDate < interval.end { return false }
                return true
            }
            return now.timeIntervalSince(lastPaidAt) < 7 * 86400
        case .monthly:
            let interval = Cycle.interval(containing: now)
            guard lastPaidAt >= interval.start && lastPaidAt < interval.end else { return false }
            // If nextDueDate was explicitly moved back inside the current cycle, treat the bill as unpaid.
            if nextDueDate >= interval.start && nextDueDate < interval.end { return false }
            return true
        case .quarterly:
            if let interval = calendar.dateInterval(of: .quarter, for: now) {
                guard lastPaidAt >= interval.start && lastPaidAt < interval.end else { return false }
                if nextDueDate >= interval.start && nextDueDate < interval.end { return false }
                return true
            }
            return now.timeIntervalSince(lastPaidAt) < 90 * 86400
        case .yearly:
            if let interval = calendar.dateInterval(of: .year, for: now) {
                guard lastPaidAt >= interval.start && lastPaidAt < interval.end else { return false }
                if nextDueDate >= interval.start && nextDueDate < interval.end { return false }
                return true
            }
            return now.timeIntervalSince(lastPaidAt) < 365 * 86400
        }
    }

    func markPaid(date: Date = .now, method: BillPaymentMethod, amount: Double? = nil, txID: UUID? = nil) {
        previousDueDate = nextDueDate
        lastPaidAt = date
        lastPaidMethod = method
        lastPaidAmount = amount ?? self.amount
        lastPaidTxID = txID
        var next = frequency.next(after: nextDueDate)
        while next <= date { next = frequency.next(after: next) }
        nextDueDate = next
    }

    func unmarkPaid() {
        if let prev = previousDueDate {
            nextDueDate = prev
        } else {
            nextDueDate = frequency.previous(before: nextDueDate)
        }
        previousDueDate = nil
        lastPaidAt = nil
        lastPaidMethod = nil
        lastPaidAmount = nil
        lastPaidTxID = nil
    }
}

// MARK: - Net worth history & chat

@Model
final class NetWorthSnapshot {
    var id: UUID = UUID()
    var day: Date = Date()
    var assets: Double = 0
    var liabilities: Double = 0

    init(day: Date, assets: Double, liabilities: Double) {
        self.id = UUID()
        self.day = day
        self.assets = assets
        self.liabilities = liabilities
    }

    var netWorth: Double { assets - liabilities }
}

@Model
final class ChatMessage {
    var id: UUID = UUID()
    var isUser: Bool = true
    var text: String = ""
    var date: Date = Date()
    var isError: Bool = false

    init(isUser: Bool, text: String, isError: Bool = false) {
        self.id = UUID()
        self.isUser = isUser
        self.text = text
        self.date = Date()
        self.isError = isError
    }
}

enum DateKeys {
    /// Key of the budget cycle containing `date` (respects the custom cycle start day).
    static func month(_ date: Date) -> String {
        let start = Cycle.interval(containing: date).start
        let c = Calendar.current.dateComponents([.year, .month, .day], from: start)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 1)"
    }
}

/// Budget month that starts on a user-chosen day (e.g. payday on the 25th).
enum Cycle {
    static var startDay: Int {
        let d = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        return d >= 1 && d <= 28 ? d : 1
    }

    static func interval(containing date: Date, startDay: Int = Cycle.startDay) -> DateInterval {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month], from: date)
        comps.day = startDay
        var start = cal.date(from: comps) ?? cal.startOfDay(for: date)
        if start > date { start = cal.date(byAdding: .month, value: -1, to: start) ?? start }
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? start.addingTimeInterval(86_400 * 30)
        return DateInterval(start: start, end: end)
    }

    /// "October" when cycles follow calendar months, otherwise "25 Oct – 24 Nov".
    static func label(_ interval: DateInterval, short: Bool = false) -> String {
        if startDay == 1 {
            return interval.start.formatted(short ? .dateTime.month(.abbreviated).year() : .dateTime.month(.wide))
        }
        let last = interval.end.addingTimeInterval(-1)
        return "\(interval.start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
    }
}
