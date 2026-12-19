import Foundation

// MARK: - Forecast Period

enum ForecastPeriod: String, CaseIterable, Identifiable, Codable {
    case oneMonth = "1M"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneMonth: return "1 Month"
        case .threeMonths: return "3 Months"
        case .sixMonths: return "6 Months"
        case .oneYear: return "1 Year"
        }
    }

    var shortTitle: String { rawValue }

    var days: Int {
        switch self {
        case .oneMonth: return 30
        case .threeMonths: return 90
        case .sixMonths: return 180
        case .oneYear: return 365
        }
    }

    var months: Double {
        switch self {
        case .oneMonth: return 1
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .oneYear: return 12
        }
    }
}

// MARK: - Projection Events & Timeline

enum ProjectionEventKind: String, Codable, CaseIterable, Identifiable {
    case upcomingBill = "bill"
    case loanInstallment = "loan"
    case expectedIncome = "income"
    case recurringExpense = "recurring"
    case plannedSavings = "savings"
    case goalDeadline = "goal_deadline"
    case scheduledExpense = "scheduled"
    case seasonalRamadan = "ramadan"
    case seasonalEid = "eid"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .upcomingBill: return "Upcoming Bill"
        case .loanInstallment: return "Loan / Installment"
        case .expectedIncome: return "Expected Income"
        case .recurringExpense: return "Recurring Expense"
        case .plannedSavings: return "Planned Savings"
        case .goalDeadline: return "Goal Deadline"
        case .scheduledExpense: return "Scheduled Expense"
        case .seasonalRamadan: return "Ramadan Season"
        case .seasonalEid: return "Eid Season"
        }
    }

    var symbol: String {
        switch self {
        case .upcomingBill: return "bolt.fill"
        case .loanInstallment: return "building.columns.fill"
        case .expectedIncome: return "arrow.down.circle.fill"
        case .recurringExpense: return "repeat.circle.fill"
        case .plannedSavings: return "star.circle.fill"
        case .goalDeadline: return "flag.checkered"
        case .scheduledExpense: return "calendar.badge.exclamationmark"
        case .seasonalRamadan: return "moon.stars.fill"
        case .seasonalEid: return "sparkles"
        }
    }
}

struct FinancialProjectionEvent: Identifiable, Hashable {
    let id: String
    let title: String
    let date: Date
    let amount: Double
    /// Positive for expected inflow, negative for outflow, 0 for informational milestones/deadlines.
    let signedImpact: Double
    let kind: ProjectionEventKind
    let accountOrCategory: String?
    let explanation: String
    let isConfirmed: Bool
}

struct FinancialEventGroup: Identifiable, Hashable {
    let id: String
    let bucketDate: Date
    let isWeeklyBucket: Bool
    let categoryKey: String
    let title: String
    let symbol: String
    let primaryKind: ProjectionEventKind
    let totalAmount: Double
    let totalSignedImpact: Double
    let events: [FinancialProjectionEvent]

    var dateLabel: String {
        if isWeeklyBucket {
            return "Week of \(bucketDate.formatted(.dateTime.month(.abbreviated).day()))"
        }
        return bucketDate.formatted(.dateTime.month(.abbreviated).day())
    }
}

enum ProjectionUncertainty: String, Codable {
    case low, medium, high

    var title: String {
        switch self {
        case .low: return "High Confidence"
        case .medium: return "Moderate Confidence"
        case .high: return "Low Confidence"
        }
    }
}

enum PayCycleStatus: String, Codable, Hashable {
    case onTrack
    case tight
    case short

    var title: String {
        switch self {
        case .onTrack: return "On track"
        case .tight: return "Tight"
        case .short: return "Short"
        }
    }
}

struct ProjectionTimelinePoint: Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let balance: Double
    let isActual: Bool
    let bandLow: Double
    let expectedWithVariable: Double
    let bandHigh: Double

    init(
        date: Date,
        balance: Double,
        isActual: Bool,
        bandLow: Double? = nil,
        expectedWithVariable: Double? = nil,
        bandHigh: Double? = nil
    ) {
        self.date = date
        self.balance = balance
        self.isActual = isActual
        self.bandLow = bandLow ?? balance
        self.expectedWithVariable = expectedWithVariable ?? balance
        self.bandHigh = bandHigh ?? balance
    }
}

struct PrimaryForecastInsight: Hashable {
    let title: String
    let what: String
    let why: String
    let when: String
    let action: String
    let severity: SimulationStatus
    let isAIEnhanced: Bool
}

struct FinancialProjectionResult {
    let period: ForecastPeriod
    let now: Date
    let horizonEnd: Date
    let paydayDate: Date
    let daysUntilPayday: Int
    let startingBalance: Double
    let projectedEndBalance: Double
    let safeToSpendPerDay: Double
    let committedOutflowsInWindow: Double
    let expectedVariableInWindow: Double
    let expectedEndWithVariable: Double
    let bandLowEndBalance: Double
    let bandHighEndBalance: Double
    let lowestBalance: Double
    let lowestBalanceDate: Date
    let expectedMonthlyIncome: Double
    let expectedMonthlyExpenses: Double
    let expectedMonthlyCommitments: Double
    let expectedMonthlySavings: Double
    let projectedSafeToSpendMonthly: Double
    let actualPoints: [ProjectionTimelinePoint]
    let projectedPoints: [ProjectionTimelinePoint]
    let events: [FinancialProjectionEvent]
    /// All candidate projection events including any temporarily paused by the user in What-If mode.
    let allEvents: [FinancialProjectionEvent]
    let remainingEssentialBudgets: Double
    let projectedEndAfterBudgets: Double
    let hasSufficientData: Bool
    let assumptions: [String]
    let missingData: [String]
    let uncertainty: ProjectionUncertainty
    let confidenceWeeksOfData: Int
    let spendingVolatility: Double
    let hasVariableBand: Bool
    let payCycleStatus: PayCycleStatus
    let runwayDate: Date?
    let daysBeforePaydayWhenRunsOut: Int?
    let shortfallDate: Date?
    let shortfallAmount: Double
    let primaryInsight: PrimaryForecastInsight

    var netChange: Double { projectedEndBalance - startingBalance }
}

// MARK: - Simulation Status & Buy Now? Result

enum SimulationStatus: String, Codable, Hashable {
    case safe
    case caution
    case risk

    var title: String {
        switch self {
        case .safe: return "Financially Safe"
        case .caution: return "Proceed with Caution"
        case .risk: return "Financial Risk"
        }
    }
}

struct BuyNowSimulationInput: Hashable {
    let amount: Double
    let name: String
    let date: Date
    let category: SpendCategory?

    init(amount: Double, name: String = "", date: Date = .now, category: SpendCategory? = nil) {
        self.amount = max(0, amount)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.date = date
        self.category = category
    }
}

struct BuyNowSafeToSpendImpact: Hashable {
    let before: Double
    let after: Double
    let status: SimulationStatus
    let explanation: String
}

struct BuyNowGoalsImpact: Hashable {
    let currentProgress: Double
    let projectedProgress: Double
    let totalSaved: Double
    let totalTarget: Double
    let delayedGoalName: String?
    let estimatedDelayDays: Int?
    let status: SimulationStatus
    let explanation: String
}

struct BuyNowBudgetImpact: Hashable {
    let beforeRemaining: Double
    let afterRemaining: Double
    let categoryTitle: String
    let hasBudgetConfigured: Bool
    let status: SimulationStatus
    let explanation: String
}

struct BuyNowBillsImpact: Hashable {
    let upcomingBillsTotal: Double
    let loanInstallmentsTotal: Double
    let billsCovered: Bool
    let loansCovered: Bool
    let createsCashShortfall: Bool
    let shortfallDate: Date?
    let projectedLowestAfterPurchase: Double
    let status: SimulationStatus
    let explanation: String
}

struct BuyNowSimulationResult: Hashable {
    let input: BuyNowSimulationInput
    let overallStatus: SimulationStatus
    let summaryReason: String
    let safeToSpend: BuyNowSafeToSpendImpact
    let savingGoals: BuyNowGoalsImpact
    let budget: BuyNowBudgetImpact
    let bills: BuyNowBillsImpact
    let recommendations: [String]
}

// MARK: - Quick 1-Month Buy Now Verdict (shared by Time Machine & Wishlist)

struct BuyNowQuickVerdict: Hashable {
    let amount: Double
    let status: SimulationStatus
    let badgeTitle: String
    let reason: String
    let committedAfter: Double
    let expectedAfter: Double
    let lowestAfter: Double
    let bandLowAfter: Double
    let bandHighAfter: Double
    let safePerDayAfter: Double
    let daysUntilPayday: Int
    let horizonEnd: Date
}

extension FinancialProjectionEngine {
    /// Evaluates a purchase directly against the active 1-month Time Machine projection.
    static func evaluateBuyNowQuick(
        amount: Double,
        projection p: FinancialProjectionResult,
        currency: String = AppSettings.currency
    ) -> BuyNowQuickVerdict {
        let a = max(0, amount)
        let days = max(1, p.daysUntilPayday)
        let dateStr = p.horizonEnd.formatted(.dateTime.day().month(.abbreviated))

        let committedAfter = p.projectedEndBalance - a
        let lowestAfter = p.lowestBalance - a
        let expectedBase = p.hasVariableBand
            ? (p.projectedPoints.last?.expectedWithVariable ?? p.projectedEndBalance)
            : p.projectedEndBalance
        let expectedAfter = expectedBase - a
        let bandLowAfter = p.bandLowEndBalance - a
        let bandHighAfter = p.bandHighEndBalance - a
        let safePerDayAfter = max(0, committedAfter) / Double(days)

        let committedSafeBuffer = max(10.0, max(0, p.startingBalance) * 0.15)

        let status: SimulationStatus
        let badgeTitle: String
        let reason: String

        if lowestAfter < -0.0005 || committedAfter < -0.0005 {
            status = .risk
            badgeTitle = "Risky"
            let shortfall = abs(min(lowestAfter, committedAfter))
            reason = "Short by \(Money.format(shortfall, currency)) before payday (bills/commitments at risk)."
        } else if p.hasVariableBand && expectedAfter < -0.0005 {
            status = .caution
            badgeTitle = "Caution"
            reason = "Covers bills, but normal spending puts you \(Money.format(expectedAfter, currency)) by \(dateStr)."
        } else if p.hasVariableBand && bandLowAfter < -0.0005 {
            status = .caution
            badgeTitle = "Caution"
            reason = "Tight buffer — heavy spending days could dip to \(Money.format(bandLowAfter, currency))."
        } else if committedAfter < committedSafeBuffer || safePerDayAfter < 2.0 {
            status = .caution
            badgeTitle = "Caution"
            reason = "Leaves \(Money.format(safePerDayAfter, currency))/day until payday (\(days)d left)."
        } else {
            status = .safe
            badgeTitle = "Safe to buy"
            reason = "Leaves \(Money.format(expectedAfter, currency)) expected on \(dateStr) (\(Money.format(safePerDayAfter, currency))/day)."
        }

        return BuyNowQuickVerdict(
            amount: a,
            status: status,
            badgeTitle: badgeTitle,
            reason: reason,
            committedAfter: committedAfter,
            expectedAfter: expectedAfter,
            lowestAfter: lowestAfter,
            bandLowAfter: bandLowAfter,
            bandHighAfter: bandHighAfter,
            safePerDayAfter: safePerDayAfter,
            daysUntilPayday: days,
            horizonEnd: p.horizonEnd
        )
    }
}

// MARK: - Saving Goal Simulation Result

enum SavingGoalPeriodPreset: String, CaseIterable, Identifiable {
    case threeMonths = "3 Months"
    case sixMonths = "6 Months"
    case twelveMonths = "12 Months"
    case twentyFourMonths = "24 Months"
    case customDate = "Custom Date"

    var id: String { rawValue }

    var months: Int? {
        switch self {
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .twelveMonths: return 12
        case .twentyFourMonths: return 24
        case .customDate: return nil
        }
    }
}

struct SavingGoalSimulationInput: Hashable {
    let name: String
    let targetAmount: Double
    let currentSaved: Double
    let targetDate: Date
    let startDate: Date

    init(name: String, targetAmount: Double, currentSaved: Double = 0, targetDate: Date, startDate: Date = .now) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.targetAmount = max(0, targetAmount)
        self.currentSaved = max(0, currentSaved)
        self.targetDate = targetDate
        self.startDate = startDate
    }
}

struct SavingGoalSimulationResult: Hashable {
    let input: SavingGoalSimulationInput
    let remainingAmount: Double
    let remainingDays: Int
    let remainingMonths: Double
    let requiredMonthlyContribution: Double
    let requiredWeeklyContribution: Double
    let currentProgress: Double
    let projectedProgressAtTargetDate: Double
    let expectedCompletionDate: Date
    let isAchievable: Bool
    let isSustainable: Bool
    let overallStatus: SimulationStatus
    let summaryReason: String

    // 4-pillar analysis
    let safeToSpendBeforeMonthly: Double
    let safeToSpendAfterMonthly: Double
    let safeToSpendStatus: SimulationStatus
    let safeToSpendExplanation: String

    let goalsOnTrack: Bool
    let goalsStatus: SimulationStatus
    let goalsExplanation: String

    let budgetRemainingBefore: Double
    let budgetRemainingAfter: Double
    let adjustableCategories: [String]
    let budgetStatus: SimulationStatus
    let budgetExplanation: String

    let billsCovered: Bool
    let loansCovered: Bool
    let createsCashShortfall: Bool
    let billsStatus: SimulationStatus
    let billsExplanation: String

    let smartSuggestions: [String]
    let suggestedAffordableMonthly: Double
    let suggestedExtendedMonths: Int?
}

// MARK: - Deterministic Financial Projection Engine

/// Pure, read-only deterministic projection engine for Time Machine, Buy Now?, Saving Goal,
/// Wishlist Intelligence, and Insights & Alerts.
/// - Never writes to SwiftData or modifies real transactions, accounts, budgets, or goals.
/// - Never invents sample figures when real data is missing.
enum FinancialProjectionEngine {
    static let daysPerMonth: Double = 30.4375

    // MARK: 0. Asset Scoping & Category/Time Event Grouping

    /// Resolves all accounts (assets, loans, and credit cards) selected for FALAK Time Machine
    /// using the Accounts-style exclusion filter (`Keys.timeMachineExcludedAccounts`), with backward
    /// compatibility for legacy `AppSettings.timeMachineAccountIDs`. Defaults to all accounts.
    /// Enforces selecting at most one `.bank` account while preserving all selected non-bank assets and liabilities.
    static func resolveTimeMachineAccounts(from accounts: [Account]) -> [Account] {
        if let rawExcluded = UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts) {
            let excluded = AppSettings.timeMachineExcludedIDs(from: rawExcluded)
            return enforceSingleBankSelection(in: accounts.filter { !excluded.contains($0.id) })
        }
        let chosenIDs = AppSettings.timeMachineAccountIDs
        if !chosenIDs.isEmpty {
            let byID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
            let matched = chosenIDs.compactMap { byID[$0] }
            if !matched.isEmpty {
                return enforceSingleBankSelection(in: matched)
            }
        }
        return enforceSingleBankSelection(in: accounts)
    }

    private static func enforceSingleBankSelection(in selected: [Account]) -> [Account] {
        let banks = selected.filter { $0.kind == .bank }
        guard banks.count > 1 else { return selected }
        let preferredID = UUID(uuidString: UserDefaults.standard.string(forKey: Keys.timeMachineMainAccountID) ?? "")
        let keepBank = banks.first(where: { $0.id == preferredID }) ?? banks.first
        return selected.filter { $0.kind != .bank || $0.id == keepBank?.id }
    }

    /// Resolves the primary asset account for FALAK Time Machine (`resolveTimeMachineAccounts(from:)`).
    static func resolveMainAccount(from accounts: [Account]) -> Account? {
        let selected = resolveTimeMachineAccounts(from: accounts)
        return selected.first(where: { !$0.kind.isLiability }) ?? selected.first
    }

    /// Builds a `Finance` snapshot scoped strictly to a single chosen account and its transactions,
    /// plus any loans, Visa cards, bills, and savings goals tied to that account.
    static func scopedFinance(
        for account: Account,
        transactions: [MoneyTransaction],
        accounts: [Account],
        budgets: [Budget],
        goals: [SavingsGoal],
        bills: [Bill],
        now: Date = .now,
        sharedExpenseOverlay: SharedExpenseOverlay? = nil
    ) -> Finance {
        let linkedLoans = accounts.filter {
            $0.kind == .loan && ($0.loanAutoDeductAccountID == account.id || $0.loanAutoDeductAccountID == nil)
        }
        let linkedCards = accounts.filter {
            $0.kind == .creditCard && ($0.loanAutoDeductAccountID == account.id || $0.loanAutoDeductAccountID == nil)
        }
        var combined = [account]
        var seen: Set<UUID> = [account.id]
        for extra in (linkedLoans + linkedCards) where seen.insert(extra.id).inserted {
            combined.append(extra)
        }
        return scopedFinance(
            for: combined,
            transactions: transactions,
            accounts: accounts,
            budgets: budgets,
            goals: goals,
            bills: bills,
            now: now,
            sharedExpenseOverlay: sharedExpenseOverlay
        )
    }

    /// Builds a `Finance` snapshot scoped strictly to the selected accounts (assets, loans, and credit cards)
    /// and their transactions, bills, and savings goals.
    static func scopedFinance(
        for selectedAccounts: [Account],
        transactions: [MoneyTransaction],
        accounts: [Account],
        budgets: [Budget],
        goals: [SavingsGoal],
        bills: [Bill],
        now: Date = .now,
        sharedExpenseOverlay: SharedExpenseOverlay? = nil
    ) -> Finance {
        let selectedIDs = Set(selectedAccounts.map(\.id))
        let primaryLiquidID = accounts.first(where: { $0.kind == .bank })?.id
            ?? accounts.first(where: { $0.kind.isLiquid })?.id
        let isPrimaryIncluded = primaryLiquidID.map { selectedIDs.contains($0) } ?? false

        let scopedTxs = transactions.filter { tx in
            (tx.accountID.map(selectedIDs.contains) == true)
                || (tx.toAccountID.map(selectedIDs.contains) == true)
        }
        let scopedAccounts = selectedAccounts

        let txByID = Dictionary(uniqueKeysWithValues: transactions.map { ($0.id, $0) })
        let scopedBills = bills.filter { bill in
            if let lastTxID = bill.lastPaidTxID, let paidAcc = txByID[lastTxID]?.accountID {
                return selectedIDs.contains(paidAcc)
            }
            if let linkedTx = transactions.first(where: { $0.billID == bill.id && $0.accountID != nil }),
               let accID = linkedTx.accountID {
                return selectedIDs.contains(accID)
            }
            return isPrimaryIncluded
        }
        let scopedGoals = goals.filter { goal in
            if let linked = goal.linkedAccountID {
                return selectedIDs.contains(linked)
            }
            return isPrimaryIncluded
        }

        return Finance(
            transactions: scopedTxs,
            accounts: scopedAccounts,
            budgets: budgets,
            goals: scopedGoals,
            bills: scopedBills,
            now: now,
            sharedExpenseOverlay: sharedExpenseOverlay
        )
    }

    /// Extracts approved spending transactions placed on Visa / credit cards linked to `account`.
    static func scopedVisaTransactions(
        for account: Account,
        transactions: [MoneyTransaction],
        accounts: [Account]
    ) -> [MoneyTransaction] {
        let cardIDs = Set(accounts.filter {
            $0.kind == .creditCard && ($0.loanAutoDeductAccountID == account.id || $0.loanAutoDeductAccountID == nil)
        }.map(\.id))
        guard !cardIDs.isEmpty else { return [] }
        return transactions.filter { tx in
            !tx.isPending && tx.isSpending && tx.accountID.map(cardIDs.contains) == true
        }
    }

    /// Extracts approved spending transactions placed on selected Visa / credit card accounts.
    static func scopedVisaTransactions(
        for selectedAccounts: [Account],
        transactions: [MoneyTransaction],
        accounts: [Account]
    ) -> [MoneyTransaction] {
        let cardIDs = Set(selectedAccounts.filter { $0.kind == .creditCard }.map(\.id))
        guard !cardIDs.isEmpty else { return [] }
        return transactions.filter { tx in
            !tx.isPending && tx.isSpending && tx.accountID.map(cardIDs.contains) == true
        }
    }

    /// Groups upcoming financial events by category and time bucket:
    /// - For `.oneMonth`: daily buckets (`startOfDay`).
    /// - For `> 1 month` (`.threeMonths`, `.sixMonths`, `.oneYear`): weekly buckets (`weekOfYear` start).
    /// - When `mergeCategoriesUnderBills == true` (Upcoming Financial Events list), merges all bill & subscription
    ///   categories into a single `"Bills & Subscriptions"` group per time bucket.
    /// - When `mergeCategoriesUnderBills == false` (Graph markers), keeps each category separate so distinct icons show.
    static func groupEvents(
        _ events: [FinancialProjectionEvent],
        period: ForecastPeriod,
        calendar cal: Calendar = .current,
        mergeCategoriesUnderBills: Bool = false
    ) -> [FinancialEventGroup] {
        let isWeekly = (period != .oneMonth)

        struct GroupMeta {
            let key: String
            let title: String
            let symbol: String
            let kind: ProjectionEventKind
        }

        func meta(for ev: FinancialProjectionEvent) -> GroupMeta {
            switch ev.kind {
            case .expectedIncome:
                return GroupMeta(key: "income", title: "Expected Income", symbol: "arrow.down.circle.fill", kind: .expectedIncome)
            case .loanInstallment:
                return GroupMeta(key: "loans", title: "Loan Installments", symbol: "building.columns.fill", kind: .loanInstallment)
            case .plannedSavings, .goalDeadline:
                return GroupMeta(key: "savings", title: "Savings & Goals", symbol: "target", kind: .plannedSavings)
            case .seasonalRamadan, .seasonalEid:
                return GroupMeta(key: "seasonal", title: "Seasonal & Holidays", symbol: "moon.stars.fill", kind: .seasonalRamadan)
            case .upcomingBill, .recurringExpense, .scheduledExpense:
                if mergeCategoriesUnderBills {
                    return GroupMeta(key: "bills_subscriptions", title: "Bills & Subscriptions", symbol: "doc.text.fill", kind: .upcomingBill)
                }
                if let catName = ev.accountOrCategory?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !catName.isEmpty,
                   let spendCat = SpendCategory.allCases.first(where: { $0.title.caseInsensitiveCompare(catName) == .orderedSame || $0.rawValue.caseInsensitiveCompare(catName) == .orderedSame }) {
                    return GroupMeta(key: "cat-\(spendCat.rawValue.lowercased())", title: spendCat.title, symbol: spendCat.symbol, kind: ev.kind)
                }
                if ev.kind == .scheduledExpense && ev.title.lowercased().contains("card") || ev.title.lowercased().contains("visa") {
                    return GroupMeta(key: "cat-visa", title: SpendCategory.visaTransfer.title, symbol: SpendCategory.visaTransfer.symbol, kind: .scheduledExpense)
                }
                return GroupMeta(key: "bills", title: "Bills & Subscriptions", symbol: "doc.text.fill", kind: ev.kind)
            }
        }

        var buckets: [String: (date: Date, meta: GroupMeta, events: [FinancialProjectionEvent])] = [:]
        for ev in events {
            let bucketDate: Date = isWeekly
                ? (cal.dateInterval(of: .weekOfYear, for: ev.date)?.start ?? cal.startOfDay(for: ev.date))
                : cal.startOfDay(for: ev.date)
            let m = meta(for: ev)
            let dayStamp = Int(bucketDate.timeIntervalSince1970 / 86_400)
            let bucketID = "\(dayStamp)-\(m.key)"
            if var existing = buckets[bucketID] {
                existing.events.append(ev)
                buckets[bucketID] = existing
            } else {
                buckets[bucketID] = (bucketDate, m, [ev])
            }
        }

        return buckets.map { id, entry in
            let sortedEvents = entry.events.sorted { $0.date < $1.date }
            let totalImpact = sortedEvents.reduce(0.0) { $0 + $1.signedImpact }
            let totalAmt = sortedEvents.reduce(0.0) { $0 + $1.amount }
            return FinancialEventGroup(
                id: id,
                bucketDate: entry.date,
                isWeeklyBucket: isWeekly,
                categoryKey: entry.meta.key,
                title: entry.meta.title,
                symbol: entry.meta.symbol,
                primaryKind: entry.meta.kind,
                totalAmount: totalAmt,
                totalSignedImpact: totalImpact,
                events: sortedEvents
            )
        }
        .sorted { lhs, rhs in
            if lhs.bucketDate != rhs.bucketDate { return lhs.bucketDate < rhs.bucketDate }
            return abs(lhs.totalSignedImpact) > abs(rhs.totalSignedImpact)
        }
    }

    // MARK: 1. Main Forecast Projection

    static func project(
        finance f: Finance,
        period: ForecastPeriod,
        currency: String = AppSettings.currency,
        visaTransactions: [MoneyTransaction] = [],
        excludedEventIDs: Set<String> = []
    ) -> FinancialProjectionResult {
        let cal = Calendar.current
        let now = f.now
        let today = cal.startOfDay(for: now)

        // 1 Month projects from now until 1 day before the upcoming cycle/payday date (Cycle.startDay).
        // Payday itself sits 1 day after horizonEnd as an end-of-cycle marker.
        let cycleInterval = Cycle.interval(containing: now, startDay: f.cycleStartDay)
        let paydayDate = cal.startOfDay(for: cycleInterval.end)
        let dayBeforePayday = cal.date(byAdding: .day, value: -1, to: paydayDate) ?? paydayDate
        let horizonEnd: Date = {
            if period == .oneMonth {
                return max(today, dayBeforePayday)
            }
            return cal.date(byAdding: .day, value: period.days, to: today)
                ?? today.addingTimeInterval(Double(period.days) * 86_400)
        }()
        let horizonDays = max(period == .oneMonth ? 0 : 1, cal.dateComponents([.day], from: today, to: horizonEnd).day ?? period.days)
        let daysUntilPayday = max(1, cal.dateComponents([.day], from: today, to: paydayDate).day ?? 1)
        let horizonMonths = max(1.0 / daysPerMonth, Double(max(1, horizonDays + 1)) / daysPerMonth)

        let creditCards = f.accounts.filter { $0.kind == .creditCard }
        let cardIDs = Set(creditCards.map(\.id))
        let currentVisaBalance = creditCards.reduce(0.0) { $0 + $1.cardUsedBalance }

        // Match Home page Net Worth for the selected scope: totalAssets - totalLiabilities
        let startingBalance = f.netWorth

        // Lookback window (up to 90 days) for historical salary & variable daily spending
        let lookbackStart = cal.date(byAdding: .day, value: -90, to: today) ?? today
        let recentApproved = f.approvedTransactions.filter { $0.date >= lookbackStart && $0.date <= now }
        let historySpanDays: Double = {
            guard let earliest = recentApproved.map(\.date).min() else { return 0 }
            let span = cal.dateComponents([.day], from: cal.startOfDay(for: earliest), to: today).day ?? 0
            return Double(max(1, min(90, span + 1)))
        }()
        let monthsObserved = max(1.0, historySpanDays / daysPerMonth)

        let observedIncome = f.ordinaryIncomeTransactions
            .filter { $0.date >= lookbackStart && $0.date <= now }
            .reduce(0.0) { $0 + f.sharedExpenseOverlay.effectiveIncomeAmount(for: $1) }
        let grossMonthlySalary = historySpanDays > 0 ? (observedIncome / monthsObserved) : 0

        let activeLoans = f.accounts.filter { $0.kind == .loan && $0.balance > 0 && $0.loanMonthlyInstallment > 0 }
        let monthlyLoans = activeLoans.reduce(0.0) { $0 + min($1.balance, $1.loanMonthlyInstallment) }
        let expectedMonthlyIncome = grossMonthlySalary

        // Same-account expense transactions excluding Bills & Subscriptions and credit-card-logged transactions
        let nonBillTxs = f.spendingTransactions.filter {
            $0.date >= lookbackStart && $0.date <= now
                && $0.source != .bill && $0.billID == nil
                && ($0.accountID.map { !cardIDs.contains($0) } ?? true)
        }
        let nonBillSpending = nonBillTxs.reduce(0.0) { $0 + f.sharedExpenseOverlay.effectiveSpendingAmount(for: $1) }
        let expectedMonthlyDiscretionary = historySpanDays > 0 ? (nonBillSpending / monthsObserved) : 0
        let dailyDiscretionary = expectedMonthlyDiscretionary / daysPerMonth

        // Visa spending: predict future daily credit-card spending pace from 60-90 day card history
        let recentVisaTxs = visaTransactions.filter { !$0.isPending && $0.isSpending && $0.date >= lookbackStart && $0.date <= now }
        let visaSpanDays: Double = {
            guard let earliest = recentVisaTxs.map(\.date).min() else { return historySpanDays }
            let span = cal.dateComponents([.day], from: cal.startOfDay(for: earliest), to: today).day ?? 0
            return Double(max(1, min(90, span + 1)))
        }()
        let visaMonthsObserved = max(1.0, visaSpanDays / daysPerMonth)
        let observedVisaSpend = recentVisaTxs.reduce(0.0) { $0 + f.sharedExpenseOverlay.effectiveSpendingAmount(for: $1) }
        let avgMonthlyVisaSpend = observedVisaSpend > 0 ? (observedVisaSpend / visaMonthsObserved) : 0
        let dailyVisaSpend = avgMonthlyVisaSpend / daysPerMonth

        let varProfile = computeVariableSpendingProfile(
            discretionaryTxs: nonBillTxs,
            visaTxs: recentVisaTxs,
            overlay: f.sharedExpenseOverlay,
            today: today,
            historySpanDays: historySpanDays,
            currency: currency,
            calendar: cal
        )

        let monthlyBills = f.billsMonthly
        let monthlyGoals = f.goals
            .filter { !$0.isComplete && $0.monthlyCommitment > 0 }
            .reduce(0.0) { $0 + $1.monthlyCommitment }

        // Build deterministic future events
        var events: [FinancialProjectionEvent] = []
        var allCandidateEvents: [FinancialProjectionEvent] = []
        var cashflowByDay: [Date: Double] = [:]

        func addEvent(_ event: FinancialProjectionEvent, affectsBalance: Bool) {
            allCandidateEvents.append(event)
            guard !excludedEventIDs.contains(event.id) else { return }
            events.append(event)
            if affectsBalance && abs(event.signedImpact) > 0.0005 {
                let d = cal.startOfDay(for: event.date)
                cashflowByDay[d, default: 0] += event.signedImpact
            }
        }

        // A. Remaining Upcoming Bills & Subscriptions (exclude already-paid items in the current cycle)
        for bill in f.bills where bill.amount > 0 {
            let paidThisCycle = bill.isPaidForCurrentCycle(now: now)
            if period == .oneMonth && paidThisCycle {
                continue
            }
            var due = cal.startOfDay(for: bill.nextDueDate)
            if paidThisCycle {
                while due < paydayDate {
                    let next = cal.startOfDay(for: bill.frequency.next(after: due, calendar: cal))
                    if next <= due { break }
                    due = next
                }
            } else if due < today {
                due = today
            }
            var occurrence = 0
            while due <= horizonEnd && occurrence < 60 {
                let id = "bill-\(bill.id.uuidString)-\(occurrence)"
                addEvent(FinancialProjectionEvent(
                    id: id,
                    title: bill.name,
                    date: due,
                    amount: bill.amount,
                    signedImpact: -bill.amount,
                    kind: .upcomingBill,
                    accountOrCategory: bill.category.title,
                    explanation: bill.isSubscription
                        ? "Scheduled \(bill.frequency.title.lowercased()) subscription renewal."
                        : "Scheduled \(bill.frequency.title.lowercased()) bill payment.",
                    isConfirmed: true
                ), affectsBalance: true)
                let next = cal.startOfDay(for: bill.frequency.next(after: due, calendar: cal))
                if next <= due { break }
                due = next
                occurrence += 1
            }
        }

        // B. Expected Income (excluded from 1M pay-cycle projection; only shown for multi-month outlooks)
        let incomeTxs = f.ordinaryIncomeTransactions.filter { $0.date >= lookbackStart && $0.date <= now }
        var scheduledIncomeDates: [Date] = []
        if grossMonthlySalary > 0 {
            let typicalPayDay: Int = {
                let days = incomeTxs.map { cal.component(.day, from: $0.date) }
                guard !days.isEmpty else { return f.cycleStartDay }
                if let largest = incomeTxs.max(by: { $0.amount < $1.amount }) {
                    return min(28, max(1, cal.component(.day, from: largest.date)))
                }
                return min(28, max(1, days.reduce(0, +) / days.count))
            }()
            let cursor = cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today
            for mOffset in 0...(Int(ceil(horizonMonths)) + 2) {
                guard let mDate = cal.date(byAdding: .month, value: mOffset, to: cursor) else { continue }
                let maxDay = cal.range(of: .day, in: .month, for: mDate)?.upperBound.advanced(by: -1) ?? 28
                var comps = cal.dateComponents([.year, .month], from: mDate)
                comps.day = min(typicalPayDay, maxDay)
                if let payDate = cal.date(from: comps), payDate > today, payDate <= horizonEnd {
                    scheduledIncomeDates.append(payDate)
                }
            }
        }

        if period != .oneMonth {
            for (idx, payDate) in scheduledIncomeDates.enumerated() where grossMonthlySalary > 0 {
                addEvent(FinancialProjectionEvent(
                    id: "income-\(idx)",
                    title: "Expected Salary",
                    date: payDate,
                    amount: grossMonthlySalary,
                    signedImpact: grossMonthlySalary,
                    kind: .expectedIncome,
                    accountOrCategory: "Income",
                    explanation: "Estimated from your recent \(Int(round(historySpanDays)))-day income average.",
                    isConfirmed: false
                ), affectsBalance: true)
            }
        }

        // C. Remaining Loan Installments (exclude loans already paid in the current cycle)
        for acc in activeLoans {
            let paidThisCycle = acc.isLoanInstallmentPaidForCurrentCycle(now: now)
            if period == .oneMonth && paidThisCycle {
                continue
            }
            let hasUserSchedule = acc.loanAutoDeduct || acc.paymentDueReminder
            let deductionDates: [Date]
            if period == .oneMonth {
                if hasUserSchedule {
                    let upcoming = acc.upcomingDueDates(count: 2, from: now, calendar: cal)
                    deductionDates = upcoming.first(where: { $0 >= today && $0 <= horizonEnd }).map { [$0] } ?? []
                } else if let inferredDate = inferredLoanDueDate(for: acc, transactions: f.approvedTransactions, today: today, horizonEnd: horizonEnd, calendar: cal) {
                    deductionDates = [inferredDate]
                } else {
                    let explicitDue = cal.startOfDay(for: acc.paymentDueDate)
                    deductionDates = (explicitDue >= today && explicitDue <= horizonEnd) ? [explicitDue] : [horizonEnd]
                }
            } else {
                if hasUserSchedule {
                    deductionDates = acc.upcomingDueDates(count: Int(ceil(horizonMonths)) + 2, from: now, calendar: cal)
                } else if !scheduledIncomeDates.isEmpty {
                    deductionDates = scheduledIncomeDates
                } else {
                    deductionDates = acc.upcomingDueDates(count: Int(ceil(horizonMonths)) + 2, from: now, calendar: cal)
                }
            }

            var remainingLoan = acc.balance
            for (idx, d) in deductionDates.enumerated() where d <= horizonEnd && remainingLoan > 0.005 {
                if period != .oneMonth && idx == 0 && paidThisCycle {
                    continue
                }
                let installment = min(remainingLoan, acc.loanMonthlyInstallment)
                remainingLoan -= installment
                let detail = hasUserSchedule
                    ? "Scheduled monthly loan installment for \(acc.name)."
                    : "Remaining loan installment for \(acc.name) due before payday."
                addEvent(FinancialProjectionEvent(
                    id: "loan-\(acc.id.uuidString)-\(idx)",
                    title: "\(acc.name) Installment",
                    date: d,
                    amount: installment,
                    signedImpact: -installment,
                    kind: .loanInstallment,
                    accountOrCategory: acc.name,
                    explanation: detail,
                    isConfirmed: true
                ), affectsBalance: true)
            }
        }

        // D. Detected Recurring Expenses (not already tracked as Bills; exclude already-paid in 1M pay cycle)
        let recurring = f.recurringCandidates()
        for cand in recurring where cand.amount > 0 {
            if period == .oneMonth {
                let settledThisCycle = cal.startOfDay(for: cand.lastDate) >= cal.startOfDay(for: cycleInterval.start)
                if settledThisCycle { continue }
                var nextDate = cal.date(byAdding: .month, value: 1, to: cal.startOfDay(for: cand.lastDate)) ?? today
                if nextDate < today { nextDate = today }
                if nextDate <= horizonEnd {
                    addEvent(FinancialProjectionEvent(
                        id: "rec-\(cand.key)-0",
                        title: cand.name,
                        date: nextDate,
                        amount: cand.amount,
                        signedImpact: -cand.amount,
                        kind: .recurringExpense,
                        accountOrCategory: cand.category.title,
                        explanation: "Detected recurring payment (\(cand.occurrences) past occurrences; upcoming before payday).",
                        isConfirmed: false
                    ), affectsBalance: true)
                }
            } else {
                var nextDate = cal.date(byAdding: .month, value: 1, to: cal.startOfDay(for: cand.lastDate)) ?? today
                while nextDate < today {
                    nextDate = cal.date(byAdding: .month, value: 1, to: nextDate) ?? horizonEnd.addingTimeInterval(86_400)
                }
                var idx = 0
                while nextDate <= horizonEnd && idx < 13 {
                    addEvent(FinancialProjectionEvent(
                        id: "rec-\(cand.key)-\(idx)",
                        title: cand.name,
                        date: nextDate,
                        amount: cand.amount,
                        signedImpact: 0, // already reflected in multi-month daily baseline
                        kind: .recurringExpense,
                        accountOrCategory: cand.category.title,
                        explanation: "Detected recurring payment (\(cand.occurrences) past occurrences; already included in your spending pace).",
                        isConfirmed: false
                    ), affectsBalance: false)
                    nextDate = cal.date(byAdding: .month, value: 1, to: nextDate) ?? horizonEnd.addingTimeInterval(86_400)
                    idx += 1
                }
            }
        }

        // E. Planned Savings Contributions & Savings Goal Deadlines (reflects live transactions toward goals)
        var linkedAllTimeByGoal: [UUID: Double] = [:]
        var linkedCycleByGoal: [UUID: Double] = [:]
        for tx in f.transactions where !tx.isPending {
            guard let gid = tx.goalID, tx.amount > 0 else { continue }
            linkedAllTimeByGoal[gid, default: 0] += tx.amount
            if cycleInterval.contains(tx.date) {
                linkedCycleByGoal[gid, default: 0] += tx.amount
            }
        }

        let currentCycleEnd = cycleInterval.end
        for goal in f.goals where !goal.isComplete {
            let effectiveSaved = max(goal.saved, linkedAllTimeByGoal[goal.id] ?? 0)
            if goal.target > 0 && effectiveSaved >= goal.target {
                continue
            }
            if goal.monthlyCommitment > 0 {
                let paidThisCycle = max(goal.contributedThisMonth(now: now), linkedCycleByGoal[goal.id] ?? 0)
                let remCurrent = max(0, goal.monthlyCommitment - paidThisCycle)
                if remCurrent > 0.005 {
                    let date0 = min(horizonEnd, cal.date(byAdding: .day, value: 7, to: today) ?? horizonEnd)
                    addEvent(FinancialProjectionEvent(
                        id: "save-\(goal.id.uuidString)-0",
                        title: "Save for \(goal.name)",
                        date: date0,
                        amount: remCurrent,
                        signedImpact: -remCurrent,
                        kind: .plannedSavings,
                        accountOrCategory: goal.name,
                        explanation: "Remaining monthly savings commitment for \(goal.name) this cycle.",
                        isConfirmed: true
                    ), affectsBalance: true)
                }
                if period != .oneMonth {
                    var cursor = currentCycleEnd
                    var idx = 1
                    while cursor <= horizonEnd && idx < 13 {
                        let saveDate = cal.date(byAdding: .day, value: 7, to: cursor) ?? cursor
                        if saveDate <= horizonEnd {
                            addEvent(FinancialProjectionEvent(
                                id: "save-\(goal.id.uuidString)-\(idx)",
                                title: "Save for \(goal.name)",
                                date: saveDate,
                                amount: goal.monthlyCommitment,
                                signedImpact: -goal.monthlyCommitment,
                                kind: .plannedSavings,
                                accountOrCategory: goal.name,
                                explanation: "Planned monthly savings contribution toward \(goal.name).",
                                isConfirmed: true
                            ), affectsBalance: true)
                        }
                        cursor = cal.date(byAdding: .month, value: 1, to: cursor) ?? horizonEnd.addingTimeInterval(86_400)
                        idx += 1
                    }
                }
            }
            let deadline = cal.startOfDay(for: goal.targetDate)
            if deadline >= today && deadline <= horizonEnd {
                let rem = max(0, goal.target - effectiveSaved)
                addEvent(FinancialProjectionEvent(
                    id: "goal-deadline-\(goal.id.uuidString)",
                    title: "\(goal.name) Target Date",
                    date: deadline,
                    amount: rem,
                    signedImpact: 0,
                    kind: .goalDeadline,
                    accountOrCategory: goal.name,
                    explanation: rem > 0
                        ? "\(Money.format(rem, currency)) remaining to reach your \(Money.format(goal.target, currency)) goal."
                        : "Goal target reached.",
                    isConfirmed: true
                ), affectsBalance: false)
            }
        }

        // F. Seasonal Events (Ramadan & Eid Al-Fitr / Eid Al-Adha via Umm al-Qura calendar)
        let currentVisaOutflowMonthly = currentVisaBalance / max(1.0, horizonMonths)
        let usualMonthlyExpenses = expectedMonthlyDiscretionary + monthlyBills + monthlyGoals + avgMonthlyVisaSpend
        let baseMonthlyExpenses = usualMonthlyExpenses + monthlyLoans + currentVisaOutflowMonthly
        let seasonalPredictedExtra = usualMonthlyExpenses > 0 ? usualMonthlyExpenses * 0.10 : 0
        let seasonalMarkers = upcomingIslamicSeasonalEvents(from: today, to: horizonEnd, predictedAmount: seasonalPredictedExtra, currency: currency)
        var seasonalTotalInHorizon = 0.0
        for marker in seasonalMarkers {
            addEvent(marker, affectsBalance: marker.signedImpact < -0.0005)
            seasonalTotalInHorizon += abs(marker.signedImpact)
        }

        let committedOutflowsInWindow = events
            .filter { $0.signedImpact < -0.0005 }
            .reduce(0.0) { $0 + abs($1.signedImpact) }

        let expectedMonthlyCommitments = monthlyBills + monthlyLoans + avgMonthlyVisaSpend
        let expectedMonthlyExpenses = baseMonthlyExpenses + (seasonalTotalInHorizon / horizonMonths)

        events.sort { $0.date < $1.date }
        allCandidateEvents.sort { $0.date < $1.date }

        // Build Actual Past Timeline chronologically from salary date (or cycle start) forward,
        // applying all actual transaction types and newly added assets strictly from their creation date,
        // and ending Today at `startingBalance` (equal to Net Worth for selected accounts).
        let actualPoints = buildHistoricalTimeline(
            finance: f,
            now: now,
            cycleStart: cycleInterval.start,
            calendar: cal
        )

        // Build Projected Timeline (day-by-day simulation from today until horizonEnd)
        let projectionAnchorDate = max(today, actualPoints.last?.date ?? today)
        var runningBalance = startingBalance + (cashflowByDay[today] ?? 0)
        var cumLowVar = 0.0
        var cumExpectedVar = 0.0
        var cumHighVar = 0.0

        var projectedDaily: [ProjectionTimelinePoint] = [
            ProjectionTimelinePoint(
                date: projectionAnchorDate,
                balance: runningBalance,
                isActual: false,
                bandLow: runningBalance,
                expectedWithVariable: runningBalance,
                bandHigh: runningBalance
            )
        ]
        var lowestBalance = runningBalance
        var lowestBalanceDate = today
        var shortfallDate: Date? = runningBalance < 0 ? today : nil
        var shortfallAmount: Double = runningBalance < 0 ? abs(runningBalance) : 0
        var runwayDate: Date? = (runningBalance < 0) ? today : nil

        if horizonDays > 0 {
            for dayOffset in 1...horizonDays {
                guard let d = cal.date(byAdding: .day, value: dayOffset, to: today) else { continue }
                if period == .oneMonth {
                    runningBalance += (cashflowByDay[d] ?? 0)
                    let isWknd = isWeekend(d, currency: currency, calendar: cal)
                    let dayExpectedVar = isWknd ? varProfile.weekendMean : varProfile.weekdayMean
                    cumLowVar += dayExpectedVar * varProfile.lowRatio
                    cumExpectedVar += dayExpectedVar
                    cumHighVar += dayExpectedVar * varProfile.highRatio
                } else {
                    runningBalance -= (dailyDiscretionary + dailyVisaSpend)
                    runningBalance += (cashflowByDay[d] ?? 0)
                }

                let useBand = (period == .oneMonth && varProfile.hasVariableBand)
                let ptBandLow = useBand ? (runningBalance - cumHighVar) : runningBalance
                let ptExpectedVar = useBand ? (runningBalance - cumExpectedVar) : runningBalance
                let ptBandHigh = useBand ? (runningBalance - cumLowVar) : runningBalance

                projectedDaily.append(ProjectionTimelinePoint(
                    date: d,
                    balance: runningBalance,
                    isActual: false,
                    bandLow: ptBandLow,
                    expectedWithVariable: ptExpectedVar,
                    bandHigh: ptBandHigh
                ))
                if runningBalance < lowestBalance {
                    lowestBalance = runningBalance
                    lowestBalanceDate = d
                }
                if runningBalance < 0 && shortfallDate == nil {
                    shortfallDate = d
                    shortfallAmount = abs(runningBalance)
                }
                if runwayDate == nil && (runningBalance < 0 || (useBand && ptExpectedVar < 0)) {
                    runwayDate = d
                }
            }
        }

        let projectedPoints: [ProjectionTimelinePoint] = {
            let step = horizonDays <= 90 ? 1 : (horizonDays <= 180 ? 3 : 7)
            guard step > 1 else { return projectedDaily }
            var sampled: [ProjectionTimelinePoint] = []
            for (idx, pt) in projectedDaily.enumerated() {
                if idx == 0 || idx == projectedDaily.count - 1 || idx % step == 0 || cal.isDate(pt.date, inSameDayAs: lowestBalanceDate) {
                    sampled.append(pt)
                }
            }
            return sampled
        }()

        let endPt = projectedDaily.last ?? ProjectionTimelinePoint(date: today, balance: runningBalance, isActual: false)
        let safeToSpendPerDay = max(0, runningBalance) / Double(daysUntilPayday)
        let daysBeforePaydayWhenRunsOut = runwayDate.map { max(0, cal.dateComponents([.day], from: $0, to: paydayDate).day ?? 0) }
        let payCycleStatus: PayCycleStatus = {
            if runwayDate != nil || lowestBalance < 0 || endPt.expectedWithVariable < 0 {
                return .short
            }
            if safeToSpendPerDay <= 0 || lowestBalance < startingBalance * 0.25 || (varProfile.hasVariableBand && endPt.bandLow < 0) {
                return .tight
            }
            return .onTrack
        }()

        // Assumptions, Missing Data & Real Confidence
        var assumptions: [String] = []
        var missingData: [String] = []

        if f.accounts.isEmpty {
            missingData.append("No accounts added yet — starting balance is 0.")
        }
        if period == .oneMonth {
            assumptions.append("Committed line deducts only unpaid bills, loan installments, remaining savings, and holiday expenses up to \(horizonEnd.formatted(.dateTime.day().month(.abbreviated))).")
        } else if incomeTxs.isEmpty {
            missingData.append("No recent income transactions found — projected income is treated as 0.")
        } else {
            assumptions.append("Expected monthly salary income of \(Money.format(expectedMonthlyIncome, currency)) based on your recent history.")
        }
        if varProfile.hasVariableBand && period == .oneMonth {
            let outlierNote = varProfile.smoothedOutliersCount > 0
                ? " Extreme one-off daily spikes (\(varProfile.smoothedOutliersCount)) were smoothed."
                : ""
            assumptions.append("Shaded band models 25th–75th percentile daily variable spending (weekday vs. weekend) from your last \(Int(round(historySpanDays))) days.\(outlierNote)")
        } else if nonBillSpending <= 0 {
            missingData.append("Limited spending history — variable daily spending band could not be estimated yet.")
        } else if period != .oneMonth {
            assumptions.append("Account spending pace of \(Money.format(expectedMonthlyDiscretionary, currency))/mo excluding bills & cards.")
        }
        if !f.bills.isEmpty {
            let unpaidCount = f.bills.filter { !$0.isPaidForCurrentCycle(now: now) }.count
            assumptions.append("\(unpaidCount) unpaid bill\(unpaidCount == 1 ? "" : "s") remaining this cycle included.")
        }
        if monthlyLoans > 0 {
            assumptions.append("Unpaid loan installments (\(Money.format(monthlyLoans, currency))/mo) included.")
        }
        if currentVisaBalance > 0 {
            assumptions.append("Current credit card balance (\(Money.format(currentVisaBalance, currency))) deducted from today's starting Net Worth (historical charges follow their transaction dates).")
        }
        if monthlyGoals > 0 {
            assumptions.append("Remaining monthly savings commitments included.")
        }
        if seasonalTotalInHorizon > 0 {
            assumptions.append("Seasonal/holiday buffer (+10% = \(Money.format(seasonalPredictedExtra, currency))) included.")
        }

        let hasSufficientData = !f.accounts.isEmpty && (historySpanDays >= 7 || !f.bills.isEmpty || !f.goals.isEmpty)
        let confidenceWeeksOfData = Int(floor(historySpanDays / 7.0))
        let uncertainty: ProjectionUncertainty = {
            if !hasSufficientData || historySpanDays < 14 { return .high }
            if historySpanDays < 42 || varProfile.volatilityCV > 0.65 { return .medium }
            return .low
        }()

        let primaryInsight = buildPrimaryInsight(
            period: period,
            startingBalance: startingBalance,
            projectedEndBalance: runningBalance,
            expectedEndWithVariable: endPt.expectedWithVariable,
            lowestBalance: lowestBalance,
            lowestBalanceDate: lowestBalanceDate,
            expectedMonthlyIncome: expectedMonthlyIncome,
            expectedMonthlyExpenses: expectedMonthlyExpenses,
            monthlyCommitments: expectedMonthlyCommitments,
            runwayDate: runwayDate,
            daysBeforePaydayWhenRunsOut: daysBeforePaydayWhenRunsOut,
            paydayDate: paydayDate,
            events: events,
            goals: f.goals,
            hasSufficientData: hasSufficientData,
            currency: currency
        )

        let remainingEssentialBudgets = max(0, f.essentialsRemaining)
        let projectedEndAfterBudgets = runningBalance - remainingEssentialBudgets
        if period == .oneMonth && remainingEssentialBudgets > 0.005 {
            assumptions.append("Remaining essential category budgets (\(Money.format(remainingEssentialBudgets, currency))) are tracked separately from fixed obligations.")
        }

        return FinancialProjectionResult(
            period: period,
            now: now,
            horizonEnd: horizonEnd,
            paydayDate: paydayDate,
            daysUntilPayday: daysUntilPayday,
            startingBalance: startingBalance,
            projectedEndBalance: runningBalance,
            safeToSpendPerDay: safeToSpendPerDay,
            committedOutflowsInWindow: committedOutflowsInWindow,
            expectedVariableInWindow: period == .oneMonth ? cumExpectedVar : 0,
            expectedEndWithVariable: endPt.expectedWithVariable,
            bandLowEndBalance: endPt.bandLow,
            bandHighEndBalance: endPt.bandHigh,
            lowestBalance: lowestBalance,
            lowestBalanceDate: lowestBalanceDate,
            expectedMonthlyIncome: expectedMonthlyIncome,
            expectedMonthlyExpenses: expectedMonthlyExpenses,
            expectedMonthlyCommitments: expectedMonthlyCommitments,
            expectedMonthlySavings: monthlyGoals,
            projectedSafeToSpendMonthly: f.safeToSpend.monthly,
            actualPoints: actualPoints,
            projectedPoints: projectedPoints,
            events: events,
            allEvents: allCandidateEvents,
            remainingEssentialBudgets: remainingEssentialBudgets,
            projectedEndAfterBudgets: projectedEndAfterBudgets,
            hasSufficientData: hasSufficientData,
            assumptions: assumptions,
            missingData: missingData,
            uncertainty: uncertainty,
            confidenceWeeksOfData: confidenceWeeksOfData,
            spendingVolatility: varProfile.volatilityCV,
            hasVariableBand: period == .oneMonth && varProfile.hasVariableBand,
            payCycleStatus: payCycleStatus,
            runwayDate: runwayDate,
            daysBeforePaydayWhenRunsOut: daysBeforePaydayWhenRunsOut,
            shortfallDate: shortfallDate,
            shortfallAmount: shortfallAmount,
            primaryInsight: primaryInsight
        )
    }

    // MARK: 2. Buy Now? Purchase Simulation (Strictly Hypothetical)

    static func simulateBuyNow(
        input: BuyNowSimulationInput,
        finance f: Finance,
        currency: String = AppSettings.currency,
        cachedProjection: FinancialProjectionResult? = nil
    ) -> BuyNowSimulationResult {
        let amount = input.amount
        let safe = f.safeToSpend
        let projection = cachedProjection ?? project(finance: f, period: .threeMonths, currency: currency)

        // 1. SAFE TO SPEND
        let safeBefore = safe.monthly
        let safeAfter = safeBefore - amount
        let safeStatus: SimulationStatus = {
            if safeAfter < 0 { return .risk }
            if safeBefore > 0 && safeAfter < safeBefore * 0.25 { return .caution }
            return .safe
        }()
        let safeExplanation: String = {
            switch safeStatus {
            case .safe:
                return "Leaves \(Money.format(safeAfter, currency)) in Safe to Spend after bills, essential budgets, and savings."
            case .caution:
                return "Uses over 75% of your remaining Safe to Spend buffer for this cycle."
            case .risk:
                return "Exceeds your Safe to Spend buffer by \(Money.format(abs(safeAfter), currency)) and may squeeze essential spending or bills."
            }
        }()

        // 2. SAVING GOALS
        let activeGoals = f.goals.filter { !$0.isComplete && $0.target > 0 }
        let totalSaved = activeGoals.reduce(0.0) { $0 + $1.saved }
        let totalTarget = activeGoals.reduce(0.0) { $0 + $1.target }
        let currentProgress = totalTarget > 0 ? min(1, totalSaved / totalTarget) : 0

        let monthlySurplus = max(0, projection.expectedMonthlyIncome - projection.expectedMonthlyExpenses)
        let primaryGoal = activeGoals.sorted { $0.targetDate < $1.targetDate }.first
        let goalContributionRate = max(primaryGoal?.monthlyCommitment ?? 0, monthlySurplus)

        var delayedGoalName: String? = nil
        var estimatedDelayDays: Int? = nil
        let projectedProgress: Double
        let goalStatus: SimulationStatus
        let goalExplanation: String

        if activeGoals.isEmpty {
            projectedProgress = 0
            goalStatus = .safe
            goalExplanation = "No active savings goals are currently configured."
        } else if safeAfter >= 0 {
            projectedProgress = currentProgress
            goalStatus = .safe
            goalExplanation = "Your existing savings goal commitments remain funded."
        } else {
            let shortfall = abs(safeAfter)
            let effectiveSavedAfter = max(0, totalSaved - shortfall)
            projectedProgress = totalTarget > 0 ? min(1, effectiveSavedAfter / totalTarget) : 0
            delayedGoalName = primaryGoal?.name
            if goalContributionRate > 0 {
                let delayDays = Int(ceil((shortfall / goalContributionRate) * daysPerMonth))
                estimatedDelayDays = max(1, delayDays)
                goalStatus = delayDays >= 30 ? .risk : .caution
                goalExplanation = "May delay \(primaryGoal?.name ?? "your savings goal") by about \(delayDays) day\(delayDays == 1 ? "" : "s") if funded from savings."
            } else {
                goalStatus = .caution
                goalExplanation = "Could slow down progress toward \(primaryGoal?.name ?? "your savings goals")."
            }
        }

        // 3. BUDGET
        let totalsByCat = f.spendingTotalsByCategory(in: f.thisMonth)
        let matchingBudget: Budget? = {
            if let cat = input.category {
                return f.budgets.first(where: { $0.includes(cat) })
            }
            return nil
        }()
        let hasBudgetConfigured = !f.budgets.isEmpty
        let budgetTitle: String
        let budgetBefore: Double
        if let mb = matchingBudget {
            budgetTitle = mb.displayName
            let spent = Set(mb.categories.map(\.rawValue)).reduce(0.0) { $0 + (totalsByCat[$1] ?? 0) }
            budgetBefore = mb.limit - spent
        } else {
            budgetTitle = "Total Monthly Budget"
            budgetBefore = f.budgetLeft
        }
        let budgetAfter = budgetBefore - amount
        let budgetStatus: SimulationStatus = {
            guard hasBudgetConfigured else { return .safe }
            if budgetAfter < 0 { return .risk }
            if budgetBefore > 0 && budgetAfter < budgetBefore * 0.20 { return .caution }
            return .safe
        }()
        let budgetExplanation: String = {
            guard hasBudgetConfigured else { return "No monthly budget limits are configured yet." }
            switch budgetStatus {
            case .safe:
                return "Fits comfortably within \(budgetTitle)."
            case .caution:
                return "Leaves less than 20% remaining in \(budgetTitle)."
            case .risk:
                return "Exceeds \(budgetTitle) by \(Money.format(abs(budgetAfter), currency))."
            }
        }()

        // 4. BILLS & INSTALLMENTS
        let upcomingBillsTotal = f.billsDueRestOfMonth
        let loanInstallmentsTotal = f.safeToSpendLiabilities
        let lowestAfter = projection.lowestBalance - amount
        let liquidAfter = projection.startingBalance - amount
        let billsCovered = liquidAfter >= upcomingBillsTotal
        let loansCovered = liquidAfter >= (upcomingBillsTotal + loanInstallmentsTotal)
        let createsCashShortfall = lowestAfter < 0
        let billsStatus: SimulationStatus = {
            if !billsCovered || !loansCovered || createsCashShortfall { return .risk }
            if lowestAfter < max(20, (upcomingBillsTotal + loanInstallmentsTotal) * 0.15) { return .caution }
            return .safe
        }()
        let billsExplanation: String = {
            if !billsCovered {
                return "Upcoming bills (\(Money.format(upcomingBillsTotal, currency))) may not be fully covered."
            }
            if !loansCovered {
                return "Upcoming bills and loan/card liabilities (\(Money.format(upcomingBillsTotal + loanInstallmentsTotal, currency))) exceed remaining balance."
            }
            if createsCashShortfall {
                let dStr = projection.lowestBalanceDate.formatted(.dateTime.month(.abbreviated).day())
                return "May create a projected cash shortfall of \(Money.format(abs(lowestAfter), currency)) around \(dStr)."
            }
            return "All upcoming bills and loan installments remain covered."
        }()

        // Overall status (worst of 4 pillars)
        let statuses = [safeStatus, goalStatus, budgetStatus, billsStatus]
        let overallStatus: SimulationStatus = statuses.contains(.risk) ? .risk : (statuses.contains(.caution) ? .caution : .safe)

        let summaryReason: String = {
            switch overallStatus {
            case .safe:
                return "This purchase fits within your Safe to Spend, budget, and upcoming commitments."
            case .caution:
                return "You can cover this purchase, but it leaves a tight buffer for the rest of the cycle."
            case .risk:
                if !billsCovered || !loansCovered || createsCashShortfall {
                    return "This purchase puts upcoming bills, installments, or your future balance at risk."
                }
                return "This purchase exceeds your Safe to Spend or remaining monthly budget."
            }
        }()

        var recs: [String] = []
        switch overallStatus {
        case .safe:
            recs.append("You can proceed comfortably without disturbing bills or savings goals.")
        case .caution:
            if let nextIncome = projection.events.first(where: { $0.kind == .expectedIncome }) {
                recs.append("Consider waiting until your next expected income around \(nextIncome.date.formatted(.dateTime.month(.abbreviated).day())).")
            }
            recs.append("Trimming a non-essential category this month would keep your buffer healthy.")
        case .risk:
            if safeBefore > 0 {
                recs.append("Keep the purchase under \(Money.format(safeBefore, currency)) to stay within Safe to Spend.")
            }
            if let nextIncome = projection.events.first(where: { $0.kind == .expectedIncome }) {
                recs.append("Wait until after your expected income on \(nextIncome.date.formatted(.dateTime.month(.abbreviated).day())).")
            }
            recs.append("Save for this item in a short-term goal or track it in your Wishlist until your balance recovers.")
        }

        return BuyNowSimulationResult(
            input: input,
            overallStatus: overallStatus,
            summaryReason: summaryReason,
            safeToSpend: BuyNowSafeToSpendImpact(before: safeBefore, after: safeAfter, status: safeStatus, explanation: safeExplanation),
            savingGoals: BuyNowGoalsImpact(
                currentProgress: currentProgress,
                projectedProgress: projectedProgress,
                totalSaved: totalSaved,
                totalTarget: totalTarget,
                delayedGoalName: delayedGoalName,
                estimatedDelayDays: estimatedDelayDays,
                status: goalStatus,
                explanation: goalExplanation
            ),
            budget: BuyNowBudgetImpact(beforeRemaining: budgetBefore, afterRemaining: budgetAfter, categoryTitle: budgetTitle, hasBudgetConfigured: hasBudgetConfigured, status: budgetStatus, explanation: budgetExplanation),
            bills: BuyNowBillsImpact(
                upcomingBillsTotal: upcomingBillsTotal,
                loanInstallmentsTotal: loanInstallmentsTotal,
                billsCovered: billsCovered,
                loansCovered: loansCovered,
                createsCashShortfall: createsCashShortfall,
                shortfallDate: createsCashShortfall ? projection.lowestBalanceDate : nil,
                projectedLowestAfterPurchase: lowestAfter,
                status: billsStatus,
                explanation: billsExplanation
            ),
            recommendations: recs
        )
    }

    // MARK: 3. Saving Goal Simulation (Strictly Hypothetical Until Confirmed)

    static func simulateSavingGoal(
        input: SavingGoalSimulationInput,
        finance f: Finance,
        currency: String = AppSettings.currency
    ) -> SavingGoalSimulationResult {
        let cal = Calendar.current
        let start = cal.startOfDay(for: input.startDate)
        let target = cal.startOfDay(for: input.targetDate)
        let remainingDays = max(1, cal.dateComponents([.day], from: start, to: target).day ?? 30)
        let remainingMonths = max(1.0 / 30.0, Double(remainingDays) / daysPerMonth)

        let remainingAmount = max(0, input.targetAmount - input.currentSaved)
        let requiredMonthly = remainingAmount > 0 ? (remainingAmount / remainingMonths) : 0
        let requiredWeekly = remainingAmount > 0 ? (remainingAmount / max(1.0, Double(remainingDays) / 7.0)) : 0
        let currentProgress = input.targetAmount > 0 ? min(1, input.currentSaved / input.targetAmount) : 0

        let projection = project(finance: f, period: remainingMonths > 6 ? .oneYear : .sixMonths, currency: currency)
        let safeBefore = f.safeToSpend.monthly
        let monthlyNetSurplus = max(0, projection.expectedMonthlyIncome - projection.expectedMonthlyExpenses - projection.expectedMonthlySavings)
        let affordableMonthlyCapacity = max(monthlyNetSurplus, max(0, safeBefore * 0.65))
        let safeAfter = safeBefore - requiredMonthly

        let isAchievable = remainingAmount <= 0.005 || (requiredMonthly <= max(safeBefore, monthlyNetSurplus) && safeAfter >= 0)
        let isSustainable = remainingAmount <= 0.005 || (monthlyNetSurplus > 0 ? requiredMonthly <= monthlyNetSurplus * 0.85 : requiredMonthly <= safeBefore * 0.50)

        let expectedCompletionDate: Date = {
            if remainingAmount <= 0.005 { return start }
            if isAchievable { return target }
            let realisticMonthly = max(1, affordableMonthlyCapacity)
            let neededDays = Int(ceil((remainingAmount / realisticMonthly) * daysPerMonth))
            return cal.date(byAdding: .day, value: min(neededDays, 3650), to: start) ?? target
        }()

        let projectedProgressAtTargetDate: Double = {
            guard input.targetAmount > 0 else { return 0 }
            if isAchievable { return 1.0 }
            let projectedAdded = affordableMonthlyCapacity * remainingMonths
            return min(1.0, (input.currentSaved + projectedAdded) / input.targetAmount)
        }()

        // 1. Safe to Spend
        let safeStatus: SimulationStatus = {
            if safeAfter < 0 { return .risk }
            if !isSustainable { return .caution }
            return .safe
        }()
        let safeExplanation: String = {
            switch safeStatus {
            case .safe:
                return "Affordable monthly contribution leaving \(Money.format(safeAfter, currency)) in Safe to Spend."
            case .caution:
                return "Achievable, but commits a large share of your monthly surplus."
            case .risk:
                return "Required \(Money.format(requiredMonthly, currency))/mo exceeds your available Safe to Spend."
            }
        }()

        // 2. Saving Goals
        let goalsOnTrack = isAchievable && isSustainable
        let goalsStatus: SimulationStatus = goalsOnTrack ? .safe : (isAchievable ? .caution : .risk)
        let goalsExplanation: String = remainingAmount <= 0.005
            ? "You have already saved enough to reach this goal."
            : (goalsOnTrack
                ? "On track to reach \(Money.format(input.targetAmount, currency)) by \(target.formatted(.dateTime.month(.abbreviated).year()))."
                : "At your current surplus, completion is closer to \(expectedCompletionDate.formatted(.dateTime.month(.abbreviated).year())).")

        // 3. Budget
        let budgetBefore = f.budgetLeft
        let budgetAfter = budgetBefore - requiredMonthly
        let breakdown = f.categoryBreakdown(in: f.thisMonth)
        let adjustableCategories = breakdown
            .filter { !$0.category.isEssential && $0.amount > 0 }
            .prefix(3)
            .map { $0.category.title }
        let budgetStatus: SimulationStatus = {
            if f.budgets.isEmpty { return safeStatus }
            if budgetAfter < 0 { return .risk }
            if budgetBefore > 0 && budgetAfter < budgetBefore * 0.20 { return .caution }
            return .safe
        }()
        let budgetExplanation: String = {
            if f.budgets.isEmpty { return "No monthly budgets configured; evaluated against Safe to Spend." }
            if budgetAfter < 0 {
                let cats = adjustableCategories.isEmpty ? "discretionary categories" : adjustableCategories.joined(separator: ", ")
                return "Creates a monthly budget shortage of \(Money.format(abs(budgetAfter), currency)). Consider trimming \(cats)."
            }
            return "Fits within your remaining monthly budget."
        }()

        // 4. Bills & Installments
        let billsCovered = (projection.startingBalance - requiredMonthly) >= f.billsDueRestOfMonth
        let loansCovered = (projection.startingBalance - requiredMonthly) >= (f.billsDueRestOfMonth + f.safeToSpendLiabilities)
        let createsShortfall = (projection.lowestBalance - requiredMonthly) < 0
        let billsStatus: SimulationStatus = (!billsCovered || !loansCovered || createsShortfall) ? .risk : .safe
        let billsExplanation: String = billsStatus == .safe
            ? "Upcoming bills and installments remain covered with this saving plan."
            : "This monthly saving amount could strain upcoming bills or create a projected cash shortfall."

        let statuses = [safeStatus, goalsStatus, budgetStatus, billsStatus]
        let overallStatus: SimulationStatus = statuses.contains(.risk) ? .risk : (statuses.contains(.caution) ? .caution : .safe)

        let summaryReason: String = {
            switch overallStatus {
            case .safe:
                return "This goal is achievable and sustainable at \(Money.format(requiredMonthly, currency))/mo."
            case .caution:
                return "Achievable, though \(Money.format(requiredMonthly, currency))/mo will keep your monthly buffer tight."
            case .risk:
                return "Saving \(Money.format(requiredMonthly, currency))/mo is higher than your current safe monthly capacity."
            }
        }()

        let suggestedAffordable = max(0, (affordableMonthlyCapacity * 0.85))
        let suggestedExtendedMonths: Int? = {
            guard !isAchievable, suggestedAffordable > 1 else { return nil }
            return max(Int(ceil(remainingMonths)) + 1, Int(ceil(remainingAmount / suggestedAffordable)))
        }()

        var suggestions: [String] = []
        if !isAchievable || !isSustainable {
            if let ext = suggestedExtendedMonths {
                suggestions.append("Extend the saving period to \(ext) months to lower the monthly amount to \(Money.format(remainingAmount / Double(ext), currency))/mo.")
            }
            if suggestedAffordable > 0 {
                let lowerTarget = input.currentSaved + (suggestedAffordable * remainingMonths)
                suggestions.append("Or reduce the target to \(Money.format(lowerTarget, currency)) to stay within \(Money.format(suggestedAffordable, currency))/mo.")
            }
            if !adjustableCategories.isEmpty {
                suggestions.append("Adjusting \(adjustableCategories.joined(separator: " or ")) spending could free up extra monthly savings.")
            }
        } else {
            suggestions.append("Setting aside \(Money.format(requiredMonthly, currency))/mo (\(Money.format(requiredWeekly, currency))/wk) keeps you on schedule.")
        }

        return SavingGoalSimulationResult(
            input: input,
            remainingAmount: remainingAmount,
            remainingDays: remainingDays,
            remainingMonths: remainingMonths,
            requiredMonthlyContribution: requiredMonthly,
            requiredWeeklyContribution: requiredWeekly,
            currentProgress: currentProgress,
            projectedProgressAtTargetDate: projectedProgressAtTargetDate,
            expectedCompletionDate: expectedCompletionDate,
            isAchievable: isAchievable,
            isSustainable: isSustainable,
            overallStatus: overallStatus,
            summaryReason: summaryReason,
            safeToSpendBeforeMonthly: safeBefore,
            safeToSpendAfterMonthly: safeAfter,
            safeToSpendStatus: safeStatus,
            safeToSpendExplanation: safeExplanation,
            goalsOnTrack: goalsOnTrack,
            goalsStatus: goalsStatus,
            goalsExplanation: goalsExplanation,
            budgetRemainingBefore: budgetBefore,
            budgetRemainingAfter: budgetAfter,
            adjustableCategories: adjustableCategories,
            budgetStatus: budgetStatus,
            budgetExplanation: budgetExplanation,
            billsCovered: billsCovered,
            loansCovered: loansCovered,
            createsCashShortfall: createsShortfall,
            billsStatus: billsStatus,
            billsExplanation: billsExplanation,
            smartSuggestions: suggestions,
            suggestedAffordableMonthly: suggestedAffordable,
            suggestedExtendedMonths: suggestedExtendedMonths
        )
    }

    // MARK: Helpers

    private static func upcomingIslamicSeasonalEvents(from start: Date, to end: Date, predictedAmount: Double, currency: String) -> [FinancialProjectionEvent] {
        let hijri = Calendar(identifier: .islamicUmmAlQura)
        let startYear = hijri.component(.year, from: start)
        let endYear = hijri.component(.year, from: end)
        var out: [FinancialProjectionEvent] = []
        let amt = predictedAmount > 0 ? predictedAmount : 0
        let impact = amt > 0 ? -amt : 0

        for year in startYear...endYear {
            // Ramadan: 1 Ramadan (month 9, day 1)
            if let ramadan = hijri.date(from: DateComponents(year: year, month: 9, day: 1)),
               ramadan >= start && ramadan <= end {
                out.append(FinancialProjectionEvent(
                    id: "seasonal-ramadan-\(year)",
                    title: "Ramadan",
                    date: ramadan,
                    amount: amt,
                    signedImpact: impact,
                    kind: .seasonalRamadan,
                    accountOrCategory: "Seasonal Planning",
                    explanation: amt > 0
                        ? "Ramadan falls in this period — predicted +10% seasonal expense (\(Money.format(amt, currency))) based on your usual monthly spending."
                        : "Ramadan begins around this date. Plan ahead for seasonal groceries, dining, and family gifting.",
                    isConfirmed: false
                ))
            }
            // Eid Al-Fitr: 1 Shawwal (month 10, day 1)
            if let eidFitr = hijri.date(from: DateComponents(year: year, month: 10, day: 1)),
               eidFitr >= start && eidFitr <= end {
                out.append(FinancialProjectionEvent(
                    id: "seasonal-eid-fitr-\(year)",
                    title: "Eid Al-Fitr",
                    date: eidFitr,
                    amount: amt,
                    signedImpact: impact,
                    kind: .seasonalEid,
                    accountOrCategory: "Seasonal Planning",
                    explanation: amt > 0
                        ? "Eid Al-Fitr falls in this period — predicted +10% holiday expense (\(Money.format(amt, currency))) based on your usual monthly spending."
                        : "Eid Al-Fitr falls within your selected period. Consider reserving a buffer for gifts and celebrations.",
                    isConfirmed: false
                ))
            }
            // Eid Al-Adha: 10 Dhul Hijjah (month 12, day 10)
            if let eidAdha = hijri.date(from: DateComponents(year: year, month: 12, day: 10)),
               eidAdha >= start && eidAdha <= end {
                out.append(FinancialProjectionEvent(
                    id: "seasonal-eid-adha-\(year)",
                    title: "Eid Al-Adha",
                    date: eidAdha,
                    amount: amt,
                    signedImpact: impact,
                    kind: .seasonalEid,
                    accountOrCategory: "Seasonal Planning",
                    explanation: amt > 0
                        ? "Eid Al-Adha falls in this period — predicted +10% holiday expense (\(Money.format(amt, currency))) based on your usual monthly spending."
                        : "Eid Al-Adha falls within your selected period. Plan ahead for travel or holiday spending.",
                    isConfirmed: false
                ))
            }
        }
        return out
    }

    private static func inferredLoanDueDate(
        for loan: Account,
        transactions: [MoneyTransaction],
        today: Date,
        horizonEnd: Date,
        calendar cal: Calendar
    ) -> Date? {
        let matchingTx = transactions.first { tx in
            !tx.isPending && (
                tx.accountID == loan.id
                    || tx.toAccountID == loan.id
                    || (loan.loanMonthlyInstallment > 0
                        && abs(tx.amount - loan.loanMonthlyInstallment) < 5.0
                        && tx.merchant.localizedCaseInsensitiveContains(loan.name))
            )
        }
        guard let anchor = matchingTx?.date ?? loan.lastLoanInstallmentPaidAt else { return nil }
        let targetDay = min(28, max(1, cal.component(.day, from: anchor)))
        let currentComps = cal.dateComponents([.year, .month], from: today)
        for mOffset in 0...1 {
            guard let baseMonth = cal.date(from: currentComps).flatMap({ cal.date(byAdding: .month, value: mOffset, to: $0) }) else {
                continue
            }
            var comps = cal.dateComponents([.year, .month], from: baseMonth)
            comps.day = targetDay
            if let candidate = cal.date(from: comps).map({ cal.startOfDay(for: $0) }),
               candidate >= today && candidate <= horizonEnd {
                return candidate
            }
        }
        return nil
    }

    private struct VariableSpendingProfile {
        let weekdayMean: Double
        let weekendMean: Double
        let lowRatio: Double
        let highRatio: Double
        let volatilityCV: Double
        let hasVariableBand: Bool
        let smoothedOutliersCount: Int
    }

    private static func isWeekend(_ date: Date, currency: String, calendar cal: Calendar) -> Bool {
        let gccCurrencies: Set<String> = ["BHD", "SAR", "AED", "KWD", "QAR", "OMR", "EGP", "JOD"]
        if gccCurrencies.contains(currency.uppercased()) {
            let wd = cal.component(.weekday, from: date)
            return wd == 6 || wd == 7 // Friday or Saturday
        }
        return cal.isDateInWeekend(date)
    }

    private static func computeVariableSpendingProfile(
        discretionaryTxs: [MoneyTransaction],
        visaTxs: [MoneyTransaction],
        overlay: SharedExpenseOverlay,
        today: Date,
        historySpanDays: Double,
        currency: String,
        calendar cal: Calendar
    ) -> VariableSpendingProfile {
        let combined = discretionaryTxs + visaTxs
        guard historySpanDays >= 14, !combined.isEmpty else {
            return VariableSpendingProfile(weekdayMean: 0, weekendMean: 0, lowRatio: 0.75, highRatio: 1.25, volatilityCV: 0, hasVariableBand: false, smoothedOutliersCount: 0)
        }

        var rawSpendByDay: [Date: Double] = [:]
        for tx in combined {
            let amt = overlay.effectiveSpendingAmount(for: tx)
            guard amt > 0 else { continue }
            let day = cal.startOfDay(for: tx.date)
            rawSpendByDay[day, default: 0] += amt
        }

        // Smooth isolated one-off daily spikes via Tukey upper fence so rare large purchases don't skew daily variable pace.
        let activeSorted = rawSpendByDay.values.sorted()
        var spendByDay = rawSpendByDay
        var smoothedCount = 0
        if activeSorted.count >= 6 {
            let p25Idx = Double(activeSorted.count - 1) * 0.25
            let p75Idx = Double(activeSorted.count - 1) * 0.75
            let p25 = lerp(activeSorted[Int(floor(p25Idx))], activeSorted[Int(ceil(p25Idx))], p25Idx - floor(p25Idx))
            let p75 = lerp(activeSorted[Int(floor(p75Idx))], activeSorted[Int(ceil(p75Idx))], p75Idx - floor(p75Idx))
            let iqr = max(0, p75 - p25)
            let upperCap = max(p75 * 2.5, p75 + 1.5 * iqr)
            if upperCap > 0 {
                for (day, amt) in rawSpendByDay where amt > upperCap {
                    spendByDay[day] = upperCap
                    smoothedCount += 1
                }
            }
        }

        let totalSpend = spendByDay.values.reduce(0, +)
        guard totalSpend > 0 else {
            return VariableSpendingProfile(weekdayMean: 0, weekendMean: 0, lowRatio: 0.75, highRatio: 1.25, volatilityCV: 0, hasVariableBand: false, smoothedOutliersCount: 0)
        }

        let span = max(14, min(90, Int(round(historySpanDays))))
        let earliest = cal.date(byAdding: .day, value: -(span - 1), to: today) ?? today

        var weekdayTotal = 0.0
        var weekdayCount = 0
        var weekendTotal = 0.0
        var weekendCount = 0
        var weeklyTotals: [Double] = []
        var currentWeekSum = 0.0
        var dayInWeek = 0

        for offset in 0..<span {
            guard let d = cal.date(byAdding: .day, value: offset, to: earliest) else { continue }
            let amt = spendByDay[d] ?? 0
            if isWeekend(d, currency: currency, calendar: cal) {
                weekendTotal += amt
                weekendCount += 1
            } else {
                weekdayTotal += amt
                weekdayCount += 1
            }
            currentWeekSum += amt
            dayInWeek += 1
            if dayInWeek == 7 {
                weeklyTotals.append(currentWeekSum)
                currentWeekSum = 0
                dayInWeek = 0
            }
        }
        if dayInWeek >= 4 {
            weeklyTotals.append(currentWeekSum * (7.0 / Double(dayInWeek)))
        }

        let overallDaily = totalSpend / Double(span)
        let weekdayMean = weekdayCount > 0 ? (weekdayTotal / Double(weekdayCount)) : overallDaily
        let weekendMean = weekendCount > 0 ? (weekendTotal / Double(weekendCount)) : overallDaily

        let weekMean = weeklyTotals.isEmpty ? 0 : (weeklyTotals.reduce(0, +) / Double(weeklyTotals.count))
        let variance = weeklyTotals.count >= 2 && weekMean > 0
            ? weeklyTotals.reduce(0.0) { $0 + pow($1 - weekMean, 2) } / Double(weeklyTotals.count)
            : 0
        let stdDev = sqrt(variance)
        let volatilityCV = weekMean > 0 ? (stdDev / weekMean) : 0

        let sortedWeeks = weeklyTotals.sorted()
        let lowRatio: Double
        let highRatio: Double
        if sortedWeeks.count >= 2 && weekMean > 0 {
            let p25Idx = Double(sortedWeeks.count - 1) * 0.25
            let p75Idx = Double(sortedWeeks.count - 1) * 0.75
            let p25 = lerp(sortedWeeks[Int(floor(p25Idx))], sortedWeeks[Int(ceil(p25Idx))], p25Idx - floor(p25Idx))
            let p75 = lerp(sortedWeeks[Int(floor(p75Idx))], sortedWeeks[Int(ceil(p75Idx))], p75Idx - floor(p75Idx))
            lowRatio = max(0.35, min(0.95, p25 / weekMean))
            highRatio = min(2.25, max(1.05, p75 / weekMean))
        } else {
            lowRatio = 0.75
            highRatio = 1.25
        }

        return VariableSpendingProfile(
            weekdayMean: weekdayMean,
            weekendMean: weekendMean,
            lowRatio: lowRatio,
            highRatio: highRatio,
            volatilityCV: volatilityCV,
            hasVariableBand: true,
            smoothedOutliersCount: smoothedCount
        )
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private static func buildPrimaryInsight(
        period: ForecastPeriod,
        startingBalance: Double,
        projectedEndBalance: Double,
        expectedEndWithVariable: Double,
        lowestBalance: Double,
        lowestBalanceDate: Date,
        expectedMonthlyIncome: Double,
        expectedMonthlyExpenses: Double,
        monthlyCommitments: Double,
        runwayDate: Date?,
        daysBeforePaydayWhenRunsOut: Int?,
        paydayDate: Date,
        events: [FinancialProjectionEvent],
        goals: [SavingsGoal],
        hasSufficientData: Bool,
        currency: String
    ) -> PrimaryForecastInsight {
        if !hasSufficientData {
            return PrimaryForecastInsight(
                title: "Add more activity for sharper forecasts",
                what: period == .oneMonth
                    ? "Your pay-cycle forecast is based on limited history."
                    : "Your \(period.title.lowercased()) projection is based on limited history.",
                why: "Adding your bank accounts, recent transactions, or recurring bills gives FALAK a reliable baseline.",
                when: period == .oneMonth
                    ? "Until \(paydayDate.formatted(.dateTime.day().month(.abbreviated)))"
                    : "Over the next \(period.title.lowercased())",
                action: "Import bank SMS or add your regular bills to unlock accurate cashflow forecasts.",
                severity: .caution,
                isAIEnhanced: false
            )
        }

        if let rDate = runwayDate {
            let dateStr = rDate.formatted(.dateTime.day().month(.abbreviated))
            let daysText = daysBeforePaydayWhenRunsOut.map {
                $0 > 0 ? ", \($0) day\($0 == 1 ? "" : "s") before payday" : " on payday eve"
            } ?? ""
            let effectiveEnd = min(lowestBalance, expectedEndWithVariable)
            return PrimaryForecastInsight(
                title: "Runs out on \(dateStr)\(daysText)",
                what: "Projected balance reaches \(Money.format(effectiveEnd, currency)) before your next payday.",
                why: "Remaining obligations and expected spending outpace your available balance.",
                when: "Around \(dateStr)\(daysText)",
                action: "Pause non-essential spending or cover obligations before \(dateStr) to reach payday safely.",
                severity: .risk,
                isAIEnhanced: false
            )
        }

        if period != .oneMonth && expectedMonthlyIncome > 0 && expectedMonthlyExpenses > expectedMonthlyIncome * 1.05 {
            let gap = expectedMonthlyExpenses - expectedMonthlyIncome
            return PrimaryForecastInsight(
                title: "Spending pace exceeds usual income",
                what: "Projected monthly outflow exceeds income by about \(Money.format(gap, currency))/mo.",
                why: "Variable spending plus \(Money.format(monthlyCommitments, currency))/mo in bills and installments is higher than recent income.",
                when: "Across the next \(period.title.lowercased())",
                action: "Review non-essential category budgets or test adjustments before making big purchases.",
                severity: .caution,
                isAIEnhanced: false
            )
        }

        if lowestBalance < startingBalance * 0.40 && startingBalance > 0 {
            let dateStr = lowestBalanceDate.formatted(.dateTime.month(.abbreviated).day())
            let nextIncome = events.first(where: { $0.kind == .expectedIncome && $0.date > lowestBalanceDate })
            let whyText = nextIncome != nil
                ? "Scheduled bills and installments hit before your next expected income."
                : "Remaining scheduled obligations lower your cash buffer before payday."
            return PrimaryForecastInsight(
                title: "Balance gets tight before payday",
                what: "Your committed balance dips to \(Money.format(lowestBalance, currency)).",
                why: whyText,
                when: "Around \(dateStr)",
                action: "Keep a cushion for upcoming bills until payday arrives.",
                severity: .caution,
                isAIEnhanced: false
            )
        }

        if period != .oneMonth,
           let nextGoal = goals.first(where: { !$0.isComplete && $0.target > 0 }),
           projectedEndBalance > startingBalance + (nextGoal.target - nextGoal.saved) * 0.25 {
            return PrimaryForecastInsight(
                title: "Positive momentum toward your goals",
                what: "Your projected balance grows by \(Money.format(projectedEndBalance - startingBalance, currency)) over \(period.title.lowercased()).",
                why: "Your expected income comfortably covers bills, installments, and current spending.",
                when: "Over the next \(period.title.lowercased())",
                action: "Consider allocating part of this surplus to reach \(nextGoal.name) earlier.",
                severity: .safe,
                isAIEnhanced: false
            )
        }

        return PrimaryForecastInsight(
            title: "On track for payday",
            what: "Projected to finish at \(Money.format(projectedEndBalance, currency)) after remaining obligations.",
            why: "Your current balance covers all upcoming unpaid bills, loans, savings, and seasonal expenses in this cycle.",
            when: "Through \(paydayDate.formatted(.dateTime.day().month(.abbreviated)))",
            action: "Drag across the chart or use Buy Now? below to test upcoming plans safely.",
            severity: .safe,
            isAIEnhanced: false
        )
    }

    // MARK: - This Month vs Last Month Expense Pace Comparison

    struct MonthlyExpenseComparisonPoint: Identifiable, Hashable {
        var id: Int { dayNumber }
        let dayNumber: Int
        let date: Date
        let cumulativeAmount: Double
    }

    struct MonthlyExpenseComparison: Hashable {
        let headline: String
        let thisMonthTotalSoFar: Double
        let lastMonthTotalAtSameDay: Double
        let lastMonthFullTotal: Double
        let currentDayNumber: Int
        let totalDaysInCycle: Int
        let cycleStartDate: Date
        let cycleEndDate: Date
        let thisMonthPoints: [MonthlyExpenseComparisonPoint]
        let lastMonthUpToTodayPoints: [MonthlyExpenseComparisonPoint]
        let lastMonthAfterTodayPoints: [MonthlyExpenseComparisonPoint]
        let allLastMonthPoints: [MonthlyExpenseComparisonPoint]

        var differenceAmount: Double {
            thisMonthTotalSoFar - lastMonthTotalAtSameDay
        }

        var isSpendingLess: Bool {
            thisMonthTotalSoFar <= lastMonthTotalAtSameDay + 0.0005
        }

        var hasAnyData: Bool {
            thisMonthTotalSoFar > 0 || lastMonthFullTotal > 0
        }
    }

    static func monthlyExpenseComparison(
        finance f: Finance,
        visaTransactions: [MoneyTransaction] = [],
        currency: String = AppSettings.currency
    ) -> MonthlyExpenseComparison {
        let cal = Calendar.current
        let today = cal.startOfDay(for: f.now)
        let thisInterval = f.thisMonth
        let lastInterval = f.lastMonth
        let thisStart = cal.startOfDay(for: thisInterval.start)
        let thisEndExclusive = cal.startOfDay(for: thisInterval.end)
        let thisCycleLastDay = cal.date(byAdding: .day, value: -1, to: thisEndExclusive) ?? today
        let lastStart = cal.startOfDay(for: lastInterval.start)
        let lastEndExclusive = cal.startOfDay(for: lastInterval.end)

        let totalDaysThisCycle = max(1, cal.dateComponents([.day], from: thisStart, to: thisEndExclusive).day ?? 30)
        let totalDaysLastCycle = max(1, cal.dateComponents([.day], from: lastStart, to: lastEndExclusive).day ?? 30)
        let currentDayNumber = min(
            totalDaysThisCycle,
            max(1, (cal.dateComponents([.day], from: thisStart, to: today).day ?? 0) + 1)
        )

        let bankAccountIDs = Set(f.accounts.filter { $0.kind == .bank }.map(\.id))

        func isIncludedInExpensePace(_ tx: MoneyTransaction) -> Bool {
            guard !tx.isPending else { return false }
            if tx.isSpending || f.sharedExpenseOverlay.isIncludedAsAdjustedExpense(tx) {
                return true
            }
            // For bank accounts, combine outgoing transfers, internal transfers, and Visa payments with expenses.
            guard let accID = tx.accountID, bankAccountIDs.contains(accID) else { return false }
            let effType = tx.effectiveTransactionType
            let isInflow = tx.isIncome || effType == .transferIn || effType == .income || effType == .refund || tx.category == .transferIn
            guard !isInflow else { return false }
            return tx.isTransfer
                || effType == .transferOut
                || effType == .internalTransfer
                || tx.category == .visaTransfer
        }

        func expensePaceAmount(for tx: MoneyTransaction) -> Double {
            // If linked to an incoming transfer (reimbursement), count the total of this transaction only.
            if let adj = f.sharedExpenseOverlay.activeAdjustment(for: tx.id),
               !adj.reimbursementAllocations.isEmpty {
                return tx.amount
            }
            return f.sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
        }

        var seenIDs = Set<UUID>()
        var allSpending: [MoneyTransaction] = []
        for tx in f.transactions where isIncludedInExpensePace(tx) && seenIDs.insert(tx.id).inserted {
            allSpending.append(tx)
        }
        for tx in visaTransactions where isIncludedInExpensePace(tx) && seenIDs.insert(tx.id).inserted {
            allSpending.append(tx)
        }

        var thisByDay: [Int: Double] = [:]
        var lastByDay: [Int: Double] = [:]
        let endOfToday = cal.date(byAdding: .day, value: 1, to: today) ?? f.now.addingTimeInterval(86_400)

        for tx in allSpending {
            let amt = expensePaceAmount(for: tx)
            guard amt > 0 else { continue }
            if tx.date >= thisInterval.start && tx.date < min(thisInterval.end, endOfToday) {
                let dNum = min(
                    currentDayNumber,
                    max(1, (cal.dateComponents([.day], from: thisStart, to: cal.startOfDay(for: tx.date)).day ?? 0) + 1)
                )
                thisByDay[dNum, default: 0] += amt
            } else if tx.date >= lastInterval.start && tx.date < lastInterval.end {
                let dNum = min(
                    totalDaysLastCycle,
                    max(1, (cal.dateComponents([.day], from: lastStart, to: cal.startOfDay(for: tx.date)).day ?? 0) + 1)
                )
                lastByDay[dNum, default: 0] += amt
            }
        }

        var thisPoints: [MonthlyExpenseComparisonPoint] = []
        var cumThis = 0.0
        for day in 1...currentDayNumber {
            cumThis += (thisByDay[day] ?? 0)
            let d = cal.date(byAdding: .day, value: day - 1, to: thisStart) ?? today
            thisPoints.append(MonthlyExpenseComparisonPoint(dayNumber: day, date: d, cumulativeAmount: cumThis))
        }

        var lastCumByDay: [Double] = Array(repeating: 0, count: totalDaysLastCycle + 1)
        var cumLast = 0.0
        for day in 1...totalDaysLastCycle {
            cumLast += (lastByDay[day] ?? 0)
            lastCumByDay[day] = cumLast
        }
        let lastFullTotal = cumLast

        var allLastPoints: [MonthlyExpenseComparisonPoint] = []
        var lastUpToToday: [MonthlyExpenseComparisonPoint] = []
        var lastAfterToday: [MonthlyExpenseComparisonPoint] = []

        for day in 1...totalDaysThisCycle {
            let mappedLastDay = min(day, totalDaysLastCycle)
            let d = cal.date(byAdding: .day, value: day - 1, to: thisStart) ?? today
            let val = lastCumByDay[mappedLastDay]
            let pt = MonthlyExpenseComparisonPoint(dayNumber: day, date: d, cumulativeAmount: val)
            allLastPoints.append(pt)
            if day <= currentDayNumber {
                lastUpToToday.append(pt)
            }
            if day >= currentDayNumber {
                lastAfterToday.append(pt)
            }
        }

        let thisSoFar = thisPoints.last?.cumulativeAmount ?? 0
        let lastAtSameDay = lastUpToToday.last?.cumulativeAmount ?? 0
        let diff = thisSoFar - lastAtSameDay
        let tolerance = max(1.0, lastAtSameDay * 0.03)

        let headline: String = {
            if thisSoFar <= 0.0005 && lastFullTotal <= 0.0005 {
                return "No expenses recorded yet in this cycle or last cycle."
            }
            if lastAtSameDay <= 0.0005 && thisSoFar > 0 {
                return "You've spent \(Money.format(thisSoFar, currency)) so far this cycle."
            }
            if diff < -tolerance {
                return "So far, you're spending less than last month."
            }
            if diff > tolerance {
                return "So far, you're spending more than last month."
            }
            return "So far, your spending pace matches last month."
        }()

        return MonthlyExpenseComparison(
            headline: headline,
            thisMonthTotalSoFar: thisSoFar,
            lastMonthTotalAtSameDay: lastAtSameDay,
            lastMonthFullTotal: lastFullTotal,
            currentDayNumber: currentDayNumber,
            totalDaysInCycle: totalDaysThisCycle,
            cycleStartDate: thisStart,
            cycleEndDate: thisCycleLastDay,
            thisMonthPoints: thisPoints,
            lastMonthUpToTodayPoints: lastUpToToday,
            lastMonthAfterTodayPoints: lastAfterToday,
            allLastMonthPoints: allLastPoints
        )
    }

    // MARK: - Salary-Anchored Historical Balance Reconstruction

    /// Builds actual daily Net Worth points chronologically forward from the detected salary date
    /// (or cycle start when no salary is present), applying all real transaction types and adding
    /// newly created assets strictly from their creation date onward, ending Today at `f.netWorth`.
    private static func buildHistoricalTimeline(
        finance f: Finance,
        now: Date,
        cycleStart: Date,
        calendar cal: Calendar
    ) -> [ProjectionTimelinePoint] {
        let today = cal.startOfDay(for: now)
        let endOfToday = cal.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86_400)
        let nwAccounts = f.accounts.filter(\.includeInNetWorth)
        guard !nwAccounts.isEmpty else { return [] }

        let pastTxs = f.transactions.filter { !$0.isPending && $0.date < endOfToday }
        let selectedBank = nwAccounts.first(where: { $0.kind == .bank })
        let primaryFallbackID = (selectedBank ?? nwAccounts.first(where: { !$0.kind.isLiability }))?.id
        let preferredSalaryAccountIDs: Set<UUID> = {
            if let bank = selectedBank { return [bank.id] }
            return Set(nwAccounts.filter { !$0.kind.isLiability }.map(\.id))
        }()

        let salaryTx = detectSalaryTransaction(
            in: pastTxs,
            preferredAccountIDs: preferredSalaryAccountIDs,
            cycleStart: cycleStart,
            today: today,
            calendar: cal
        )

        let thirtyDaysAgo = cal.date(byAdding: .day, value: -30, to: today) ?? today
        let fallbackStart = min(today, max(cal.startOfDay(for: cycleStart), thirtyDaysAgo))
        let historyStart: Date = {
            if let sal = salaryTx {
                return min(today, cal.startOfDay(for: sal.date))
            }
            return fallbackStart
        }()

        var days: [Date] = []
        var cursor = historyStart
        while cursor <= today {
            days.append(cursor)
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        guard !days.isEmpty else {
            return [ProjectionTimelinePoint(date: today, balance: f.netWorth, isActual: true)]
        }

        let salaryBankID = salaryTx?.accountID ?? primaryFallbackID
        var totalByDay = Array(repeating: 0.0, count: days.count)
        var startOfFirstDayTotal = 0.0

        for acc in nwAccounts {
            if acc.kind == .loan { continue }
            let currentNW = acc.kind.isLiability ? -acc.netWorthLiabilityAmount : acc.balance

            if let sal = salaryTx, acc.id == salaryBankID {
                var postByDay: [Date: Double] = [:]
                for tx in pastTxs {
                    guard tx.id != sal.id else { continue }
                    let afterSalaryMoment = tx.date > sal.date || (tx.date == sal.date && !tx.isOrdinaryIncome)
                    guard afterSalaryMoment else { continue }
                    let eff = accountNetWorthEffect(tx, for: acc, primaryFallbackID: primaryFallbackID)
                    guard eff != 0 else { continue }
                    let txDay = cal.startOfDay(for: tx.date)
                    postByDay[txDay, default: 0] += eff
                }

                let resolvedSalarySMSBalance: Double? = {
                    if let direct = sal.smsBalance, !sal.smsBalanceIsCardLimit {
                        return direct
                    }
                    if let raw = sal.rawText, !sal.smsBalanceIsCardLimit {
                        return SMSParser.balance(in: raw)
                    }
                    return nil
                }()

                let bankStartAfterSalary: Double
                if let smsBal = resolvedSalarySMSBalance {
                    bankStartAfterSalary = smsBal
                } else {
                    let totalPostDelta = postByDay.values.reduce(0, +)
                    bankStartAfterSalary = currentNW - totalPostDelta
                }

                startOfFirstDayTotal += bankStartAfterSalary
                var running = bankStartAfterSalary
                for i in days.indices {
                    running += (postByDay[days[i]] ?? 0)
                    totalByDay[i] += (i == days.count - 1) ? currentNW : running
                }
                continue
            }

            let isCreatedAfterStart: Bool = {
                guard acc.kind != .bank else { return false }
                return cal.startOfDay(for: acc.createdAt) > historyStart
            }()

            let createdDay = cal.startOfDay(for: acc.createdAt)
            let activeStartDay = isCreatedAfterStart ? createdDay : historyStart
            if activeStartDay > today {
                totalByDay[days.count - 1] += currentNW
                if days.count == 1 {
                    startOfFirstDayTotal += currentNW
                }
                continue
            }

            var effectsByDay: [Date: Double] = [:]
            var totalDelta = 0.0
            for tx in pastTxs {
                let inRange: Bool
                if isCreatedAfterStart {
                    inRange = tx.date >= acc.createdAt
                } else {
                    inRange = tx.date >= historyStart
                }
                guard inRange else { continue }
                let eff = accountNetWorthEffect(tx, for: acc, primaryFallbackID: primaryFallbackID)
                guard eff != 0 else { continue }
                let txDay = cal.startOfDay(for: tx.date)
                effectsByDay[txDay, default: 0] += eff
                totalDelta += eff
            }

            let openingBalance = currentNW - totalDelta
            if activeStartDay <= days[0] {
                startOfFirstDayTotal += openingBalance
            }
            var running = openingBalance
            for i in days.indices {
                let day = days[i]
                if day < activeStartDay {
                    continue
                }
                running += (effectsByDay[day] ?? 0)
                totalByDay[i] += (i == days.count - 1) ? currentNW : running
            }
        }

        // Guarantee Today matches `f.netWorth` cleanly
        totalByDay[days.count - 1] = f.netWorth

        if salaryTx != nil && abs(startOfFirstDayTotal - totalByDay[0]) > 0.0005 {
            var points: [ProjectionTimelinePoint] = []
            if days.count > 1 {
                points.append(ProjectionTimelinePoint(date: days[0], balance: startOfFirstDayTotal, isActual: true))
                points.append(ProjectionTimelinePoint(date: days[0].addingTimeInterval(12 * 3600), balance: totalByDay[0], isActual: true))
                for i in 1..<days.count {
                    points.append(ProjectionTimelinePoint(date: days[i], balance: totalByDay[i], isActual: true))
                }
            } else {
                points.append(ProjectionTimelinePoint(date: days[0], balance: startOfFirstDayTotal, isActual: true))
                points.append(ProjectionTimelinePoint(date: days[0].addingTimeInterval(6 * 3600), balance: totalByDay[0], isActual: true))
            }
            return points
        }

        return zip(days, totalByDay).map { day, val in
            ProjectionTimelinePoint(date: day, balance: val, isActual: true)
        }
    }

    private static func detectSalaryTransaction(
        in pastTxs: [MoneyTransaction],
        preferredAccountIDs: Set<UUID>,
        cycleStart: Date,
        today: Date,
        calendar cal: Calendar
    ) -> MoneyTransaction? {
        let cycleSearchStart = cal.date(byAdding: .day, value: -7, to: cycleStart) ?? cycleStart
        let lookback45 = cal.date(byAdding: .day, value: -45, to: today) ?? today

        func matchesPreferredAccount(_ tx: MoneyTransaction) -> Bool {
            guard !preferredAccountIDs.isEmpty else { return true }
            if let accID = tx.accountID {
                return preferredAccountIDs.contains(accID)
            }
            return true
        }

        let explicitKeywords = ["salary", "payroll", "wages", "stipend", "راتب", "رواتب", "معاش"]
        let explicitSalaries = pastTxs.filter { tx in
            guard tx.isOrdinaryIncome, tx.amount > 0, matchesPreferredAccount(tx) else { return false }
            let haystack = "\(tx.merchant) \(tx.note) \(tx.rawText ?? "") \(tx.smsClassificationReason) \(tx.categoryRaw)".lowercased()
            return explicitKeywords.contains(where: { haystack.contains($0) })
        }

        if let inCycleExplicit = explicitSalaries
            .filter({ $0.date >= cycleSearchStart })
            .max(by: { $0.date < $1.date }) {
            return inCycleExplicit
        }
        if let recentExplicit = explicitSalaries
            .filter({ $0.date >= lookback45 })
            .max(by: { $0.date < $1.date }) {
            return recentExplicit
        }

        let incomeCandidates = pastTxs.filter { tx in
            guard tx.isOrdinaryIncome, tx.amount > 0, matchesPreferredAccount(tx) else { return false }
            let isIncomeCategoryOrType = (tx.category == .income) || (tx.smsTransactionType == .income)
            return isIncomeCategoryOrType && tx.date >= cycleSearchStart
        }
        return incomeCandidates.max {
            if abs($0.amount - $1.amount) > 0.01 { return $0.amount < $1.amount }
            return $0.date < $1.date
        }
    }

    /// Net-worth impact of `tx` on a single `account`.
    /// Two-sided transfers subtract on `tx.accountID` and add on `tx.toAccountID` (so when both accounts are selected,
    /// internal transfers cancel cleanly to 0 without double-counting; `.loan` destinations contribute 0 to Net Worth).
    private static func accountNetWorthEffect(
        _ tx: MoneyTransaction,
        for account: Account,
        primaryFallbackID: UUID?
    ) -> Double {
        guard account.kind != .loan else { return 0 }
        if let toID = tx.toAccountID {
            if tx.accountID == toID { return 0 }
            if tx.accountID == account.id { return -tx.amount }
            if toID == account.id { return tx.amount }
            return 0
        }
        let matchesAccount = (tx.accountID == account.id) || (tx.accountID == nil && account.id == primaryFallbackID)
        guard matchesAccount else { return 0 }
        return tx.isIncome ? tx.amount : -tx.amount
    }
}
