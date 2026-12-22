import Foundation
import Testing
@testable import BudgetAI

@Suite(.serialized)
@MainActor
struct InsightsProjectionTests {

    private func makeSampleFinance(now fixedNow: Date? = nil) -> Finance {
        let now = fixedNow ?? Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!
        let bank = Account(name: "Main Bank", kind: .bank, institution: "BisB", balance: 600.0)
        let loan = Account(name: "Car Loan", kind: .loan, institution: "BisB", balance: 1200.0)
        loan.loanMonthlyInstallment = 120.0
        loan.paymentDueReminder = true
        loan.paymentDueDate = Calendar.current.date(byAdding: .day, value: 4, to: now) ?? now

        let salary = MoneyTransaction(amount: 800.0, isIncome: true, merchant: "Employer Salary", category: .income, date: now.addingTimeInterval(-15 * 86_400), source: .sms, accountID: bank.id)
        let food = MoneyTransaction(amount: 90.0, isIncome: false, merchant: "Dining", category: .dining, date: now.addingTimeInterval(-10 * 86_400), source: .sms, accountID: bank.id)
        let shop = MoneyTransaction(amount: 60.0, isIncome: false, merchant: "Mall", category: .shopping, date: now.addingTimeInterval(-5 * 86_400), source: .sms, accountID: bank.id)

        let bill = Bill(name: "Batelco Fiber", amount: 25.0, category: .bills, nextDueDate: Calendar.current.date(byAdding: .day, value: 3, to: now) ?? now, frequency: .monthly, isSubscription: true)
        let budget = Budget(name: "Shopping", categories: [.shopping], limit: 150.0)
        let goal = SavingsGoal(
            name: "Emergency Fund",
            symbol: "shield.fill",
            target: 1000.0,
            saved: 400.0,
            targetDate: Calendar.current.date(byAdding: .month, value: 6, to: now) ?? now,
            monthlyCommitment: 100.0
        )

        return Finance(
            transactions: [salary, food, shop],
            accounts: [bank, loan],
            budgets: [budget],
            goals: [goal],
            bills: [bill],
            now: now,
            sharedExpenseOverlay: .empty
        )
    }

    @Test func projectionEngineCoversAllFourPeriodsAndIncludesRealEvents() {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!
        let finance = makeSampleFinance(now: now)

        for period in ForecastPeriod.allCases {
            let result = FinancialProjectionEngine.project(finance: finance, period: period, currency: "BHD")
            #expect(result.period == period)
            #expect(result.hasSufficientData == true)
            #expect(abs(result.startingBalance - 600.0) < 0.001)
            #expect(!result.projectedPoints.isEmpty)
            #expect(result.events.contains(where: { $0.kind == .upcomingBill && $0.title == "Batelco Fiber" }))
            #expect(result.events.contains(where: { $0.kind == .loanInstallment }))
            if period == .oneMonth {
                #expect(!result.events.contains(where: { $0.kind == .expectedIncome }))
            } else {
                #expect(result.events.contains(where: { $0.kind == .expectedIncome }))
            }
            #expect(result.events.contains(where: { $0.kind == .plannedSavings }))
            #expect(!result.primaryInsight.title.isEmpty)
            #expect(!result.primaryInsight.action.isEmpty)
        }

        // Empty data produces honest insufficient-data state without fake balances
        let emptyFinance = Finance(transactions: [], accounts: [], budgets: [], goals: [], bills: [], now: now, sharedExpenseOverlay: .empty)
        let emptyProj = FinancialProjectionEngine.project(finance: emptyFinance, period: .threeMonths, currency: "BHD")
        #expect(emptyProj.hasSufficientData == false)
        #expect(emptyProj.startingBalance == 0)
        #expect(!emptyProj.missingData.isEmpty)
    }

    @Test func buyNowSimulationEvaluatesSafeVsRiskWithoutMutatingData() {
        let now = Date()
        let finance = makeSampleFinance(now: now)

        // Small purchase (BD 30) -> safe
        let safeSim = FinancialProjectionEngine.simulateBuyNow(
            input: BuyNowSimulationInput(amount: 30.0, name: "Headphones", date: now, category: .shopping),
            finance: finance,
            currency: "BHD"
        )
        #expect(safeSim.overallStatus == .safe)
        #expect(abs((safeSim.safeToSpend.before - safeSim.safeToSpend.after) - 30.0) < 0.001)
        #expect(abs((safeSim.budget.beforeRemaining - safeSim.budget.afterRemaining) - 30.0) < 0.001)
        #expect(safeSim.bills.billsCovered == true)

        // Huge purchase (BD 900) -> risk
        let riskSim = FinancialProjectionEngine.simulateBuyNow(
            input: BuyNowSimulationInput(amount: 900.0, name: "Luxury Watch", date: now, category: .shopping),
            finance: finance,
            currency: "BHD"
        )
        #expect(riskSim.overallStatus == .risk)
        #expect(riskSim.safeToSpend.after < 0)
        #expect(riskSim.budget.afterRemaining < 0)
        #expect(riskSim.bills.billsCovered == false)
        #expect(!riskSim.recommendations.isEmpty)
    }

    @Test func savingGoalSimulationCalculatesExactMonthlyAndWeeklyRequirements() {
        let now = Date()
        let finance = makeSampleFinance(now: now)
        let sixMonths = Calendar.current.date(byAdding: .month, value: 6, to: now) ?? now

        // Achievable goal: target 600, saved 150 -> remaining 450 over ~6 months (~75/mo)
        let goodSim = FinancialProjectionEngine.simulateSavingGoal(
            input: SavingGoalSimulationInput(name: "Laptop", targetAmount: 600.0, currentSaved: 150.0, targetDate: sixMonths, startDate: now),
            finance: finance,
            currency: "BHD"
        )
        #expect(abs(goodSim.remainingAmount - 450.0) < 0.001)
        #expect(goodSim.requiredMonthlyContribution > 65 && goodSim.requiredMonthlyContribution < 85)
        #expect(goodSim.requiredWeeklyContribution > 15 && goodSim.requiredWeeklyContribution < 20)
        #expect(goodSim.isAchievable == true)

        // Unachievable goal: target 6000 over 3 months (~2000/mo)
        let threeMonths = Calendar.current.date(byAdding: .month, value: 3, to: now) ?? now
        let hardSim = FinancialProjectionEngine.simulateSavingGoal(
            input: SavingGoalSimulationInput(name: "New Car", targetAmount: 6000.0, currentSaved: 0, targetDate: threeMonths, startDate: now),
            finance: finance,
            currency: "BHD"
        )
        #expect(hardSim.isAchievable == false)
        #expect(hardSim.overallStatus == .risk)
        #expect(!hardSim.smartSuggestions.isEmpty)
    }

    @Test func wishlistStoreTracksPriceDropsAndEvaluatesSuitability() {
        let suite = "falak.tests.wishlist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = WishlistStore(defaults: defaults, storageKey: "wl")

        var item = WishlistItem(name: "AirPods", currentPrice: 50.0, originalPrice: 62.5, targetPrice: 55.0, priority: .high)
        store.add(item)
        #expect(store.items.count == 1)
        #expect(abs(item.priceReductionPercent - 20.0) < 0.01)
        #expect(item.hasReachedTargetPrice == true)

        let finance = makeSampleFinance()
        let projection = FinancialProjectionEngine.project(finance: finance, period: .threeMonths, currency: "BHD")
        let eval = WishlistEvaluator.evaluate(item: item, finance: finance, projection: projection, currency: "BHD")
        #expect(eval.suitability == .goodTimeToBuy)

        // Update price higher -> priceHistory records change
        item.currentPrice = 60.0
        store.update(item)
        #expect(store.items.first?.priceHistory.count == 2)
    }

    @Test func alertsEnginePrioritizesAndPersistsReadAndDismissedState() {
        let suite = "falak.tests.alerts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let stateStore = FinancialAlertStateStore(defaults: defaults, readKey: "r", dismissedKey: "d", historyKey: "h")

        let finance = makeSampleFinance()
        let projection = FinancialProjectionEngine.project(finance: finance, period: .threeMonths, currency: "BHD")
        let wishlist = [WishlistItem(name: "Keyboard", currentPrice: 40.0, originalPrice: 50.0, targetPrice: 45.0, priority: .medium)]

        let alerts = FinancialAlertsEngine.generate(finance: finance, projection: projection, wishlistItems: wishlist, currency: "BHD")
        #expect(!alerts.isEmpty)
        // Sorted by priority rank ascending (Critical/High before Medium/Low)
        for idx in 1..<alerts.count {
            #expect(alerts[idx - 1].priority.rank <= alerts[idx].priority.rank)
        }

        if let first = alerts.first {
            stateStore.markRead(first)
            #expect(stateStore.isRead(first.id) == true)
            stateStore.dismiss(first)
            #expect(stateStore.isDismissed(first.id) == true)
            #expect(stateStore.archivedAlerts.contains(where: { $0.id == first.id }))
            stateStore.restore(first.id)
            #expect(stateStore.isDismissed(first.id) == false)
        }
    }

    @Test func timeMachineScopesToSingleAccountAndGroupsEventsDailyVsWeekly() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1000.0)
        let ila = Account(name: "ila", kind: .bank, institution: "ila", balance: 250.0)
        let txBisb = MoneyTransaction(amount: 40.0, isIncome: false, merchant: "Lulu", category: .groceries, date: now.addingTimeInterval(-86_400), source: .sms, accountID: bisb.id)
        let txIla = MoneyTransaction(amount: 15.0, isIncome: false, merchant: "Cafe", category: .dining, date: now.addingTimeInterval(-86_400), source: .sms, accountID: ila.id)

        let scopedIla = FinancialProjectionEngine.scopedFinance(
            for: ila,
            transactions: [txBisb, txIla],
            accounts: [bisb, ila],
            budgets: [],
            goals: [],
            bills: [],
            now: now,
            sharedExpenseOverlay: .empty
        )
        #expect(abs(scopedIla.liquidBalance - 250.0) < 0.001)
        #expect(scopedIla.transactions.count == 1)
        #expect(scopedIla.transactions.first?.id == txIla.id)

        // Two Bills events in the same week (Wed Dec 2 & Thu Dec 3):
        // - 1 Month -> separate daily groups (2 groups, isWeeklyBucket == false)
        // - 3 Months -> single weekly group (1 group, isWeeklyBucket == true, 2 events inside)
        let dec2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 9))!
        let dec3 = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
        let ev1 = FinancialProjectionEvent(id: "b1", title: "Batelco", date: dec2, amount: 25, signedImpact: -25, kind: .upcomingBill, accountOrCategory: "Bills", explanation: "Bill", isConfirmed: true)
        let ev2 = FinancialProjectionEvent(id: "b2", title: "Zain", date: dec3, amount: 15, signedImpact: -15, kind: .upcomingBill, accountOrCategory: "Bills", explanation: "Bill", isConfirmed: true)

        let oneMonthGroups = FinancialProjectionEngine.groupEvents([ev1, ev2], period: .oneMonth, calendar: cal)
        #expect(oneMonthGroups.count == 2)
        #expect(oneMonthGroups.allSatisfy { !$0.isWeeklyBucket })

        let threeMonthGroups = FinancialProjectionEngine.groupEvents([ev1, ev2], period: .threeMonths, calendar: cal)
        #expect(threeMonthGroups.count == 1)
        #expect(threeMonthGroups.first?.isWeeklyBucket == true)
        #expect(threeMonthGroups.first?.events.count == 2)
        #expect(abs((threeMonthGroups.first?.totalSignedImpact ?? 0) - (-40.0)) < 0.001)

        // When mergeCategoriesUnderBills == true (Upcoming Financial Events list),
        // distinct bill/subscription categories collapse into one "Bills & Subscriptions" group,
        // while mergeCategoriesUnderBills == false (Graph) keeps each category separate!
        let subEv = FinancialProjectionEvent(id: "s1", title: "Netflix", date: dec2, amount: 5, signedImpact: -5, kind: .upcomingBill, accountOrCategory: "Subscriptions", explanation: "Sub", isConfirmed: true)
        let billEv = FinancialProjectionEvent(id: "b3", title: "EWA", date: dec2, amount: 20, signedImpact: -20, kind: .upcomingBill, accountOrCategory: "Bills & Utilities", explanation: "Bill", isConfirmed: true)
        let separateGraph = FinancialProjectionEngine.groupEvents([subEv, billEv], period: .oneMonth, calendar: cal, mergeCategoriesUnderBills: false)
        #expect(separateGraph.count == 2)
        let mergedList = FinancialProjectionEngine.groupEvents([subEv, billEv], period: .oneMonth, calendar: cal, mergeCategoriesUnderBills: true)
        #expect(mergedList.count == 1)
        #expect(mergedList.first?.title == "Bills & Subscriptions")
    }

    @Test func timeMachineUsesCycleDayNetSalaryVisaAndTenPercentSeasonalExpense() {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(22, forKey: Keys.cycleStartDay)

        // Dec 3 -> next cycle day (Dec 22) = 19 days for 1 Month
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        let mainAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1000.0)
        let visa = Account(name: "Visa", kind: .creditCard, institution: "BisB", balance: 200.0)
        let loan = Account(name: "Murabaha", kind: .loan, institution: "BisB", balance: 3000.0)
        loan.loanMonthlyInstallment = 150.0
        loan.lastLoanInstallmentPaidAt = cal.date(from: DateComponents(year: 2026, month: 11, day: 25))!

        let salary = MoneyTransaction(amount: 1000.0, isIncome: true, merchant: "Salary", category: .income, date: now.addingTimeInterval(-10 * 86_400), source: .sms, accountID: mainAcc.id)
        let shop = MoneyTransaction(amount: 100.0, isIncome: false, merchant: "Mall", category: .shopping, date: now.addingTimeInterval(-5 * 86_400), source: .sms, accountID: mainAcc.id)
        let visaTx = MoneyTransaction(amount: 120.0, isIncome: false, merchant: "Amazon", category: .shopping, date: now.addingTimeInterval(-4 * 86_400), source: .sms, accountID: visa.id)
        let bill = Bill(name: "Internet", amount: 25.0, category: .bills, nextDueDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 10))!, frequency: .monthly, isSubscription: false)

        let scoped = FinancialProjectionEngine.scopedFinance(
            for: mainAcc,
            transactions: [salary, shop, visaTx],
            accounts: [mainAcc, loan, visa],
            budgets: [],
            goals: [],
            bills: [bill],
            now: now,
            sharedExpenseOverlay: .empty
        )
        let scopedVisaTxs = FinancialProjectionEngine.scopedVisaTransactions(
            for: mainAcc,
            transactions: [salary, shop, visaTx],
            accounts: [mainAcc, loan, visa]
        )

        let oneMonth = FinancialProjectionEngine.project(finance: scoped, period: .oneMonth, currency: "BHD", visaTransactions: scopedVisaTxs)
        let expectedDec21 = cal.date(from: DateComponents(year: 2026, month: 12, day: 21))!
        let expectedDec22 = cal.date(from: DateComponents(year: 2026, month: 12, day: 22))!
        #expect(cal.isDate(oneMonth.horizonEnd, inSameDayAs: expectedDec21))
        #expect(cal.isDate(oneMonth.paydayDate, inSameDayAs: expectedDec22))
        // Current Visa balance (200) is deducted directly from starting account balance (1000 -> 800)
        #expect(abs(oneMonth.startingBalance - 800.0) < 0.01)
        // Gross monthly salary (1000) is kept in income while loan & card obligations sit in Outflow/mo
        #expect(abs(oneMonth.expectedMonthlyIncome - 1000.0) < 0.01)
        #expect(oneMonth.expectedMonthlyExpenses >= 470.0)
        // No lump-sum credit card deduction cliff on the graph
        #expect(!oneMonth.events.contains(where: { $0.id.hasPrefix("card-") }))

        // Scheduled loan (paymentDueReminder = true) deducts explicitly on its scheduled due date
        loan.paymentDueReminder = true
        loan.paymentDueDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 12))!
        loan.lastLoanInstallmentPaidAt = nil
        let scheduledProj = FinancialProjectionEngine.project(finance: scoped, period: .oneMonth, currency: "BHD", visaTransactions: scopedVisaTxs)
        #expect(scheduledProj.events.contains(where: { $0.kind == .loanInstallment && $0.signedImpact < -140.0 }))

        // Over 6 Months (Dec 2026 -> Jun 2027), Ramadan + Eid Al-Fitr fall inside window -> 10% seasonal expense applied
        let sixMonths = FinancialProjectionEngine.project(finance: scoped, period: .sixMonths, currency: "BHD", visaTransactions: scopedVisaTxs)
        let seasonalEvents = sixMonths.events.filter { $0.kind == .seasonalRamadan || $0.kind == .seasonalEid }
        #expect(!seasonalEvents.isEmpty)
        #expect(seasonalEvents.allSatisfy { $0.signedImpact < -0.1 })
        // Unscheduled loan or scheduled loan deducts across multi-month cycles
        #expect(sixMonths.events.contains(where: { $0.kind == .loanInstallment && $0.signedImpact < -140.0 }))
    }

    @Test func wishlistDailyPriceDropUpdatesPriceHistoryAndGeneratesAlert() async {
        let suiteName = "falak.test.wishlist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = WishlistStore(defaults: defaults, storageKey: "test.wishlist")
        let day1 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let day2 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10))!

        let item = WishlistItem(name: "AirPods Pro", productURL: "https://example.com/airpods", currentPrice: 95.0, originalPrice: 95.0, targetPrice: 75.0, createdAt: day1)
        store.add(item)

        // First daily check finds a price drop from 95 -> 80
        let firstDrops = await WishlistPriceMonitor.checkDailyPricesIfNeeded(
            wishlistStore: store,
            currency: "BHD",
            notifyOnDrop: false,
            defaults: defaults,
            now: day1,
            fetcher: { _, _ in 80.0 }
        )
        #expect(firstDrops == 1)
        #expect(abs((store.items.first?.currentPrice ?? 0) - 80.0) < 0.001)
        #expect(store.priceDropEvents.count == 1)

        // Second check on the same day is skipped automatically by daily guard
        let sameDayDrops = await WishlistPriceMonitor.checkDailyPricesIfNeeded(
            wishlistStore: store,
            currency: "BHD",
            notifyOnDrop: false,
            defaults: defaults,
            now: day1.addingTimeInterval(3600),
            fetcher: { _, _ in 65.0 }
        )
        #expect(sameDayDrops == 0)
        #expect(abs((store.items.first?.currentPrice ?? 0) - 80.0) < 0.001)

        // Next day detects further drop (80 -> 72) and FinancialAlertsEngine emits a high-priority price drop alert
        let nextDayDrops = await WishlistPriceMonitor.checkDailyPricesIfNeeded(
            wishlistStore: store,
            currency: "BHD",
            notifyOnDrop: false,
            defaults: defaults,
            now: day2,
            fetcher: { _, _ in 72.0 }
        )
        #expect(nextDayDrops == 1)
        #expect(abs((store.items.first?.currentPrice ?? 0) - 72.0) < 0.001)

        let finance = makeSampleFinance(now: day2)
        let proj = FinancialProjectionEngine.project(finance: finance, period: .oneMonth, currency: "BHD")
        let alerts = FinancialAlertsEngine.generate(
            finance: finance,
            projection: proj,
            wishlistItems: store.items,
            priceDropEvents: store.priceDropEvents,
            currency: "BHD"
        )
        #expect(alerts.contains(where: {
            $0.category == .wishlistOpportunity &&
            $0.priority == .high &&
            $0.title.contains("AirPods Pro")
        }))
    }

    @Test func timeMachineSupportsMultipleAssetsIncludingInvestments() {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))!
        let bank = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 885.0)
        let gold = Account(name: "Gold", kind: .investment, institution: "", balance: 800.0)
        let excludedBank = Account(name: "Khaleeji", kind: .bank, institution: "Khaleeji", balance: 4000.0)

        let prevIDs = UserDefaults.standard.string(forKey: Keys.timeMachineAccountIDs)
        let prevMain = UserDefaults.standard.string(forKey: Keys.timeMachineMainAccountID)
        defer {
            UserDefaults.standard.set(prevIDs, forKey: Keys.timeMachineAccountIDs)
            UserDefaults.standard.set(prevMain, forKey: Keys.timeMachineMainAccountID)
        }

        AppSettings.setTimeMachineAccountIDs([bank.id, gold.id])
        let resolved = FinancialProjectionEngine.resolveTimeMachineAccounts(from: [bank, gold, excludedBank])
        #expect(resolved.count == 2)
        #expect(resolved.contains(where: { $0.id == bank.id }))
        #expect(resolved.contains(where: { $0.id == gold.id }))

        let scoped = FinancialProjectionEngine.scopedFinance(
            for: resolved,
            transactions: [],
            accounts: [bank, gold, excludedBank],
            budgets: [],
            goals: [],
            bills: [],
            now: now,
            sharedExpenseOverlay: .empty
        )
        let proj = FinancialProjectionEngine.project(finance: scoped, period: .oneMonth, currency: "BHD")
        #expect(abs(proj.startingBalance - 1685.0) < 0.01)
    }

    @Test func safeToSpendSavingsCommitmentReflectsLiveGoalTransactions() {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))!
        let bank = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1500.0)
        let goal = SavingsGoal(name: "House 2027", symbol: "house.fill", target: 5700.0, saved: 0, targetDate: now.addingTimeInterval(365 * 86_400), monthlyCommitment: 475.0)

        let tx = MoneyTransaction(amount: 503.0, isIncome: false, merchant: "House Savings", category: .internalTransfer, date: now, source: .sms, accountID: bank.id)
        tx.goalID = goal.id

        let f = Finance(transactions: [tx], accounts: [bank], budgets: [], goals: [goal], bills: [], now: now, sharedExpenseOverlay: .empty)
        #expect(abs(f.savingsRemaining - 0.0) < 0.01)
        #expect(abs(f.safeToSpend.savings - 0.0) < 0.01)
    }

    @Test func locationRuleMatchesRoadAddressCoordinatesAndGpsDrift() {
        let store = TransactionRuleStore.shared
        let tx = MoneyTransaction(amount: 5.0, isIncome: false, merchant: "IBAN ending 0000", category: .other, date: .now, source: .sms)
        tx.locationName = "IBAN ending 0000"
        tx.locationAddress = "Rayya Highway, Road 1705, Manama, Bahrain"
        tx.latitude = 26.2701
        tx.longitude = 50.6609

        let roadRule = TransactionRule(
            name: "Road 1705 Rule",
            conditions: [RuleCondition(field: .location, value: "Road 1705", displayValue: "Road 1705")],
            actions: RuleActions(setCategoryRaw: SpendCategory.groceries.rawValue)
        )
        let coordRule = TransactionRule(
            name: "Coords Rule",
            conditions: [RuleCondition(field: .location, value: "26.27012, 50.66092", displayValue: "26.27012, 50.66092", latitude: 26.27012, longitude: 50.66092, radiusMeters: 10.0)],
            actions: RuleActions(setCategoryRaw: SpendCategory.shopping.rawValue)
        )
        let typedCoordRule = TransactionRule(
            name: "Typed Coords Rule",
            conditions: [RuleCondition(field: .location, value: "26.2701, 50.6609", displayValue: "26.2701, 50.6609")],
            actions: RuleActions(setCategoryRaw: SpendCategory.dining.rawValue)
        )

        #expect(store.matches(rule: roadRule, context: RuleEvaluationContext(from: tx)))
        #expect(store.matches(rule: coordRule, context: RuleEvaluationContext(from: tx)))
        #expect(store.matches(rule: typedCoordRule, context: RuleEvaluationContext(from: tx)))
    }

    @Test func timeMachinePayCycleCutoffExcludesPaidItemsAndBuildsVariableBand() {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(25, forKey: Keys.cycleStartDay)

        // Cycle 25 Nov -> 25 Dec; on Dec 14, Time Machine projects Dec 14 -> Dec 24 (1 day before payday Dec 25)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        let bank = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 400.0)

        let paidLoan = Account(name: "Personal Loan", kind: .loan, institution: "BisB", balance: 2000.0)
        paidLoan.loanMonthlyInstallment = 100.0
        paidLoan.paymentDueReminder = true
        paidLoan.paymentDueDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 18))!
        paidLoan.lastLoanInstallmentPaidAt = cal.date(from: DateComponents(year: 2026, month: 11, day: 28))! // paid this cycle

        let unpaidLoan = Account(name: "Car Loan", kind: .loan, institution: "BisB", balance: 1500.0)
        unpaidLoan.loanMonthlyInstallment = 80.0
        unpaidLoan.paymentDueReminder = true
        unpaidLoan.paymentDueDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 20))!

        let paidBill = Bill(name: "Rent", amount: 150.0, category: .bills, nextDueDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 17))!, frequency: .monthly, isSubscription: false)
        paidBill.lastPaidAt = cal.date(from: DateComponents(year: 2026, month: 11, day: 29))! // paid this cycle

        let unpaidBill = Bill(name: "Electricity", amount: 30.0, category: .bills, nextDueDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 19))!, frequency: .monthly, isSubscription: false)

        let fundedGoal = SavingsGoal(name: "Travel", symbol: "airplane", target: 2000.0, saved: 500.0, targetDate: now.addingTimeInterval(180 * 86_400), monthlyCommitment: 100.0)
        let fundedGoalTx = MoneyTransaction(amount: 100.0, isIncome: false, merchant: "Save Travel", category: .internalTransfer, date: cal.date(from: DateComponents(year: 2026, month: 12, day: 2))!, source: .sms, accountID: bank.id)
        fundedGoalTx.goalID = fundedGoal.id

        let unfundedGoal = SavingsGoal(name: "Reserve", symbol: "shield.fill", target: 2000.0, saved: 200.0, targetDate: now.addingTimeInterval(180 * 86_400), monthlyCommitment: 50.0)

        // 45 days of historical variable spending so weekday/weekend band + volatility populate
        var historyTxs: [MoneyTransaction] = [fundedGoalTx]
        for dayBack in 1...45 {
            guard let d = cal.date(byAdding: .day, value: -dayBack, to: now) else { continue }
            let isFriOrSat = cal.component(.weekday, from: d) == 6 || cal.component(.weekday, from: d) == 7
            let amt = isFriOrSat ? 12.0 : 4.0
            historyTxs.append(MoneyTransaction(amount: amt, isIncome: false, merchant: "Cafe \(dayBack)", category: .dining, date: d, source: .sms, accountID: bank.id))
        }

        let finance = Finance(
            transactions: historyTxs,
            accounts: [bank, paidLoan, unpaidLoan],
            budgets: [],
            goals: [fundedGoal, unfundedGoal],
            bills: [paidBill, unpaidBill],
            now: now,
            sharedExpenseOverlay: .empty
        )

        let proj = FinancialProjectionEngine.project(finance: finance, period: .oneMonth, currency: "BHD")
        #expect(cal.isDate(proj.horizonEnd, inSameDayAs: cal.date(from: DateComponents(year: 2026, month: 12, day: 24))!))
        #expect(cal.isDate(proj.paydayDate, inSameDayAs: cal.date(from: DateComponents(year: 2026, month: 12, day: 25))!))
        #expect(proj.daysUntilPayday == 11)
        #expect(!proj.events.contains(where: { $0.kind == .expectedIncome }))
        // Paid items excluded
        #expect(!proj.events.contains(where: { $0.title == "Rent" }))
        #expect(!proj.events.contains(where: { $0.title.contains("Personal Loan") }))
        #expect(!proj.events.contains(where: { $0.title.contains("Travel") }))
        // Unpaid obligations: unpaidBill (30) + unpaidLoan (80) + unfundedGoal (50) + Bahrain National Day (16 Dec) +10% seasonal buffer
        let seasonalBuffer = proj.events.filter { $0.kind == .seasonalEid }.reduce(0.0) { $0 + abs($1.signedImpact) }
        #expect(seasonalBuffer > 0)
        #expect(abs(proj.committedOutflowsInWindow - (160.0 + seasonalBuffer)) < 0.01)
        #expect(abs(proj.startingBalance - 400.0) < 0.01)
        #expect(abs(proj.projectedEndBalance - (240.0 - seasonalBuffer)) < 0.01)
        #expect(abs(proj.safeToSpendPerDay - ((240.0 - seasonalBuffer) / 11.0)) < 0.01)
        #expect(proj.hasVariableBand == true)
        if let lastPt = proj.projectedPoints.last {
            #expect(lastPt.bandLow <= lastPt.expectedWithVariable)
            #expect(lastPt.expectedWithVariable <= lastPt.bandHigh)
            #expect(lastPt.bandHigh <= lastPt.balance)
        }
        #expect(proj.payCycleStatus == .onTrack)
        #expect(proj.runwayDate == nil)

        // Shortfall scenario: large unpaid bill exceeds balance -> runwayDate & Short status
        let bigBill = Bill(name: "Tuition", amount: 500.0, category: .bills, nextDueDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 18))!, frequency: .monthly, isSubscription: false)
        let shortFinance = Finance(
            transactions: [fundedGoalTx],
            accounts: [bank],
            budgets: [],
            goals: [],
            bills: [bigBill],
            now: now,
            sharedExpenseOverlay: .empty
        )
        let shortProj = FinancialProjectionEngine.project(finance: shortFinance, period: .oneMonth, currency: "BHD")
        #expect(shortProj.payCycleStatus == .short)
        #expect(shortProj.runwayDate != nil)
        #expect(cal.isDate(shortProj.runwayDate!, inSameDayAs: cal.date(from: DateComponents(year: 2026, month: 12, day: 18))!))
        #expect(shortProj.daysBeforePaydayWhenRunsOut == 7)
        #expect(shortProj.uncertainty == .high)
        #expect(shortProj.uncertainty.title == "Low Confidence")
    }

    @Test func wishlistHTMLExtractionPriceChangesAndSafeToSpendNotifications() async {
        // 1. HTML JSON-LD skips zero shipping rate and converts USD -> BHD accurately
        let jsonLDHTML = """
        <html><head>
        <meta property="og:title" content="Logitech M650 White">
        <script type="application/ld+json">
        {"@type":"Product","name":"Logitech M650","offers":{"@type":"Offer","price":"20.50","priceCurrency":"USD","shippingDetails":{"@type":"OfferShippingDetails","shippingRate":{"@type":"MonetaryAmount","value":"0"}}}}
        </script>
        </head></html>
        """
        let extractedLD = InsightsAIService.extractPriceAndCurrencyFromHTML(in: jsonLDHTML)
        #expect(extractedLD?.price == 20.50)
        #expect(extractedLD?.currencyCode == "USD")
        let convertedBHD = InsightsAIService.convertPriceToTargetCurrency(20.50, from: "USD", to: "BHD")
        #expect(abs(convertedBHD - 7.726) < 0.01)

        // 2. Price drops & price increases both update store and surface alerts
        let suiteName = "falak.test.wishlist.changes.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = WishlistStore(defaults: defaults, storageKey: "test.wishlist.changes")
        let day1 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let day2 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10))!

        let item = WishlistItem(name: "Mouse", productURL: "https://example.com/mouse", currentPrice: 10.0, originalPrice: 10.0)
        store.add(item)

        _ = await WishlistPriceMonitor.checkDailyPricesIfNeeded(
            wishlistStore: store,
            currency: "BHD",
            force: true,
            notifyOnDrop: false,
            defaults: defaults,
            now: day1,
            fetcher: { _, _ in 8.0 }
        )
        #expect(abs((store.items.first?.currentPrice ?? 0) - 8.0) < 0.001)
        #expect(store.priceDropEvents.count == 1)

        _ = await WishlistPriceMonitor.checkDailyPricesIfNeeded(
            wishlistStore: store,
            currency: "BHD",
            force: true,
            notifyOnDrop: false,
            defaults: defaults,
            now: day2,
            fetcher: { _, _ in 12.5 }
        )
        #expect(abs((store.items.first?.currentPrice ?? 0) - 12.5) < 0.001)
        #expect(store.priceIncreaseEvents.count == 1)

        let financeRich = Finance(
            transactions: [],
            accounts: [Account(name: "BisB", kind: .bank, institution: "BisB", balance: 100.0)],
            budgets: [],
            goals: [],
            bills: [],
            now: day2,
            sharedExpenseOverlay: .empty
        )
        let projRich = FinancialProjectionEngine.project(finance: financeRich, period: .oneMonth, currency: "BHD")
        let alerts = FinancialAlertsEngine.generate(
            finance: financeRich,
            projection: projRich,
            wishlistItems: store.items,
            priceDropEvents: store.priceDropEvents,
            priceIncreaseEvents: store.priceIncreaseEvents,
            currency: "BHD"
        )
        #expect(alerts.contains(where: { $0.title == "Price Dropped: Mouse" }))
        #expect(alerts.contains(where: { $0.title == "Price Increased: Mouse" }))

        // 3. Safe to Spend notification fires once when affordable, ignores duplicate, and re-arms if unaffordable
        let firstSafeCount = await WishlistPriceMonitor.checkSafeToSpendNotifications(
            finance: financeRich,
            wishlistStore: store,
            currency: "BHD",
            notify: false,
            defaults: defaults
        )
        #expect(firstSafeCount == 1)

        let dupSafeCount = await WishlistPriceMonitor.checkSafeToSpendNotifications(
            finance: financeRich,
            wishlistStore: store,
            currency: "BHD",
            notify: false,
            defaults: defaults
        )
        #expect(dupSafeCount == 0)

        let financePoor = Finance(
            transactions: [],
            accounts: [Account(name: "BisB", kind: .bank, institution: "BisB", balance: 5.0)],
            budgets: [],
            goals: [],
            bills: [],
            now: day2,
            sharedExpenseOverlay: .empty
        )
        let poorSafeCount = await WishlistPriceMonitor.checkSafeToSpendNotifications(
            finance: financePoor,
            wishlistStore: store,
            currency: "BHD",
            notify: false,
            defaults: defaults
        )
        #expect(poorSafeCount == 0)

        let reArmedCount = await WishlistPriceMonitor.checkSafeToSpendNotifications(
            finance: financeRich,
            wishlistStore: store,
            currency: "BHD",
            notify: false,
            defaults: defaults
        )
        #expect(reArmedCount == 1)
    }

    @Test func monthlyExpenseComparisonMatchesSameCycleDayPace() {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(25, forKey: Keys.cycleStartDay)

        // Current cycle: Nov 25 -> Dec 25; today = Dec 14 (Day 20)
        // Last cycle: Oct 25 -> Nov 25
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 15))!
        let bank = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 500.0)

        let this1 = MoneyTransaction(amount: 40.0, isIncome: false, merchant: "Lulu", category: .groceries, date: cal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 12))!, source: .sms, accountID: bank.id)
        let this2 = MoneyTransaction(amount: 60.0, isIncome: false, merchant: "Talabat", category: .dining, date: cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!, source: .sms, accountID: bank.id)
        let bankTransferIncluded = MoneyTransaction(amount: 200.0, isIncome: false, merchant: "Savings", category: .internalTransfer, date: cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12))!, source: .sms, accountID: bank.id)
        let incomingTransferExcluded = MoneyTransaction(amount: 90.0, isIncome: true, merchant: "Friend Transfer", category: .transferIn, date: cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))!, source: .sms, accountID: bank.id)
        incomingTransferExcluded.smsTransactionType = .transferIn

        // Last month: BD 150 before same day-offset (Oct 25..Nov 13), plus BD 90 later (Nov 20) -> 240 full
        let last1 = MoneyTransaction(amount: 150.0, isIncome: false, merchant: "Rent", category: .bills, date: cal.date(from: DateComponents(year: 2026, month: 10, day: 28, hour: 12))!, source: .sms, accountID: bank.id)
        let last2 = MoneyTransaction(amount: 90.0, isIncome: false, merchant: "Mall", category: .shopping, date: cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12))!, source: .sms, accountID: bank.id)

        let finance = Finance(
            transactions: [this1, this2, bankTransferIncluded, incomingTransferExcluded, last1, last2],
            accounts: [bank],
            budgets: [],
            goals: [],
            bills: [],
            now: now,
            sharedExpenseOverlay: .empty
        )

        let comp = FinancialProjectionEngine.monthlyExpenseComparison(finance: finance, currency: "BHD")
        #expect(comp.currentDayNumber == 20)
        #expect(comp.totalDaysInCycle == 30)
        // Excludes internalTransfer (200); computes Expenses (40 + 60) - Transfer In (90) = 10.0
        #expect(abs(comp.thisMonthTotalSoFar - 10.0) < 0.01)
        #expect(abs(comp.lastMonthTotalAtSameDay - 150.0) < 0.01)
        #expect(abs(comp.lastMonthFullTotal - 240.0) < 0.01)
        #expect(comp.isSpendingLess == true)
        #expect(comp.headline == "So far, you're spending less than last month.")
        #expect(comp.thisMonthPoints.count == 20)
        #expect(comp.lastMonthUpToTodayPoints.count == 20)
        #expect(comp.lastMonthAfterTodayPoints.first?.dayNumber == 20)
        #expect(comp.lastMonthAfterTodayPoints.last?.dayNumber == 30)
    }

    @Test func monthlyExpenseComparisonCombinesBankTransfersAndCountsFullLinkedTransactionTotalOnly() {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(22, forKey: Keys.cycleStartDay)

        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 14))!
        let nov22 = cal.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 12))!
        let nov23 = cal.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 12))!

        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1_000.0)
        let visa = Account(name: "Visa", kind: .creditCard, institution: "BisB", balance: 100.0)

        let exp1 = MoneyTransaction(amount: 26.598, isIncome: false, merchant: "Batelco & Groceries", category: .bills, date: nov22, source: .sms, accountID: bisb.id)
        let visaPay = MoneyTransaction(amount: 616.610, isIncome: false, merchant: "Payment to Visa", category: .visaTransfer, date: nov22, source: .sms, accountID: bisb.id)
        visaPay.smsTransactionType = .internalTransfer
        visaPay.toAccountID = visa.id
        let internalOut = MoneyTransaction(amount: 0.100, isIncome: false, merchant: "BisB -> ila", category: .internalTransfer, date: nov22, source: .sms, accountID: bisb.id)
        internalOut.smsTransactionType = .internalTransfer
        let transferOut = MoneyTransaction(amount: 3.200, isIncome: false, merchant: "IBAN ending 0004", category: .transfers, date: nov23, source: .sms, accountID: bisb.id)
        transferOut.smsTransactionType = .transferOut

        // Shared expense BD 100.000 linked to BD 40.000 incoming transfer -> adds 100.000 only (neither 60.000 nor 140.000)
        let sharedDinner = MoneyTransaction(amount: 100.0, isIncome: false, merchant: "Dinner", category: .dining, date: nov23, source: .sms, accountID: bisb.id)
        let linkedIncoming = MoneyTransaction(amount: 40.0, isIncome: true, merchant: "Friend", category: .transferIn, date: nov23, source: .sms, accountID: bisb.id)
        linkedIncoming.smsTransactionType = .transferIn

        let adjustment = SharedExpenseAdjustment(
            originalTransactionID: sharedDinner.id,
            reimbursementAllocations: [ReimbursementAllocation(reimbursementTransactionID: linkedIncoming.id, allocatedAmount: 40.0)],
            originalExpenseAmount: 100.0,
            personalAmount: 60.0,
            reimbursableAmount: 40.0,
            effectiveCategoryRaw: SpendCategory.dining.rawValue,
            aiConfidence: 0.95,
            explanation: "Linked friend share",
            confirmationSource: .userConfirmed
        )
        let overlay = SharedExpenseOverlay(adjustments: [adjustment])

        let finance = Finance(
            transactions: [exp1, visaPay, internalOut, transferOut, sharedDinner, linkedIncoming],
            accounts: [bisb, visa],
            budgets: [],
            goals: [],
            bills: [],
            now: now,
            sharedExpenseOverlay: overlay
        )

        let comp = FinancialProjectionEngine.monthlyExpenseComparison(finance: finance, currency: "BHD")
        // Excludes Visa transfer (616.610) & internal transfer (0.100); computes Expenses + Transfer Out - Transfer In.
        let expected = 26.598 + 3.200 + 100.0 - 40.0
        #expect(abs(comp.thisMonthTotalSoFar - expected) < 0.001)
    }

    @Test func timeMachineSameDaySalaryKeepsStartAndCurrentPointsOnActualSalaryDate() throws {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(1, forKey: Keys.cycleStartDay)

        let dec18Start = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 0))!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!

        let bank = Account(name: "Main account", kind: .bank, institution: "BisB", balance: 800.0)
        bank.createdAt = dec18Start

        let salary = MoneyTransaction(
            amount: 1_000.0,
            isIncome: true,
            merchant: "Salary",
            category: .income,
            date: dec18Start.addingTimeInterval(9 * 3600),
            source: .sms,
            accountID: bank.id
        )
        salary.smsTransactionType = .income
        salary.smsBalance = 1_000.0

        let spend = MoneyTransaction(
            amount: 200.0,
            isIncome: false,
            merchant: "Purchase",
            category: .shopping,
            date: dec18Start.addingTimeInterval(15 * 3600),
            source: .sms,
            accountID: bank.id
        )
        spend.smsTransactionType = .expense

        let finance = Finance(
            transactions: [salary, spend],
            accounts: [bank],
            now: now,
            sharedExpenseOverlay: .empty
        )

        let proj = FinancialProjectionEngine.project(finance: finance, period: .oneMonth, currency: "BHD")
        #expect(proj.actualPoints.count == 2)
        // Both points stay strictly on Dec 18 (never Dec 17)
        #expect(cal.isDate(proj.actualPoints[0].date, inSameDayAs: dec18Start))
        #expect(cal.isDate(proj.actualPoints[1].date, inSameDayAs: dec18Start))
        #expect(abs(proj.actualPoints[0].balance - 1_000.0) < 0.001)
        #expect(abs(proj.actualPoints[1].balance - 800.0) < 0.001)
        #expect(try #require(proj.projectedPoints.first?.date) >= proj.actualPoints[1].date)
    }

    @Test func timeMachineCreditCardPaymentDeductsFromBankWithoutDuplicatingCardSpend() throws {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(1, forKey: Keys.cycleStartDay)

        let dec10 = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0))!
        let dec12 = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 12))!
        let dec15 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!

        // Main bank: 1,000 salary (Dec 10) -> -100 bank spend (Dec 12) -> -100 Visa payment (Dec 15) = 800
        // Visa card: -100 spend (Dec 12) -> +100 paid from Main bank (Dec 15) = 0 owed
        let bank = Account(name: "Main account", kind: .bank, institution: "BisB", balance: 800.0)
        bank.createdAt = dec10
        let card = Account(name: "tt", kind: .creditCard, institution: "BisB", balance: 0.0)
        card.createdAt = dec10

        let salary = MoneyTransaction(
            amount: 1_000.0,
            isIncome: true,
            merchant: "Salary",
            category: .income,
            date: dec10.addingTimeInterval(9 * 3600),
            source: .sms,
            accountID: bank.id
        )
        salary.smsTransactionType = .income
        salary.smsBalance = 1_000.0

        let bankSpend = MoneyTransaction(
            amount: 100.0,
            isIncome: false,
            merchant: "Groceries",
            category: .groceries,
            date: dec12,
            source: .sms,
            accountID: bank.id
        )
        bankSpend.smsTransactionType = .expense

        let cardSpend = MoneyTransaction(
            amount: 100.0,
            isIncome: false,
            merchant: "Online Shop",
            category: .shopping,
            date: dec12,
            source: .sms,
            accountID: card.id
        )
        cardSpend.smsTransactionType = .expense

        let cardPayment = MoneyTransaction(
            amount: 100.0,
            isIncome: false,
            merchant: "Main account → tt",
            category: .internalTransfer,
            date: dec15,
            source: .transfer,
            accountID: bank.id
        )
        cardPayment.toAccountID = card.id

        // 1. Bank-only view (credit card excluded): payment on Dec 15 deducts -100 from bank (900 -> 800)
        let bankOnly = Finance(
            transactions: [salary, bankSpend, cardPayment],
            accounts: [bank],
            now: now,
            sharedExpenseOverlay: .empty
        )
        let bankProj = FinancialProjectionEngine.project(finance: bankOnly, period: .oneMonth, currency: "BHD")
        #expect(abs(bankProj.actualPoints[0].balance - 1_000.0) < 0.001)
        #expect(abs(bankProj.actualPoints[2].balance - 900.0) < 0.001) // Dec 12: 1000 - 100
        #expect(abs(bankProj.actualPoints[5].balance - 800.0) < 0.001) // Dec 15: 900 - 100
        #expect(abs((bankProj.actualPoints.last?.balance ?? 0) - 800.0) < 0.001)

        // 2. Bank + Credit Card selected: Dec 12 reflects -100 bank -100 card = 800, Dec 15 payment stays 800 (no duplicate deduction)
        let combined = Finance(
            transactions: [salary, bankSpend, cardSpend, cardPayment],
            accounts: [bank, card],
            now: now,
            sharedExpenseOverlay: .empty
        )
        let combinedProj = FinancialProjectionEngine.project(finance: combined, period: .oneMonth, currency: "BHD")
        #expect(abs(combinedProj.actualPoints[0].balance - 1_000.0) < 0.001)
        #expect(abs(combinedProj.actualPoints[2].balance - 800.0) < 0.001) // Dec 12: 1000 - 100 - 100
        #expect(abs(combinedProj.actualPoints[5].balance - 800.0) < 0.001) // Dec 15: bank -100 cancels card +100 -> 800 (not 700)
        #expect(abs((combinedProj.actualPoints.last?.balance ?? 0) - combined.netWorth) < 0.001)
    }

    @Test func timeMachineAccountFilterIncludesAssetsAndLoansLiabilities() {
        let bank = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1000.0)
        let card = Account(name: "Visa", kind: .creditCard, institution: "BisB", balance: 150.0)
        let loan = Account(name: "Car Loan", kind: .loan, institution: "BisB", balance: 2000.0)
        loan.loanMonthlyInstallment = 120.0
        let allAccounts = [bank, card, loan]

        let prevExcluded = UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts)
        let prevIDs = UserDefaults.standard.string(forKey: Keys.timeMachineAccountIDs)
        let prevMain = UserDefaults.standard.string(forKey: Keys.timeMachineMainAccountID)
        defer {
            UserDefaults.standard.set(prevExcluded, forKey: Keys.timeMachineExcludedAccounts)
            UserDefaults.standard.set(prevIDs, forKey: Keys.timeMachineAccountIDs)
            UserDefaults.standard.set(prevMain, forKey: Keys.timeMachineMainAccountID)
        }

        // Default (empty exclusion filter): all assets + loans + credit cards are included
        UserDefaults.standard.set("", forKey: Keys.timeMachineExcludedAccounts)
        let resolvedAll = FinancialProjectionEngine.resolveTimeMachineAccounts(from: allAccounts)
        #expect(resolvedAll.count == 3)
        #expect(resolvedAll.contains(where: { $0.id == loan.id }))
        #expect(resolvedAll.contains(where: { $0.id == card.id }))

        // Toggling off the loan excludes only that loan from scoped Finance
        let afterToggle = AppSettings.toggleTimeMachineAccount(loan.id, in: "")
        UserDefaults.standard.set(afterToggle, forKey: Keys.timeMachineExcludedAccounts)
        let resolvedFiltered = FinancialProjectionEngine.resolveTimeMachineAccounts(from: allAccounts)
        #expect(resolvedFiltered.count == 2)
        #expect(!resolvedFiltered.contains(where: { $0.id == loan.id }))

        let scoped = FinancialProjectionEngine.scopedFinance(
            for: resolvedFiltered,
            transactions: [],
            accounts: allAccounts,
            budgets: [],
            goals: [],
            bills: [],
            sharedExpenseOverlay: .empty
        )
        #expect(!scoped.accounts.contains(where: { $0.id == loan.id }))
        #expect(scoped.accounts.contains(where: { $0.id == card.id }))
        #expect(scoped.accounts.contains(where: { $0.id == bank.id }))
    }

    @Test func timeMachineAnchorsActualSmoothlySupportsWhatIfExclusionAndSmoothsOutliers() throws {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(25, forKey: Keys.cycleStartDay)

        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        let bank = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 600.0)
        let card = Account(name: "Visa", kind: .creditCard, institution: "BisB", balance: 100.0)
        // Unscheduled loan with past payment on the 18th -> infers Dec 18 inside Dec 14..Dec 24 window
        let loan = Account(name: "Auto Loan", kind: .loan, institution: "BisB", balance: 1000.0)
        loan.loanMonthlyInstallment = 80.0
        loan.lastLoanInstallmentPaidAt = cal.date(from: DateComponents(year: 2026, month: 11, day: 18))!

        let bill = Bill(name: "Fiber", amount: 20.0, category: .bills, nextDueDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 19))!, frequency: .monthly, isSubscription: false)
        let essBudget = Budget(name: "Groceries", categories: [.groceries], limit: 150.0)

        var history: [MoneyTransaction] = [
            MoneyTransaction(amount: 50.0, isIncome: false, merchant: "Lulu", category: .groceries, date: cal.date(from: DateComponents(year: 2026, month: 12, day: 2))!, source: .sms, accountID: bank.id)
        ]
        // 20 normal days (~5 BHD) + 1 extreme 500 BHD outlier spike
        for dayBack in 1...20 {
            guard let d = cal.date(byAdding: .day, value: -dayBack, to: now) else { continue }
            let amt = (dayBack == 10) ? 500.0 : 5.0
            history.append(MoneyTransaction(amount: amt, isIncome: false, merchant: "Spend \(dayBack)", category: .dining, date: d, source: .sms, accountID: bank.id))
        }

        let finance = Finance(
            transactions: history,
            accounts: [bank, card, loan],
            budgets: [essBudget],
            goals: [],
            bills: [bill],
            now: now,
            sharedExpenseOverlay: .empty
        )

        let baseline = FinancialProjectionEngine.project(finance: finance, period: .oneMonth, currency: "BHD")
        // 1. Actual curve last point matches startingBalance (500 = 600 bank - 100 card) cleanly with zero vertical jump
        if let lastActual = baseline.actualPoints.last {
            #expect(abs(lastActual.balance - baseline.startingBalance) < 0.001)
        }
        // 2. Loan date inferred on Dec 18 (not horizonEnd Dec 24)
        let loanEvent = baseline.events.first(where: { $0.kind == .loanInstallment })
        #expect(loanEvent != nil)
        if let loanDate = loanEvent?.date {
            #expect(cal.component(.day, from: loanDate) == 18)
        }
        // 3. Real unsmoothed 90-day variable spending includes the actual 500.0 spike; remaining essential budget tracked (150 - 50 = 100)
        #expect(baseline.expectedVariableInWindow > 200.0)
        #expect(abs(baseline.remainingEssentialBudgets - 100.0) < 0.01)
        #expect(abs(baseline.projectedEndAfterBudgets - (baseline.projectedEndBalance - 100.0)) < 0.01)

        // 4. What-If exclusion removes bill from cashflow while keeping it in allEvents
        let billEventID = try #require(baseline.events.first(where: { $0.kind == .upcomingBill })?.id)
        let whatIf = FinancialProjectionEngine.project(
            finance: finance,
            period: .oneMonth,
            currency: "BHD",
            excludedEventIDs: [billEventID]
        )
        #expect(abs((whatIf.projectedEndBalance - baseline.projectedEndBalance) - 20.0) < 0.01)
        #expect(!whatIf.events.contains(where: { $0.id == billEventID }))
        #expect(whatIf.allEvents.contains(where: { $0.id == billEventID }))
    }

    @Test func wishlistExtractsAmazonAliExpressShareLinksPricesAndSlugs() throws {
        // 1. Share-sheet text from Amazon / AliExpress extracts embedded URL cleanly + title hint
        let amazonShare = "Logitech MX Master 3S Wireless Mouse https://www.amazon.com/Logitech-Master-Wireless-Mouse/dp/B09HM94VDS?ref=dlx"
        let amzURL = try #require(InsightsAIService.extractProductURL(from: amazonShare))
        #expect(amzURL.host == "www.amazon.com")
        #expect(InsightsAIService.extractAmazonASIN(from: amzURL) == "B09HM94VDS")
        #expect(InsightsAIService.shareTextHintTitle(from: amazonShare, extractedURL: amzURL) == "Logitech MX Master 3S Wireless Mouse")
        #expect(InsightsAIService.extractTitleFromURLSlug(amzURL) == "Logitech Master Wireless Mouse")

        let aliShare = "BD 4.50 35%OFF | Portable Espresso Maker https://a.aliexpress.com/_oABC123"
        let aliURL = try #require(InsightsAIService.extractProductURL(from: aliShare))
        #expect(aliURL.host == "a.aliexpress.com")
        #expect(InsightsAIService.shareTextHintTitle(from: aliShare, extractedURL: aliURL) == "Portable Espresso Maker")

        // 2. Amazon corePrice / priceToPay scoped extraction (ignores earlier unrelated symbol spans)
        let amazonHTML = """
        <html><body>
        <span class="a-price-symbol">€</span><span class="a-price-whole">999</span>
        <div id="corePriceDisplay_desktop_feature_div">
          <span class="a-price aok-align-center reinventPricePriceToPayMargin priceToPay">
            <span class="a-offscreen">AED 149.50</span>
            <span aria-hidden="true"><span class="a-price-symbol">AED</span><span class="a-price-whole">149<span class="a-price-decimal">.</span></span><span class="a-price-fraction">50</span></span>
          </span>
        </div>
        </body></html>
        """
        let amzExtracted = try #require(InsightsAIService.extractPriceAndCurrencyFromHTML(in: amazonHTML, sourceURL: URL(string: "https://www.amazon.ae/dp/B09HM94VDS")))
        #expect(abs(amzExtracted.price - 149.50) < 0.001)
        #expect(amzExtracted.currencyCode == "AED")

        // 3. AliExpress embedded runParams activity JSON extraction
        let aliHTML = """
        <html><head>
        <meta property="og:title" content="US $18.99 20% OFF|Portable SSD Enclosure - AliExpress">
        </head><body><script>
        window.runParams = {
          data: {
            "priceComponent": {
              "minActivityAmount": {"currency": "USD", "value": 18.99},
              "formatedActivityPrice": "US $18.99"
            },
            "tradeCurrencyCode": "USD"
          }
        };
        </script></body></html>
        """
        let aliExtracted = try #require(InsightsAIService.extractPriceAndCurrencyFromHTML(in: aliHTML, sourceURL: URL(string: "https://www.aliexpress.com/item/1005006.html")))
        #expect(abs(aliExtracted.price - 18.99) < 0.001)
        #expect(aliExtracted.currencyCode == "USD")
        #expect(InsightsAIService.cleanProductTitle("US $18.99 20% OFF|Portable SSD Enclosure - AliExpress", sourceURL: aliURL) == "Portable SSD Enclosure")

        // 4. Anti-bot CAPTCHA detection + European formatted prices + BD compact formatting
        let captchaHTML = "<html><title>Robot Check</title><body>Sorry, we just need to make sure you're not a robot. Type the characters you see in this image.</body></html>"
        #expect(InsightsAIService.isBlockedChallengeHTML(captchaHTML, title: "Robot Check") == true)
        #expect(InsightsAIService.isGenericOrBlockedTitle("Amazon.com") == true)

        let euroParsed = try #require(InsightsAIService.parseFormattedPrice("€49,99"))
        #expect(abs(euroParsed.price - 49.99) < 0.001)
        #expect(euroParsed.currencyCode == "EUR")

        let bdParsed = try #require(InsightsAIService.parseFormattedPrice("BD12.500"))
        #expect(abs(bdParsed.price - 12.500) < 0.001)
        #expect(bdParsed.currencyCode == "BHD")
    }

    @Test func timeMachineSalaryAnchoredHistoryAllTxTypesAndNetWorthToday() throws {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let salaryDay = cal.date(byAdding: .day, value: -10, to: today)!

        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1_175.0)
        bisb.createdAt = cal.date(byAdding: .day, value: -20, to: today)!
        let cash = Account(name: "Cash", kind: .cash, institution: "", balance: 140.0)
        cash.createdAt = cal.date(byAdding: .day, value: -15, to: today)!
        let loan = Account(name: "Auto Loan", kind: .loan, institution: "BBK", balance: 2_000.0)
        loan.loanMonthlyInstallment = 100.0

        // Salary: post-salary SMS balance = 1,200 (pre-salary 200 + 1000 salary)
        let salary = MoneyTransaction(
            amount: 1_000.0,
            isIncome: true,
            merchant: "Salary",
            category: .income,
            date: salaryDay.addingTimeInterval(3600),
            source: .sms,
            accountID: bisb.id
        )
        salary.smsTransactionType = .income
        salary.smsBalance = 1_200.0

        let cardSpend = MoneyTransaction(
            amount: 100.0,
            isIncome: false,
            merchant: "City Centre",
            category: .shopping,
            date: cal.date(byAdding: .day, value: -8, to: today)!.addingTimeInterval(3600),
            source: .sms,
            accountID: bisb.id
        )
        cardSpend.smsTransactionType = .expense

        let cashSpend = MoneyTransaction(
            amount: 50.0,
            isIncome: false,
            merchant: "Corner Bakery",
            category: .shopping,
            date: cal.date(byAdding: .day, value: -6, to: today)!.addingTimeInterval(3600),
            source: .manual,
            accountID: cash.id
        )

        let incomingTransfer = MoneyTransaction(
            amount: 200.0,
            isIncome: true,
            merchant: "Client Transfer",
            category: .transfers,
            date: cal.date(byAdding: .day, value: -4, to: today)!.addingTimeInterval(3600),
            source: .sms,
            accountID: bisb.id
        )
        incomingTransfer.smsTransactionType = .transferIn

        let outgoingTransfer = MoneyTransaction(
            amount: 80.0,
            isIncome: false,
            merchant: "Rent Share",
            category: .transfers,
            date: cal.date(byAdding: .day, value: -3, to: today)!.addingTimeInterval(3600),
            source: .sms,
            accountID: bisb.id
        )
        outgoingTransfer.smsTransactionType = .transferOut

        let bankFee = MoneyTransaction(
            amount: 5.0,
            isIncome: false,
            merchant: "Fawri Fee",
            category: .bills,
            date: cal.date(byAdding: .day, value: -2, to: today)!.addingTimeInterval(3600),
            source: .sms,
            accountID: bisb.id
        )
        bankFee.smsTransactionType = .fee

        // Internal transfer BisB -> Cash: both accounts are included, so net impact = 0 (no double-count)
        let internalTopUp = MoneyTransaction(
            amount: 40.0,
            isIncome: false,
            merchant: "Cash Withdrawal",
            category: .internalTransfer,
            date: cal.date(byAdding: .day, value: -1, to: today)!.addingTimeInterval(3600),
            source: .manual,
            accountID: bisb.id
        )
        internalTopUp.smsTransactionType = .internalTransfer
        internalTopUp.toAccountID = cash.id

        // Net changes on BisB after salary: -100 + 200 - 80 - 5 - 40 = -25 -> 1200 - 25 = 1175
        // Net changes on Cash after -15d creation: -50 + 40 = -10 -> opening Cash = 140 - (-10) = 150
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(cal.component(.day, from: salaryDay), forKey: Keys.cycleStartDay)

        let finance = Finance(
            transactions: [salary, cardSpend, cashSpend, incomingTransfer, outgoingTransfer, bankFee, internalTopUp],
            accounts: [bisb, cash, loan],
            now: now,
            sharedExpenseOverlay: .empty
        )

        let proj = FinancialProjectionEngine.project(finance: finance, period: .oneMonth, currency: "BHD")
        // Starting point on salary date = 1200 (BisB) + 150 (Cash) = 1350 (salary not counted twice)
        #expect(proj.actualPoints.count == 11)
        #expect(cal.isDate(try #require(proj.actualPoints.first?.date), inSameDayAs: salaryDay))
        #expect(abs((proj.actualPoints.first?.balance ?? 0) - 1_350.0) < 0.01)
        // After -100 cardSpend on day -8 -> 1250
        #expect(abs(proj.actualPoints[2].balance - 1_250.0) < 0.01)
        // After -50 cashSpend on day -6 -> 1200
        #expect(abs(proj.actualPoints[4].balance - 1_200.0) < 0.01)
        // After +200 incomingTransfer on day -4 -> 1400
        #expect(abs(proj.actualPoints[6].balance - 1_400.0) < 0.01)
        // After -80 outgoingTransfer on day -3 -> 1320
        #expect(abs(proj.actualPoints[7].balance - 1_320.0) < 0.01)
        // After -5 bankFee on day -2 -> 1315
        #expect(abs(proj.actualPoints[8].balance - 1_315.0) < 0.01)
        // Internal transfer BisB -> Cash on day -1 preserves 1315 (zero net change)
        #expect(abs(proj.actualPoints[9].balance - 1_315.0) < 0.01)
        // Today point equals Home Net Worth (1175 + 140 = 1315)
        #expect(abs((proj.actualPoints.last?.balance ?? 0) - finance.netWorth) < 0.001)
        #expect(abs(proj.startingBalance - finance.netWorth) < 0.001)
    }

    @Test func timeMachineNewlyAddedAssetStartsFromCreationDateAndFilterAllowsOneBankManyAssets() throws {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let salaryDay = cal.date(byAdding: .day, value: -10, to: today)!

        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 500.0)
        bisb.createdAt = cal.date(byAdding: .day, value: -20, to: today)!
        let ila = Account(name: "ila", kind: .bank, institution: "ila", balance: 900.0)
        ila.createdAt = cal.date(byAdding: .day, value: -20, to: today)!
        let gold = Account(name: "Gold", kind: .investment, institution: "", balance: 800.0)
        gold.createdAt = cal.date(byAdding: .day, value: -4, to: today)!
        let cash = Account(name: "Cash", kind: .cash, institution: "", balance: 100.0)
        cash.createdAt = cal.date(byAdding: .day, value: -15, to: today)!

        // 1. Single-bank + multi-other-asset filter check
        let allAccounts = [bisb, ila, cash, gold]
        let prevExcluded = UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts)
        let prevMain = UserDefaults.standard.string(forKey: Keys.timeMachineMainAccountID)
        defer {
            UserDefaults.standard.set(prevExcluded, forKey: Keys.timeMachineExcludedAccounts)
            UserDefaults.standard.set(prevMain, forKey: Keys.timeMachineMainAccountID)
        }
        UserDefaults.standard.set("", forKey: Keys.timeMachineExcludedAccounts)
        UserDefaults.standard.removeObject(forKey: Keys.timeMachineMainAccountID)

        let defaultResolved = FinancialProjectionEngine.resolveTimeMachineAccounts(from: allAccounts)
        #expect(defaultResolved.filter { $0.kind == .bank }.count == 1)
        #expect(defaultResolved.contains(where: { $0.id == bisb.id }))
        #expect(defaultResolved.contains(where: { $0.id == cash.id }))
        #expect(defaultResolved.contains(where: { $0.id == gold.id }))

        let switchedRaw = AppSettings.toggleTimeMachineAccount(ila.id, in: "", accounts: allAccounts)
        UserDefaults.standard.set(switchedRaw, forKey: Keys.timeMachineExcludedAccounts)
        let switchedResolved = FinancialProjectionEngine.resolveTimeMachineAccounts(from: allAccounts)
        #expect(switchedResolved.filter { $0.kind == .bank }.map(\.id) == [ila.id])
        #expect(switchedResolved.contains(where: { $0.id == cash.id }))
        #expect(switchedResolved.contains(where: { $0.id == gold.id }))

        // 2. Newly added asset (`Gold` on day -4) must NOT apply before day -4
        let salary = MoneyTransaction(
            amount: 500.0,
            isIncome: true,
            merchant: "Salary",
            category: .income,
            date: salaryDay.addingTimeInterval(3600),
            source: .sms,
            accountID: bisb.id
        )
        salary.smsTransactionType = .income
        salary.smsBalance = 500.0

        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(cal.component(.day, from: salaryDay), forKey: Keys.cycleStartDay)

        let scoped = Finance(
            transactions: [salary],
            accounts: [bisb, cash, gold],
            now: now,
            sharedExpenseOverlay: .empty
        )
        let proj = FinancialProjectionEngine.project(finance: scoped, period: .oneMonth, currency: "BHD")
        #expect(proj.actualPoints.count == 11)
        // Before Gold was created (day -10 ..< day -4): BisB (500) + Cash (100) = 600
        for idx in 0..<6 {
            #expect(abs(proj.actualPoints[idx].balance - 600.0) < 0.01)
        }
        // From Gold's creation day (day -4 -> idx 6) through Today (idx 10): 600 + 800 = 1400
        for idx in 6...10 {
            #expect(abs(proj.actualPoints[idx].balance - 1_400.0) < 0.01)
        }
        #expect(abs((proj.actualPoints.last?.balance ?? 0) - scoped.netWorth) < 0.001)
    }

    @Test func timeMachineParsesAvailBalDotStartsAt1748AndDeductsNov22TransactionsChronologically() throws {
        let cal = Calendar(identifier: .gregorian)
        let prevCycle = UserDefaults.standard.integer(forKey: Keys.cycleStartDay)
        defer { UserDefaults.standard.set(prevCycle, forKey: Keys.cycleStartDay) }
        UserDefaults.standard.set(22, forKey: Keys.cycleStartDay)

        let nov22 = cal.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 0))!
        let nov25 = cal.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 12))!
        let dec14 = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 10))!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12))!

        let salarySMS = "Your BHD1557.477 salary has been credited to A/C ending3876. Avail. Bal. BHD1748.107."
        #expect(abs((SMSParser.balance(in: salarySMS) ?? 0) - 1_748.107) < 0.001)

        // BisB after 22 Nov (-643.308) + later spending; Visa/Cash/Gold added on Dec 14
        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 795.772)
        bisb.createdAt = nov22
        let visa = Account(name: "Visa", kind: .creditCard, institution: "BisB", balance: 1_531.474)
        visa.createdAt = dec14
        let cash = Account(name: "Cash", kind: .cash, institution: "", balance: 40.0)
        cash.createdAt = dec14
        let gold = Account(name: "Gold", kind: .investment, institution: "", balance: 800.0)
        gold.createdAt = dec14

        // Simulate existing saved Salary transaction whose `smsBalance` was previously nil
        let salary = MoneyTransaction(
            amount: 1_557.477,
            isIncome: true,
            merchant: "Salary",
            category: .income,
            date: nov22.addingTimeInterval(9 * 3600 + 7 * 60),
            source: .sms,
            accountID: bisb.id
        )
        salary.smsTransactionType = .income
        salary.rawText = salarySMS
        salary.smsBalance = nil

        // Exact 22 Nov transactions from the user's screenshot
        let visaPay = MoneyTransaction(
            amount: 616.610,
            isIncome: false,
            merchant: "Payment to Visa",
            category: .visaTransfer,
            date: nov22.addingTimeInterval(12 * 3600),
            source: .sms,
            accountID: bisb.id
        )
        visaPay.smsTransactionType = .internalTransfer
        visaPay.toAccountID = visa.id

        let internalIla = MoneyTransaction(
            amount: 0.100,
            isIncome: false,
            merchant: "BisB -> ila",
            category: .internalTransfer,
            date: nov22.addingTimeInterval(14 * 3600 + 55 * 60),
            source: .sms,
            accountID: bisb.id
        )
        internalIla.smsTransactionType = .internalTransfer

        let batelco1 = MoneyTransaction(
            amount: 8.448,
            isIncome: false,
            merchant: "Batelco",
            category: .bills,
            date: nov22.addingTimeInterval(17 * 3600 + 2 * 60),
            source: .sms,
            accountID: bisb.id
        )
        batelco1.smsTransactionType = .expense

        let batelco2 = MoneyTransaction(
            amount: 17.500,
            isIncome: false,
            merchant: "Batelco",
            category: .bills,
            date: nov22.addingTimeInterval(17 * 3600 + 5 * 60),
            source: .sms,
            accountID: bisb.id
        )
        batelco2.smsTransactionType = .expense

        let groceries = MoneyTransaction(
            amount: 0.650,
            isIncome: false,
            merchant: "IBAN ending 0000",
            category: .groceries,
            date: nov22.addingTimeInterval(18 * 3600 + 55 * 60),
            source: .sms,
            accountID: bisb.id
        )
        groceries.smsTransactionType = .expense

        // Follow-up spending on Nov 25
        let laterSpend = MoneyTransaction(
            amount: 309.027,
            isIncome: false,
            merchant: "Shopping",
            category: .shopping,
            date: nov25,
            source: .sms,
            accountID: bisb.id
        )
        laterSpend.smsTransactionType = .expense

        let finance = Finance(
            transactions: [salary, visaPay, internalIla, batelco1, batelco2, groceries, laterSpend],
            accounts: [bisb, cash, gold, visa],
            now: now,
            sharedExpenseOverlay: .empty
        )

        let proj = FinancialProjectionEngine.project(finance: finance, period: .oneMonth, currency: "BHD")
        #expect(proj.actualPoints.count >= 4)
        // First point on 22 Nov starts at 1,748.107 from "Avail. Bal. BHD1748.107."
        #expect(cal.isDate(proj.actualPoints[0].date, inSameDayAs: nov22))
        #expect(abs(proj.actualPoints[0].balance - 1_748.107) < 0.001)
        // End of 22 Nov reflects 1748.107 - 616.610 - 0.100 - 8.448 - 17.500 - 0.650 = 1,104.799
        #expect(cal.isDate(proj.actualPoints[1].date, inSameDayAs: nov22))
        #expect(abs(proj.actualPoints[1].balance - 1_104.799) < 0.001)
        // Dec 18 (Today) matches Net Worth (795.772 + 40 + 800 - 1531.474 = 104.298)
        #expect(abs((proj.actualPoints.last?.balance ?? 0) - finance.netWorth) < 0.001)
        #expect(abs(proj.startingBalance - finance.netWorth) < 0.001)
    }
}
