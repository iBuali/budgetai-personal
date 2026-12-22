import SwiftUI
import SwiftData

enum InsightRoute: Hashable {
    case timeMachine
    case wishlist
    case alerts
    case buyNow(amount: Double, name: String)
    case savingGoal
    case bills
}

/// Completely rebuilt FALAK Insights & Financial Intelligence hub.
/// Displays exactly three clean, focused main cards:
/// 1. Time Machine (contains Forecast, Graph, Events, FALAK Insight, Buy Now?, Saving Goal)
/// 2. Wishlist Intelligence
/// 3. Insights & Alerts
struct InsightsView: View {
    @Environment(AppState.self) private var appState
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.timeMachineAccountIDs) private var timeMachineAccountIDsRaw = ""
    @AppStorage(Keys.timeMachineExcludedAccounts) private var excludedAccountsRaw = ""

    private struct SummaryBadges: Equatable {
        var timeMachineBadge: String = "Waiting for more data"
        var timeMachineSeverity: SimulationStatus = .caution
        var wishlistBadge: String = "Add items"
        var wishlistSeverity: SimulationStatus = .safe
        var alertsBadge: String = "All clear"
        var alertsUnreadCount: Int = 0
        var alertsHasCritical: Bool = false
    }

    @State private var path = NavigationPath()
    @State private var badges = SummaryBadges()

    private let wishlistStore = WishlistStore.shared
    private let alertStateStore = FinancialAlertStateStore.shared

    private var summaryKey: Int {
        var hasher = Hasher()
        hasher.combine(transactions.count)
        hasher.combine(accounts.count)
        hasher.combine(budgets.count)
        hasher.combine(goals.count)
        hasher.combine(bills.count)
        hasher.combine(wishlistStore.items.count)
        hasher.combine(alertStateStore.readIDs.count)
        hasher.combine(alertStateStore.dismissedIDs.count)
        hasher.combine(currency)
        hasher.combine(timeMachineAccountIDsRaw)
        hasher.combine(excludedAccountsRaw)
        hasher.combine(appState.dataVersion)
        return hasher.finalize()
    }

    private func recomputeSummaryBadges() {
        let fullFinance = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let selectedAssets: [Account] = {
            let excluded = AppSettings.timeMachineExcludedIDs(from: excludedAccountsRaw)
            if UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts) != nil {
                return accounts.filter { !excluded.contains($0.id) }
            }
            return FinancialProjectionEngine.resolveTimeMachineAccounts(from: accounts)
        }()
        let scopedFinance = !selectedAssets.isEmpty
            ? FinancialProjectionEngine.scopedFinance(for: selectedAssets, transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
            : fullFinance
        let visaTxs = !selectedAssets.isEmpty
            ? FinancialProjectionEngine.scopedVisaTransactions(for: selectedAssets, transactions: transactions, accounts: accounts)
            : []
        let previewProjection = FinancialProjectionEngine.project(
            finance: scopedFinance,
            period: .oneMonth,
            currency: currency,
            visaTransactions: visaTxs,
            excludedReviewIDs: SharedExpenseAdjustmentStore.shared.monitoredReviewTransactionIDs,
            aiSeasonalEvents: InsightsAIService.cachedWeeklySeasonalPredictions()
        )
        let activeAlerts = FinancialAlertsEngine.generate(
            finance: fullFinance,
            projection: previewProjection,
            wishlistItems: wishlistStore.items,
            currency: currency
        ).filter { !alertStateStore.isDismissed($0.id) }
        let unreadAlertsCount = activeAlerts.filter { !alertStateStore.isRead($0.id) }.count

        let expectedEnd = previewProjection.hasVariableBand
            ? (previewProjection.projectedPoints.last?.expectedWithVariable ?? previewProjection.projectedEndBalance)
            : previewProjection.projectedEndBalance
        let hasReadyHistory = previewProjection.hasSufficientData && previewProjection.historyDaysCount >= 90

        var safeCount = 0
        var cautionCount = 0
        var riskyCount = 0
        for item in wishlistStore.items {
            let verdict = FinancialProjectionEngine.evaluateBuyNowQuick(
                amount: item.currentPrice,
                projection: previewProjection,
                currency: currency
            )
            switch verdict.status {
            case .safe: safeCount += 1
            case .caution: cautionCount += 1
            case .risk: riskyCount += 1
            }
        }
        let wishlistParts: [String] = [
            safeCount > 0 ? "\(safeCount) safe" : nil,
            cautionCount > 0 ? "\(cautionCount) caution" : nil,
            riskyCount > 0 ? "\(riskyCount) not suitable" : nil
        ].compactMap { $0 }
        let wishlistBadgeText = wishlistStore.items.isEmpty ? "Add items" : wishlistParts.joined(separator: " · ")
        let wishlistBadgeSeverity: SimulationStatus = {
            if wishlistStore.items.isEmpty { return .safe }
            if safeCount > 0 && riskyCount == 0 { return .safe }
            if riskyCount > 0 && safeCount == 0 { return .risk }
            if cautionCount > 0 { return .caution }
            return .safe
        }()

        badges = SummaryBadges(
            timeMachineBadge: hasReadyHistory
                ? "Expected: \(Money.format(expectedEnd, currency))"
                : "Waiting for more data",
            timeMachineSeverity: hasReadyHistory
                ? (expectedEnd < 0 ? .risk : (previewProjection.payCycleStatus == .tight ? .caution : .safe))
                : .caution,
            wishlistBadge: wishlistBadgeText,
            wishlistSeverity: wishlistBadgeSeverity,
            alertsBadge: unreadAlertsCount > 0
                ? "\(unreadAlertsCount) unread"
                : (activeAlerts.isEmpty ? "All clear" : "\(activeAlerts.count) active"),
            alertsUnreadCount: unreadAlertsCount,
            alertsHasCritical: activeAlerts.first?.priority == .critical
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    Text("Forecast your balance, track purchases, and act on alerts.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)

                    // Card 1 — FALAK Time Machine
                    NavigationLink(value: InsightRoute.timeMachine) {
                        mainCard(
                            title: "FALAK Time Machine",
                            subtitle: "Balance forecast & what-if simulations.",
                            symbol: "clock.arrow.2.circlepath",
                            colors: [Color(hex: 0x1E3FAE), Color(hex: 0x6D4AE0)],
                            badgeText: badges.timeMachineBadge,
                            badgeColor: badges.timeMachineSeverity.color
                        )
                    }
                    .buttonStyle(PressableStyle())

                    // Card 2 — Wishlist Intelligence
                    NavigationLink(value: InsightRoute.wishlist) {
                        mainCard(
                            title: "Wishlist Intelligence",
                            subtitle: "Track prices & best time to buy.",
                            symbol: "heart.text.square.fill",
                            colors: [Color(hex: 0x0EA5A4), Color(hex: 0x22A565)],
                            badgeText: badges.wishlistBadge,
                            badgeColor: wishlistStore.items.isEmpty ? Theme.cobalt : badges.wishlistSeverity.color
                        )
                    }
                    .buttonStyle(PressableStyle())

                    // Card 3 — Insights & Alerts
                    NavigationLink(value: InsightRoute.alerts) {
                        mainCard(
                            title: "Insights & Alerts",
                            subtitle: "Risks, budgets, bills & smart reminders.",
                            symbol: "bell.badge.waveform.fill",
                            colors: [Color(hex: 0xF08A24), Color(hex: 0xEC4899)],
                            badgeText: badges.alertsBadge,
                            badgeColor: badges.alertsHasCritical ? Theme.negative : (badges.alertsUnreadCount > 0 ? Theme.warning : Theme.positive)
                        )
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .canvasBackground()
            .navigationTitle("Insights")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: summaryKey) {
                recomputeSummaryBadges()
            }
            .onAppear {
                if let route = appState.requestedInsightRoute {
                    appState.requestedInsightRoute = nil
                    path = NavigationPath()
                    path.append(route)
                }
            }
            .onChange(of: appState.requestedInsightRoute) { _, route in
                guard let route else { return }
                appState.requestedInsightRoute = nil
                path = NavigationPath()
                path.append(route)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    DrawerMenuToolbarButtons()
                }
            }
            .navigationDestination(for: InsightRoute.self) { route in
                switch route {
                case .timeMachine:
                    TimeMachineDashboardView(onNavigate: { path.append($0) })
                case .wishlist:
                    WishlistDashboardView(onSimulateBuyNow: { amount, name in
                        path.append(InsightRoute.buyNow(amount: amount, name: name))
                    })
                case .alerts:
                    InsightsAlertsCenterView(onAction: handleAlertAction)
                case .buyNow(let amount, let name):
                    BuyNowSimulationView(initialAmount: amount, initialName: name)
                case .savingGoal:
                    SavingGoalSimulationView()
                case .bills:
                    BillsView()
                }
            }
        }
    }

    private func handleAlertAction(_ action: FinancialAlertAction) {
        switch action {
        case .openTimeMachine:
            path.append(InsightRoute.timeMachine)
        case .openBuyNow(let amount, let name):
            path.append(InsightRoute.buyNow(amount: amount, name: name))
        case .openWishlist:
            path.append(InsightRoute.wishlist)
        case .openBills:
            path.append(InsightRoute.bills)
        case .openBudgets:
            appState.tab = .budgets
        case .openTransactions:
            appState.tab = .transactions
        case .openAccounts:
            appState.tab = .accounts
        }
    }

    private func mainCard(
        title: String,
        subtitle: String,
        symbol: String,
        colors: [Color],
        badgeText: String,
        badgeColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(
                        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .shadow(color: (colors.first ?? Theme.cobalt).opacity(0.28), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.65))
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(badgeColor)
                        .frame(width: 6, height: 6)
                    Text(badgeText)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(badgeColor.opacity(0.14), in: Capsule())
                .foregroundStyle(badgeColor)

                Spacer()
            }
        }
        .card(padding: 16)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke((colors.first ?? Theme.cobalt).opacity(0.20), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension SimulationStatus {
    var color: Color {
        switch self {
        case .safe: return Theme.positive
        case .caution: return Theme.warning
        case .risk: return Theme.negative
        }
    }

    var symbol: String {
        switch self {
        case .safe: return "checkmark.seal.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .risk: return "xmark.octagon.fill"
        }
    }
}
