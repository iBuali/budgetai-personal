import Foundation

struct ChartPoint: Identifiable {
    var id: Date { date }
    let date: Date
    let value: Double
}

struct SafeToSpend {
    let spendable: Double
    let billsDue: Double
    let essentials: Double
    let savings: Double
    var liabilities: Double = 0
    let daysLeft: Int
    var spentToday: Double = 0

    var monthly: Double { max(0, spendable - billsDue - essentials - savings - liabilities) }
    var daily: Double { daysLeft > 0 ? monthly / Double(daysLeft) : monthly }
    var isShort: Bool { spendable - billsDue - essentials - savings - liabilities < 0 }

    /// Start-of-day pool so today's daily allowance remains stable while you spend throughout the day.
    var startOfDayPool: Double { max(0, monthly + spentToday) }
    /// Full allowance allocated for today before today's spending.
    var dailyLimit: Double { daysLeft > 0 ? (startOfDayPool / Double(daysLeft)) : startOfDayPool }
    /// Amount remaining to spend today (negative when overspent).
    var remainingToday: Double { dailyLimit - spentToday }
    /// Progress toward closing today's ring (0 = nothing spent, 1 = full daily limit spent, >1 = overspent).
    var dailyProgress: Double {
        if dailyLimit <= 0.0005 { return spentToday > 0.0005 ? 1.0 : 0.0 }
        return max(0, spentToday / dailyLimit)
    }
    var isOverToday: Bool { remainingToday < -0.0005 }
}

struct MonthTotal: Identifiable {
    var id: Date { month }
    let month: Date
    let income: Double
    let expenses: Double
}

struct RecurringCandidate: Identifiable {
    var id: String { key }
    let key: String
    let name: String
    let amount: Double
    let lastDate: Date
    let category: SpendCategory
    let occurrences: Int
}

enum ChartRange: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month", year = "Year"
    var id: String { rawValue }
}

/// Pure calculations over the user's data. Pre-indexes approved transactions for fast rendering.
struct Finance {
    let transactions: [MoneyTransaction]
    let approvedTransactions: [MoneyTransaction]
    let spendingTransactions: [MoneyTransaction]
    let ordinaryIncomeTransactions: [MoneyTransaction]
    let accounts: [Account]
    let budgets: [Budget]
    let goals: [SavingsGoal]
    let bills: [Bill]
    let now: Date
    let cal = Calendar.current
    let cycleStartDay: Int
    let thisMonth: DateInterval
    let sharedExpenseOverlay: SharedExpenseOverlay

    init(transactions: [MoneyTransaction], accounts: [Account] = [], budgets: [Budget] = [],
         goals: [SavingsGoal] = [], bills: [Bill] = [], now: Date = .now,
         sharedExpenseOverlay: SharedExpenseOverlay? = nil) {
        let overlay = sharedExpenseOverlay ?? (transactions.isEmpty ? .empty : .current)
        self.sharedExpenseOverlay = overlay
        var approved: [MoneyTransaction] = []
        var spending: [MoneyTransaction] = []
        var income: [MoneyTransaction] = []
        approved.reserveCapacity(transactions.count)
        for tx in transactions where !tx.isPending {
            approved.append(tx)
            if tx.isSpending || overlay.isIncludedAsAdjustedExpense(tx) {
                spending.append(tx)
            }
            if tx.isOrdinaryIncome {
                income.append(tx)
            }
        }
        self.transactions = approved
        self.approvedTransactions = approved
        self.spendingTransactions = spending
        self.ordinaryIncomeTransactions = income
        self.accounts = accounts
        self.budgets = budgets
        self.goals = goals
        self.bills = bills
        self.now = now
        let startDay = Cycle.startDay
        self.cycleStartDay = startDay
        self.thisMonth = Cycle.interval(containing: now, startDay: startDay)
    }

    // MARK: Balances

    var liquidBalance: Double { accounts.filter { $0.kind.isLiquid }.reduce(0) { $0 + $1.balance } }
    var totalAssets: Double { accounts.filter { $0.includeInNetWorth && !$0.kind.isLiability }.reduce(0) { $0 + $1.balance } }
    var totalLiabilities: Double { accounts.filter { $0.includeInNetWorth && $0.kind.isLiability }.reduce(0) { $0 + $1.netWorthLiabilityAmount } }
    var netWorth: Double { totalAssets - totalLiabilities }

    /// Liability amount deducted in Safe to Spend for an account.
    /// - Unpaid loans reserve their monthly installment.
    /// - Paid loans: if paid from an included asset account, `totalAssets` already deducted it (so return 0 to avoid double-deduction);
    ///   if paid without a linked included asset account, deduct the paid installment here so Safe to Spend always reflects it.
    func safeToSpendLiability(for account: Account) -> Double {
        guard account.includeInNetWorth else { return 0 }
        if account.kind == .loan && account.isLoanInstallmentPaidForCurrentCycle(now: now) {
            if let txID = account.lastLoanInstallmentTxID,
               let tx = approvedTransactions.first(where: { $0.id == txID }) {
                let deductedFromIncludedAsset = tx.accountID.map { accID in
                    accounts.contains(where: { $0.id == accID && $0.includeInNetWorth && !$0.kind.isLiability })
                } ?? false
                return deductedFromIncludedAsset ? 0 : tx.amount
            }
            return min(account.balance, max(0, account.loanMonthlyInstallment))
        }
        return account.safeToSpendLiabilityAmount(now: now)
    }

    var safeToSpendLiabilities: Double {
        accounts.reduce(0) { $0 + safeToSpendLiability(for: $1) }
    }

    // MARK: Periods

    /// Budget cycle containing `date` (custom start day aware).
    func monthInterval(_ date: Date) -> DateInterval {
        Cycle.interval(containing: date, startDay: cycleStartDay)
    }

    var lastMonth: DateInterval {
        monthInterval(cal.date(byAdding: .month, value: -1, to: now) ?? now)
    }

    func rangeInterval(_ range: ChartRange) -> DateInterval {
        let today = cal.startOfDay(for: now)
        let endOfToday = cal.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86_400)
        switch range {
        case .week:
            let start = cal.date(byAdding: .day, value: -6, to: today) ?? today
            return DateInterval(start: start, end: endOfToday)
        case .month:
            return thisMonth
        case .year:
            let firstMonth = cal.date(byAdding: .month, value: -11, to: now) ?? now
            let start = monthInterval(firstMonth).start
            let end = max(thisMonth.end, endOfToday)
            return DateInterval(start: start, end: end)
        }
    }

    func rangeSubtitle(_ range: ChartRange) -> String {
        switch range {
        case .week: "Last 7 days"
        case .month: Cycle.label(thisMonth)
        case .year: "Last 12 months"
        }
    }

    func transactions(in interval: DateInterval) -> [MoneyTransaction] {
        approvedTransactions.filter { $0.date >= interval.start && $0.date < interval.end }
    }

    func income(in interval: DateInterval) -> Double {
        ordinaryIncomeTransactions.reduce(0) {
            ($1.date >= interval.start && $1.date < interval.end) ? $0 + sharedExpenseOverlay.effectiveIncomeAmount(for: $1) : $0
        }
    }

    func expenses(in interval: DateInterval) -> Double {
        spendingTransactions.reduce(0) {
            ($1.date >= interval.start && $1.date < interval.end) ? $0 + sharedExpenseOverlay.effectiveSpendingAmount(for: $1) : $0
        }
    }

    func spent(_ category: SpendCategory, in interval: DateInterval) -> Double {
        spendingTransactions.reduce(0) {
            ($1.date >= interval.start && $1.date < interval.end && sharedExpenseOverlay.effectiveCategoryRaw(for: $1) == category.rawValue)
                ? $0 + sharedExpenseOverlay.effectiveSpendingAmount(for: $1) : $0
        }
    }

    func spent(for budget: Budget, in interval: DateInterval) -> Double {
        let keys = Set(budget.categories.map(\.rawValue))
        return spendingTransactions.reduce(0) {
            ($1.date >= interval.start && $1.date < interval.end && keys.contains(sharedExpenseOverlay.effectiveCategoryRaw(for: $1)))
                ? $0 + sharedExpenseOverlay.effectiveSpendingAmount(for: $1) : $0
        }
    }

    func spendingTotalsByCategory(in interval: DateInterval) -> [String: Double] {
        var totals: [String: Double] = [:]
        for tx in spendingTransactions where tx.date >= interval.start && tx.date < interval.end {
            totals[sharedExpenseOverlay.effectiveCategoryRaw(for: tx), default: 0] += sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
        }
        return totals
    }

    var monthIncome: Double { income(in: thisMonth) }
    var monthExpenses: Double { expenses(in: thisMonth) }
    var monthNet: Double { monthIncome - monthExpenses }

    var daysLeftInMonth: Int {
        let today = cal.startOfDay(for: now)
        let days = cal.dateComponents([.day], from: today, to: thisMonth.end).day ?? 1
        return max(1, days)
    }

    var daysElapsed: Int {
        max(1, (cal.dateComponents([.day], from: thisMonth.start, to: now).day ?? 0) + 1)
    }

    // MARK: Budgets

    var totalBudget: Double { budgets.reduce(0) { $0 + $1.limit } }

    func budgetSpent(in interval: DateInterval) -> Double {
        let keys = Set(budgets.flatMap(\.categories).map(\.rawValue))
        return spendingTransactions.reduce(0) {
            ($1.date >= interval.start && $1.date < interval.end && keys.contains(sharedExpenseOverlay.effectiveCategoryRaw(for: $1)))
                ? $0 + sharedExpenseOverlay.effectiveSpendingAmount(for: $1) : $0
        }
    }

    var budgetLeft: Double { totalBudget - budgetSpent(in: thisMonth) }
    var budgetUsed: Double { totalBudget > 0 ? budgetSpent(in: thisMonth) / totalBudget : 0 }

    // MARK: Bills

    var upcomingBills: [Bill] {
        bills.filter { !$0.isPaidForCurrentCycle(now: now) }.sorted { $0.nextDueDate < $1.nextDueDate }
    }

    /// Unpaid bills falling inside (or overdue before the end of) the current pay cycle only.
    var upcomingBillsInCycle: [Bill] {
        upcomingBills.filter { $0.nextDueDate < thisMonth.end }
    }

    var billsDueRestOfMonth: Double {
        bills.filter { !$0.isPaidForCurrentCycle(now: now) && $0.nextDueDate < thisMonth.end }.reduce(0) { $0 + $1.amount }
    }

    var subscriptionsMonthly: Double { bills.filter(\.isSubscription).reduce(0) { $0 + $1.monthlyCost } }
    var billsMonthly: Double { bills.reduce(0) { $0 + $1.monthlyCost } }

    // MARK: Safe to spend

    var essentialsRemaining: Double {
        let essentialBudgets = budgets.filter { $0.categories.contains(where: \.isEssential) }
        guard !essentialBudgets.isEmpty else { return 0 }
        let totals = spendingTotalsByCategory(in: thisMonth)
        return essentialBudgets.reduce(0) { total, b in
            let budgetSpent = b.categories.reduce(0) { $0 + (totals[$1.rawValue] ?? 0) }
            return total + max(0, b.limit - budgetSpent)
        }
    }

    var savingsRemaining: Double {
        var linkedAllTimeByGoal: [UUID: Double] = [:]
        var linkedCycleByGoal: [UUID: Double] = [:]
        for tx in transactions where !tx.isPending {
            guard let gid = tx.goalID, tx.amount > 0 else { continue }
            linkedAllTimeByGoal[gid, default: 0] += tx.amount
            if thisMonth.contains(tx.date) {
                linkedCycleByGoal[gid, default: 0] += tx.amount
            }
        }
        return goals.reduce(0) { total, g in
            let effectiveSaved = max(g.saved, linkedAllTimeByGoal[g.id] ?? 0)
            if g.target > 0 && effectiveSaved >= g.target {
                return total
            }
            let paidThisCycle = max(g.contributedThisMonth(now: now), linkedCycleByGoal[g.id] ?? 0)
            let remaining = max(0, g.monthlyCommitment - paidThisCycle)
            return total + remaining
        }
    }

    /// Today's discretionary spending only (excludes bills, savings goal contributions,
    /// loan/liability payments, and spending covered within essential budgets).
    /// Any amount spent today that *exceeds* an essential budget's remaining limit is included.
    var spentToday: Double {
        let essentialBudgets = budgets.filter { $0.categories.contains(where: \.isEssential) }
        let liabilityAccountIDs = Set(accounts.filter { $0.kind.isLiability }.map(\.id))

        var budgetIDByCategory: [String: UUID] = [:]
        for b in essentialBudgets {
            for cat in b.categories where budgetIDByCategory[cat.rawValue] == nil {
                budgetIDByCategory[cat.rawValue] = b.id
            }
        }

        var discretionaryToday: Double = 0
        var todayByEssentialBudget: [UUID: Double] = [:]
        var todayAllByCategory: [String: Double] = [:]

        for tx in spendingTransactions where cal.isDate(tx.date, inSameDayAs: now) {
            let amt = sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
            guard amt > 0 else { continue }
            let catKey = sharedExpenseOverlay.effectiveCategoryRaw(for: tx)
            todayAllByCategory[catKey, default: 0] += amt

            // Exclude committed/reserved categories already subtracted from Safe to Spend
            if tx.billID != nil || tx.source == .bill { continue }
            if tx.goalID != nil { continue }
            if let toID = tx.toAccountID, liabilityAccountIDs.contains(toID) { continue }
            if tx.category == .visaTransfer || tx.category == .internalTransfer { continue }

            if let budgetID = budgetIDByCategory[catKey] {
                todayByEssentialBudget[budgetID, default: 0] += amt
            } else {
                discretionaryToday += amt
            }
        }

        if !essentialBudgets.isEmpty {
            let cycleTotals = spendingTotalsByCategory(in: thisMonth)
            for b in essentialBudgets {
                let todaySpendableInBudget = todayByEssentialBudget[b.id] ?? 0
                guard todaySpendableInBudget > 0 else { continue }
                let cycleSpent = b.categories.reduce(0) { $0 + (cycleTotals[$1.rawValue] ?? 0) }
                let todayAllInBudget = b.categories.reduce(0) { $0 + (todayAllByCategory[$1.rawValue] ?? 0) }
                let spentBeforeToday = max(0, cycleSpent - todayAllInBudget)
                let remainingBeforeToday = max(0, b.limit - spentBeforeToday)
                discretionaryToday += max(0, todaySpendableInBudget - remainingBeforeToday)
            }
        }

        return discretionaryToday
    }

    var safeToSpend: SafeToSpend {
        SafeToSpend(
            spendable: totalAssets,
            billsDue: billsDueRestOfMonth,
            essentials: essentialsRemaining,
            savings: savingsRemaining,
            liabilities: safeToSpendLiabilities,
            daysLeft: daysLeftInMonth,
            spentToday: spentToday
        )
    }

    // MARK: Forecast

    var avgDailyDiscretionary: Double {
        let spend = spendingTransactions.reduce(0) {
            ($1.date >= thisMonth.start && $1.date < thisMonth.end && $1.source != .bill) ? $0 + sharedExpenseOverlay.effectiveSpendingAmount(for: $1) : $0
        }
        return spend / Double(daysElapsed)
    }

    var projectedRemainingSpend: Double { avgDailyDiscretionary * Double(max(0, daysLeftInMonth - 1)) }
    var forecastEndOfMonth: Double { liquidBalance - billsDueRestOfMonth - projectedRemainingSpend }
    var projectedSavings: Double { monthIncome - monthExpenses - billsDueRestOfMonth - projectedRemainingSpend }

    /// Liquid balance per day this month, plus a dashed projection to month end.
    func balanceSeries() -> (actual: [ChartPoint], projected: [ChartPoint]) {
        let liquidIDs = Set(accounts.filter { $0.kind.isLiquid }.map(\.id))
        func liquidEffect(_ tx: MoneyTransaction) -> Double {
            if tx.smsTransactionType == .unknown { return 0 }
            if tx.smsTransactionType == .internalTransfer && tx.toAccountID == nil && tx.category != .visaTransfer { return 0 }
            var effect = 0.0
            if let id = tx.accountID { if liquidIDs.contains(id) { effect += tx.signedAmount } } else if !tx.isTransfer { effect += tx.signedAmount }
            if let to = tx.toAccountID, liquidIDs.contains(to) { effect += tx.amount }
            return effect
        }
        let today = cal.startOfDay(for: now)
        var days: [Date] = []
        var day = thisMonth.start
        while day <= today {
            days.append(day)
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        // Group transaction effects by start-of-day in a single pass, then accumulate suffix totals.
        var effectByDay: [Date: Double] = [:]
        if let firstNext = days.first.flatMap({ cal.date(byAdding: .day, value: 1, to: $0) }) {
            for tx in approvedTransactions where tx.date >= firstNext && tx.date <= now {
                let dStart = cal.startOfDay(for: tx.date)
                effectByDay[dStart, default: 0] += liquidEffect(tx)
            }
        }
        var actual = Array(repeating: ChartPoint(date: today, value: liquidBalance), count: days.count)
        var runningAfter = 0.0
        for idx in stride(from: days.count - 1, through: 0, by: -1) {
            let d = days[idx]
            actual[idx] = ChartPoint(date: d, value: liquidBalance - runningAfter)
            runningAfter += effectByDay[d, default: 0]
        }

        var projected: [ChartPoint] = []
        if let last = actual.last {
            projected.append(last)
            let remainingDays = max(0, daysLeftInMonth - 1)
            let billsByDay = Dictionary(grouping: bills.filter { $0.nextDueDate < thisMonth.end }) {
                cal.startOfDay(for: $0.nextDueDate)
            }
            var running = last.value
            for i in stride(from: 1, through: remainingDays, by: 1) {
                guard let d = cal.date(byAdding: .day, value: i, to: today) else { continue }
                running -= avgDailyDiscretionary
                let dStart = cal.startOfDay(for: d)
                running -= (billsByDay[dStart] ?? []).reduce(0) { $0 + $1.amount }
                projected.append(ChartPoint(date: d, value: running))
            }
            // Overdue bills land on the last day.
            let overdue = bills.filter { $0.nextDueDate < today }.reduce(0) { $0 + $1.amount }
            if overdue > 0, let lastP = projected.popLast() {
                projected.append(ChartPoint(date: lastP.date, value: lastP.value - overdue))
            }
        }
        return (actual, projected)
    }

    // MARK: Charts

    func spendingSeries(_ range: ChartRange) -> [ChartPoint] {
        let today = cal.startOfDay(for: now)
        switch range {
        case .week:
            guard let start = cal.date(byAdding: .day, value: -6, to: today),
                  let end = cal.date(byAdding: .day, value: 1, to: today) else { return [] }
            var byDay: [Date: Double] = [:]
            for tx in spendingTransactions where tx.date >= start && tx.date < end {
                byDay[cal.startOfDay(for: tx.date), default: 0] += sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
            }
            return (0..<7).reversed().compactMap { offset in
                guard let d = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
                return ChartPoint(date: d, value: byDay[d, default: 0])
            }
        case .month:
            guard let end = cal.date(byAdding: .day, value: 1, to: today) else { return [] }
            var byDay: [Date: Double] = [:]
            for tx in spendingTransactions where tx.date >= thisMonth.start && tx.date < end {
                byDay[cal.startOfDay(for: tx.date), default: 0] += sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
            }
            var points: [ChartPoint] = []
            var d = thisMonth.start
            while d <= today {
                guard let e = cal.date(byAdding: .day, value: 1, to: d) else { break }
                points.append(ChartPoint(date: d, value: byDay[d, default: 0]))
                d = e
            }
            return points
        case .year:
            let intervals: [DateInterval] = (0..<12).reversed().compactMap { offset in
                guard let m = cal.date(byAdding: .month, value: -offset, to: now) else { return nil }
                return monthInterval(m)
            }
            guard let minStart = intervals.first?.start, let maxEnd = intervals.last?.end else { return [] }
            var bucketTotals = Array(repeating: 0.0, count: intervals.count)
            for tx in spendingTransactions where tx.date >= minStart && tx.date < maxEnd {
                for idx in intervals.indices where tx.date >= intervals[idx].start && tx.date < intervals[idx].end {
                    bucketTotals[idx] += sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
                    break
                }
            }
            return intervals.indices.map { idx in
                ChartPoint(date: intervals[idx].start, value: bucketTotals[idx])
            }
        }
    }

    func spendingTotal(_ range: ChartRange) -> Double {
        spendingSeries(range).reduce(0) { $0 + $1.value }
    }

    func spent(_ range: ChartRange) -> Double {
        expenses(in: rangeInterval(range))
    }

    func categoryBreakdown(in interval: DateInterval) -> [(category: SpendCategory, amount: Double)] {
        var totals: [SpendCategory: Double] = [:]
        for tx in spendingTransactions where tx.date >= interval.start && tx.date < interval.end {
            let cat = SpendCategory.resolve(sharedExpenseOverlay.effectiveCategoryRaw(for: tx))
            totals[cat, default: 0] += sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
        }
        return totals.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
    }

    func categoryBreakdown(_ range: ChartRange) -> [(category: SpendCategory, amount: Double)] {
        categoryBreakdown(in: rangeInterval(range))
    }

    func monthlyTotals(months: Int = 6) -> [MonthTotal] {
        let intervals: [DateInterval] = (0..<months).reversed().compactMap { offset in
            guard let m = cal.date(byAdding: .month, value: -offset, to: now) else { return nil }
            return monthInterval(m)
        }
        guard let minStart = intervals.first?.start, let maxEnd = intervals.last?.end else { return [] }
        var incomes = Array(repeating: 0.0, count: intervals.count)
        var expenses = Array(repeating: 0.0, count: intervals.count)
        for tx in ordinaryIncomeTransactions where tx.date >= minStart && tx.date < maxEnd {
            for idx in intervals.indices where tx.date >= intervals[idx].start && tx.date < intervals[idx].end {
                incomes[idx] += sharedExpenseOverlay.effectiveIncomeAmount(for: tx)
                break
            }
        }
        for tx in spendingTransactions where tx.date >= minStart && tx.date < maxEnd {
            for idx in intervals.indices where tx.date >= intervals[idx].start && tx.date < intervals[idx].end {
                expenses[idx] += sharedExpenseOverlay.effectiveSpendingAmount(for: tx)
                break
            }
        }
        return intervals.indices.map { idx in
            MonthTotal(month: intervals[idx].start, income: incomes[idx], expenses: expenses[idx])
        }
    }

    // MARK: Recurring detection

    static func merchantKey(_ name: String) -> String {
        let lowered = name.lowercased()
        let letters = lowered.unicodeScalars.map { CharacterSet.letters.contains($0) || $0 == " " ? Character($0) : " " }
        let words = String(letters).split(separator: " ").prefix(2)
        return words.joined(separator: " ")
    }

    func recurringCandidates() -> [RecurringCandidate] {
        guard let start = cal.date(byAdding: .day, value: -150, to: now) else { return [] }
        let recent = spendingTransactions.filter { $0.date >= start && $0.source != .bill }
        let groups = Dictionary(grouping: recent) { Finance.merchantKey($0.merchant) }
        let billKeys = Set(bills.map { Finance.merchantKey($0.name) })
        var results: [RecurringCandidate] = []
        for (key, txs) in groups where !key.isEmpty && txs.count >= 2 && !billKeys.contains(key) {
            let sorted = txs.sorted { $0.date < $1.date }
            let months = Set(sorted.map { DateKeys.month($0.date) })
            guard months.count >= 2, months.count >= sorted.count - 1 else { continue }
            let amounts = sorted.map(\.amount)
            let avg = amounts.reduce(0, +) / Double(amounts.count)
            guard avg > 0, amounts.allSatisfy({ abs($0 - avg) / avg < 0.15 }) else { continue }
            var gaps: [Int] = []
            for i in 1..<sorted.count {
                gaps.append(cal.dateComponents([.day], from: sorted[i - 1].date, to: sorted[i].date).day ?? 0)
            }
            guard gaps.allSatisfy({ (24...38).contains($0) }) else { continue }
            if let last = sorted.last {
                results.append(RecurringCandidate(key: key, name: last.merchant, amount: avg, lastDate: last.date,
                                                  category: last.category, occurrences: sorted.count))
            }
        }
        return results.sorted { $0.amount > $1.amount }
    }
}
