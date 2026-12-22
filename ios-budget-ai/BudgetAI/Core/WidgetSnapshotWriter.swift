import Foundation
import WidgetKit

// MARK: - Writes FALAK's live financial snapshot to the shared App Group for WidgetKit.

@MainActor
enum WidgetSnapshotWriter {
    static func write(
        fullFinance f: Finance,
        projection p: FinancialProjectionResult,
        alerts: [FinancialAlert],
        unreadAlertCount: Int,
        wishlistItems: [WishlistItem],
        currency: String
    ) {
        let now = Date()
        let cal = Calendar.current

        let cycleStatus: FALAKWidgetStatus = {
            switch p.payCycleStatus {
            case .onTrack: return .safe
            case .tight: return .caution
            case .short: return .risk
            }
        }()

        let expectedEnd = p.hasVariableBand
            ? (p.projectedPoints.last?.expectedWithVariable ?? p.projectedEndBalance)
            : p.projectedEndBalance

        // Downsample timeline so the widget chart renders fast and smoothly using real wavy Expected Balance
        let sampledPoints: [FALAKWidgetPoint] = {
            let actual = p.actualPoints
            let projected = p.projectedPoints
            let maxActual = 12
            let maxProjected = 16
            func downsample(_ list: [ProjectionTimelinePoint], maxCount: Int) -> [ProjectionTimelinePoint] {
                guard list.count > maxCount, maxCount > 1 else { return list }
                let step = Double(list.count - 1) / Double(maxCount - 1)
                return (0..<maxCount).map { i in
                    list[min(list.count - 1, Int((Double(i) * step).rounded()))]
                }
            }
            var out: [FALAKWidgetPoint] = []
            var idx = 0
            for pt in downsample(actual, maxCount: maxActual) {
                out.append(FALAKWidgetPoint(id: idx, date: pt.date, balance: pt.balance, isActual: true))
                idx += 1
            }
            for pt in downsample(projected, maxCount: maxProjected) {
                let yVal = p.hasVariableBand ? pt.expectedWithVariable : pt.balance
                out.append(FALAKWidgetPoint(id: idx, date: pt.date, balance: yVal, isActual: false))
                idx += 1
            }
            return out
        }()

        // Top accounts (prioritize bank/savings/cards with non-zero balances)
        let accountsSorted = f.accounts
            .filter(\.includeInNetWorth)
            .sorted { lhs, rhs in
                let la = lhs.kind.isLiability ? lhs.netWorthLiabilityAmount : lhs.balance
                let ra = rhs.kind.isLiability ? rhs.netWorthLiabilityAmount : rhs.balance
                return abs(la) > abs(ra)
            }
            .prefix(4)
            .map { acc in
                let amount = acc.kind.isLiability ? acc.netWorthLiabilityAmount : acc.balance
                let label: String = {
                    switch acc.kind {
                    case .bank: return "Bank"
                    case .cash: return "Cash"
                    case .investment: return "Invest"
                    case .property: return "Property"
                    case .otherAsset: return "Asset"
                    case .creditCard: return "Card"
                    case .loan: return "Loan"
                    }
                }()
                return FALAKWidgetAccount(
                    id: acc.id.uuidString,
                    name: acc.name,
                    kindLabel: label,
                    balance: amount,
                    isLiability: acc.kind.isLiability
                )
            }

        // Upcoming unpaid bills & credit card due dates
        var billsList: [FALAKWidgetBill] = f.bills
            .filter { $0.amount > 0 && !$0.isPaidForCurrentCycle(now: now) }
            .map { bill in
                FALAKWidgetBill(
                    id: "bill-\(bill.id.uuidString)",
                    title: bill.name,
                    amount: bill.amount,
                    dueDate: cal.startOfDay(for: bill.nextDueDate),
                    isCard: false
                )
            }

        for card in f.accounts where card.kind == .creditCard && card.cardUsedBalance > 0.005 {
            let due = card.nextUpcomingDueDate(from: now, calendar: cal)
            billsList.append(FALAKWidgetBill(
                id: "card-\(card.id.uuidString)",
                title: "\(card.name) Due",
                amount: card.cardUsedBalance,
                dueDate: cal.startOfDay(for: due),
                isCard: true
            ))
        }
        billsList.sort { $0.dueDate < $1.dueDate }

        // Budgets sorted by highest usage ratio
        let totalsByCat = f.spendingTotalsByCategory(in: f.thisMonth)
        let budgetRows: [FALAKWidgetBudget] = f.budgets
            .filter { $0.limit > 0 }
            .map { b in
                let spent = Set(b.categories.map(\.rawValue)).reduce(0.0) { $0 + (totalsByCat[$1] ?? 0) }
                return FALAKWidgetBudget(
                    id: b.id.uuidString,
                    name: b.displayName,
                    spent: spent,
                    limit: b.limit
                )
            }
            .sorted { $0.ratio > $1.ratio }

        // Top priority wishlist item evaluated with shared 1-month Buy Now? formula
        let topWishlist: FALAKWidgetWishlistItem? = wishlistItems
            .sorted { lhs, rhs in
                if lhs.priority.sortRank != rhs.priority.sortRank { return lhs.priority.sortRank < rhs.priority.sortRank }
                return lhs.updatedAt > rhs.updatedAt
            }
            .first
            .map { item in
                let verdict = FinancialProjectionEngine.evaluateBuyNowQuick(
                    amount: item.currentPrice,
                    projection: p,
                    currency: currency
                )
                let wStatus: FALAKWidgetStatus = {
                    switch verdict.status {
                    case .safe: return .safe
                    case .caution: return .caution
                    case .risk: return .risk
                    }
                }()
                return FALAKWidgetWishlistItem(
                    id: item.id.uuidString,
                    name: item.name,
                    currentPrice: item.currentPrice,
                    targetPrice: item.targetPrice,
                    priceDropPercent: item.priceReductionPercent,
                    verdictTitle: verdict.badgeTitle,
                    verdictStatus: wStatus
                )
            }

        // Top alert summary
        let topAlert = alerts.first
        let topAlertStatus: FALAKWidgetStatus = {
            guard let topAlert else { return .safe }
            switch topAlert.priority {
            case .critical, .high: return .risk
            case .medium: return .caution
            case .low: return .safe
            }
        }()

        let safe = f.safeToSpend
        let snapshot = FALAKWidgetSnapshot(
            updatedAt: now,
            currency: currency,
            hasData: p.hasSufficientData && p.historyDaysCount >= 90,
            isSynced: true,
            safeToSpendPerDay: safe.daily,
            spentToday: safe.spentToday,
            dailyLimit: safe.dailyLimit,
            remainingToday: safe.remainingToday,
            safeMonthlyTotal: safe.monthly,
            safeDaysLeft: safe.daysLeft,
            startingBalance: p.startingBalance,
            projectedEndBalance: p.projectedEndBalance,
            expectedEndBalance: expectedEnd,
            lowestBalance: p.lowestBalance,
            bandLowEndBalance: p.bandLowEndBalance,
            bandHighEndBalance: p.bandHighEndBalance,
            hasVariableBand: p.hasVariableBand,
            daysUntilPayday: p.daysUntilPayday,
            horizonEnd: p.horizonEnd,
            cycleStatus: cycleStatus,
            cycleStatusTitle: p.payCycleStatus.title,
            projectionPoints: sampledPoints,
            netWorth: f.netWorth,
            totalAssets: f.totalAssets,
            totalLiabilities: f.totalLiabilities,
            topAccounts: Array(accountsSorted),
            upcomingBills: Array(billsList.prefix(4)),
            totalBudgetSpent: f.budgetSpent(in: f.thisMonth),
            totalBudgetLimit: f.totalBudget,
            topBudgets: Array(budgetRows.prefix(4)),
            topWishlistItem: topWishlist,
            alertSummary: FALAKWidgetAlertSummary(
                unreadCount: unreadAlertCount,
                totalCount: alerts.count,
                topTitle: topAlert?.title,
                topMessage: topAlert?.explanation,
                topStatus: topAlertStatus
            )
        )

        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
