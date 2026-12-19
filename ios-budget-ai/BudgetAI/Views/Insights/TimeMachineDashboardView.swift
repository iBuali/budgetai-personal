import SwiftUI
import SwiftData
import Charts

// MARK: - Time Machine Main Screen (Forecast, Graph, Events, FALAK Insight, Buy Now?, Saving Goal)

struct TimeMachineDashboardView: View {
    var onNavigate: (InsightRoute) -> Void

    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.cycleStartDay) private var cycleStartDay = 1
    @AppStorage(Keys.timeMachineMainAccountID) private var mainAccountIDRaw = ""
    @AppStorage(Keys.timeMachineAccountIDs) private var timeMachineAccountIDsRaw = ""
    @AppStorage(Keys.timeMachineExcludedAccounts) private var excludedAccountsRaw = ""

    private let period: ForecastPeriod = .oneMonth
    @State private var selectedDate: Date? = nil
    @State private var pinnedDate: Date? = nil
    @State private var pinnedGroupID: String? = nil
    @State private var selectedGroup: FinancialEventGroup? = nil
    @State private var showAccountsFilter = false
    @State private var excludedEventIDs: Set<String> = []
    @State private var scrubbedComparisonDay: Int? = nil
    @State private var buyNowAmountText: String = ""
    @FocusState private var buyNowFocused: Bool

    private var buyNowAmount: Double {
        let normalized = buyNowAmountText
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "٬", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(normalized), v.isFinite, v > 0 else { return 0 }
        return v
    }

    private var selectedAccounts: [Account] {
        let _ = mainAccountIDRaw
        let _ = timeMachineAccountIDsRaw
        let excluded = AppSettings.timeMachineExcludedIDs(from: excludedAccountsRaw)
        if UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts) != nil {
            return accounts.filter { !excluded.contains($0.id) }
        }
        return FinancialProjectionEngine.resolveTimeMachineAccounts(from: accounts)
    }

    private var finance: Finance {
        let chosen = selectedAccounts
        return FinancialProjectionEngine.scopedFinance(
            for: chosen,
            transactions: transactions,
            accounts: accounts,
            budgets: budgets,
            goals: goals,
            bills: bills
        )
    }

    private var visaTransactions: [MoneyTransaction] {
        FinancialProjectionEngine.scopedVisaTransactions(
            for: selectedAccounts,
            transactions: transactions,
            accounts: accounts
        )
    }

    var body: some View {
        let _ = cycleStartDay
        let f = finance
        let projection = FinancialProjectionEngine.project(
            finance: f,
            period: period,
            currency: currency,
            visaTransactions: visaTransactions,
            excludedEventIDs: excludedEventIDs
        )
        let graphGroups = FinancialProjectionEngine.groupEvents(
            projection.events,
            period: period,
            mergeCategoriesUnderBills: false
        )
        let listGroups = FinancialProjectionEngine.groupEvents(
            projection.allEvents,
            period: period,
            mergeCategoriesUnderBills: true
        )
        let activeBuyNowAmount = buyNowAmount
        let buyNowVerdict: BuyNowQuickVerdict? = (activeBuyNowAmount > 0.0005 && projection.hasSufficientData)
            ? FinancialProjectionEngine.evaluateBuyNowQuick(amount: activeBuyNowAmount, projection: projection, currency: currency)
            : nil

        ScrollView {
            VStack(spacing: 14) {
                mainAccountBanner(selectedAccounts)
                heroSummaryCard(projection, buyNowVerdict: buyNowVerdict)
                projectionGraphCard(projection, graphGroups: graphGroups, buyNowVerdict: buyNowVerdict)
                expenseComparisonCard(f, visaTransactions: visaTransactions)
                upcomingEventsCard(projection, eventGroups: listGroups)
                if !projection.missingData.isEmpty || !projection.assumptions.isEmpty {
                    assumptionsCard(projection)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .canvasBackground()
        .navigationTitle("FALAK Time Machine")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { buyNowFocused = false }
                    .fontWeight(.semibold)
            }
        }
        .sheet(item: $selectedGroup) { group in
            ProjectionEventGroupSheet(
                group: group,
                currency: currency,
                excludedEventIDs: $excludedEventIDs
            )
        }
        .sheet(isPresented: $showAccountsFilter) {
            TimeMachineAccountsSheet(
                accounts: accounts,
                currency: currency,
                excludedRaw: $excludedAccountsRaw
            )
        }
        .task(id: "\(selectedAccounts.map(\.id.uuidString).joined(separator: ","))-\(excludedAccountsRaw)-\(cycleStartDay)-\(transactions.count)-\(bills.count)-\(accounts.count)-\(goals.count)") {
            selectedDate = nil
            pinnedDate = nil
            pinnedGroupID = nil
        }
    }

    // MARK: Selected Time Machine Accounts Banner + Filter Button

    @ViewBuilder
    private func mainAccountBanner(_ chosen: [Account]) -> some View {
        let assetCount = chosen.filter { !$0.kind.isLiability }.count
        let liabilityCount = chosen.filter { $0.kind.isLiability }.count
        let totalNetBalance = chosen.filter(\.includeInNetWorth).reduce(0.0) { $0 + ($1.kind.isLiability ? -$1.netWorthLiabilityAmount : $1.balance) }
        let title: String = {
            if chosen.isEmpty { return "No accounts selected" }
            if chosen.count == accounts.count { return "All Accounts & Liabilities" }
            if chosen.count == 1 { return chosen[0].name }
            return chosen.prefix(3).map(\.name).joined(separator: " + ") + (chosen.count > 3 ? " +\(chosen.count - 3)" : "")
        }()
        let subtitle: String = {
            if chosen.isEmpty { return "Tap filter to choose accounts" }
            var parts: [String] = []
            if assetCount > 0 { parts.append("\(assetCount) asset\(assetCount == 1 ? "" : "s")") }
            if liabilityCount > 0 { parts.append("\(liabilityCount) liabilit\(liabilityCount == 1 ? "y" : "ies")") }
            return parts.joined(separator: " · ")
        }()

        HStack(spacing: 10) {
            IconBadge(
                symbol: chosen.count == 1 ? chosen[0].kind.symbol : "square.stack.3d.up.fill",
                color: Theme.cobalt,
                size: 32
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Money.format(totalNetBalance, currency))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(totalNetBalance < 0 ? Theme.negative : Theme.ink)
            Button {
                showAccountsFilter = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption2.weight(.semibold))
                    Text("\(chosen.count)/\(accounts.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(Theme.cobalt)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.cobaltSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Filter Time Machine accounts")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.track.opacity(0.7), lineWidth: 1)
        )
    }

    // MARK: Hero Summary ("Will I make it to payday?") + Inline Buy Now?

    private func heroSummaryCard(_ p: FinancialProjectionResult, buyNowVerdict: BuyNowQuickVerdict?) -> some View {
        let statusTint = statusColor(p.payCycleStatus)
        let projectedExpectedEnd = p.hasVariableBand
            ? (p.projectedPoints.last?.expectedWithVariable ?? p.projectedEndBalance)
            : p.projectedEndBalance

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Will I make it to payday?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text(p.payCycleStatus.title)
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(statusTint.opacity(0.14), in: Capsule())
                    .foregroundStyle(statusTint)
                Text(uncertaintyShortLabel(p.uncertainty))
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Theme.track, in: Capsule())
                    .foregroundStyle(Theme.secondaryInk)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Projected on \(p.horizonEnd.formatted(.dateTime.day().month(.abbreviated)))")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                    Text(Money.format(projectedExpectedEnd, currency))
                        .font(.system(size: 26, weight: .bold).monospacedDigit())
                        .foregroundStyle(projectedExpectedEnd < 0 ? Theme.negative : Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .animatedNumber(projectedExpectedEnd)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 1) {
                    Text("Safe / day · \(p.daysUntilPayday)d left")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.secondaryInk)
                    Text(Money.format(p.safeToSpendPerDay, currency))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(statusTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }

            if let rDate = p.runwayDate, let daysBefore = p.daysBeforePaydayWhenRunsOut {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.negative)
                    Text(daysBefore > 0
                         ? "Runs out \(rDate.formatted(.dateTime.day().month(.abbreviated))) (\(daysBefore)d before payday)"
                         : "Runs out \(rDate.formatted(.dateTime.day().month(.abbreviated))) (payday eve)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.negative)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.negative.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if !excludedEventIDs.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.below.rectangle")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.cobalt)
                    Text("\(excludedEventIDs.count) paused")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.cobalt)
                    Spacer()
                    Button("Reset") {
                        withAnimation(.snappy) { excludedEventIDs.removeAll() }
                    }
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.cobalt)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Theme.cobaltSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Divider()

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Text("Current")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                    Text(Money.format(p.startingBalance, currency))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Text("Committed")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                    Text(Money.format(-p.committedOutflowsInWindow, currency, signed: p.committedOutflowsInWindow > 0))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(p.committedOutflowsInWindow > 0.0005 ? Theme.negative : Theme.positive)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            if p.hasVariableBand {
                HStack(spacing: 6) {
                    Text("Variable Range")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                    Spacer()
                    HStack(spacing: 0) {
                        Text(Money.format(p.bandLowEndBalance, currency))
                            .foregroundStyle(p.bandLowEndBalance < -0.0005 ? Theme.negative : Theme.cobalt)
                        Text(" – ")
                            .foregroundStyle(Theme.secondaryInk)
                        Text(Money.format(p.bandHighEndBalance, currency))
                            .foregroundStyle(p.bandHighEndBalance < -0.0005 ? Theme.negative : Theme.cobalt)
                    }
                    .font(.caption.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }

            if p.remainingEssentialBudgets > 0.005 {
                HStack(spacing: 6) {
                    Text("After Essential Budgets")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                    Spacer()
                    Text(Money.format(p.projectedEndAfterBudgets, currency))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(p.projectedEndAfterBudgets < 0 ? Theme.negative : Theme.cobalt)
                        .lineLimit(1)
                }
            }

            Divider()

            // Inline Buy Now? Quick Check
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "cart.badge.questionmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.cobalt)
                        Text("Buy Now?")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.ink)
                    }

                    HStack(spacing: 4) {
                        Text(Money.symbol(currency))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryInk)
                        TextField("0.000", text: $buyNowAmountText)
                            .keyboardType(.decimalPad)
                            .focused($buyNowFocused)
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                            .submitLabel(.done)
                        if !buyNowAmountText.isEmpty {
                            Button {
                                withAnimation(.snappy(duration: 0.16)) {
                                    buyNowAmountText = ""
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear amount")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let v = buyNowVerdict {
                    let vColor = v.status.color
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: v.status.symbol)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(vColor)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(v.badgeTitle)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(vColor)
                                Spacer(minLength: 4)
                                Text("After: \(Money.format(v.expectedAfter, currency))")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(v.expectedAfter < -0.0005 ? Theme.negative : Theme.ink)
                                    .lineLimit(1)
                            }
                            Text(v.reason)
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(vColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
        .card(padding: 13)
        .animation(.snappy(duration: 0.2), value: buyNowVerdict?.status)
    }

    private func uncertaintyShortLabel(_ u: ProjectionUncertainty) -> String {
        switch u {
        case .low: return "High conf."
        case .medium: return "Moderate"
        case .high: return "Low data"
        }
    }

    private func statusColor(_ status: PayCycleStatus) -> Color {
        switch status {
        case .onTrack: return Theme.positive
        case .tight: return Theme.warning
        case .short: return Theme.negative
        }
    }

    // MARK: This Month vs Last Month Expenses Comparison Graph

    private func expenseComparisonCard(_ f: Finance, visaTransactions: [MoneyTransaction]) -> some View {
        let comp = FinancialProjectionEngine.monthlyExpenseComparison(
            finance: f,
            visaTransactions: visaTransactions,
            currency: currency
        )
        let activeDay = min(comp.totalDaysInCycle, max(1, scrubbedComparisonDay ?? comp.currentDayNumber))
        let thisPt = comp.thisMonthPoints.first(where: { $0.dayNumber == activeDay })
        let lastPt = comp.allLastMonthPoints.first(where: { $0.dayNumber == activeDay })
        let activeThisAmount = thisPt?.cumulativeAmount
        let activeLastAmount = lastPt?.cumulativeAmount ?? comp.lastMonthTotalAtSameDay
        let activeDateLabel = (lastPt?.date ?? f.now).formatted(.dateTime.day().month(.abbreviated))

        let accentColor = Theme.cobalt
        let mutedGrey = Color.secondary.opacity(0.65)
        let maxCurveVal = max(
            comp.thisMonthPoints.map(\.cumulativeAmount).max() ?? 0,
            comp.allLastMonthPoints.map(\.cumulativeAmount).max() ?? 0
        )
        let yTop = max(maxCurveVal * 1.12, 10)
        let startLabel = comp.cycleStartDate.formatted(.dateTime.day().month(.abbreviated))
        let endLabel = comp.cycleEndDate.formatted(.dateTime.day().month(.abbreviated))
        let midLabel = scrubbedComparisonDay != nil
            ? activeDateLabel
            : (comp.currentDayNumber > 2 && comp.currentDayNumber < comp.totalDaysInCycle - 1 ? "Today" : "")

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Expenses Pace")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(scrubbedComparisonDay != nil ? "Day \(activeDay) · \(activeDateLabel)" : "Day \(comp.currentDayNumber) of \(comp.totalDaysInCycle)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.secondaryInk)
            }

            Text(comp.headline)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 8, height: 8)
                        Text("This Month")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                    Text(activeThisAmount.map { Money.format($0, currency) } ?? "—")
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(activeThisAmount != nil ? accentColor : Theme.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(mutedGrey)
                            .frame(width: 8, height: 8)
                        Text("Last Month")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    Text(Money.format(activeLastAmount, currency))
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !comp.hasAnyData {
                Text("Start recording or importing expenses to compare your monthly spending curve against last cycle.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryInk)
                    .padding(.vertical, 16)
            } else {
                Chart {
                    // Subtle dotted X-axis baseline markers
                    ForEach(1...comp.totalDaysInCycle, id: \.self) { d in
                        PointMark(
                            x: .value("Day", d),
                            y: .value("Base", 0)
                        )
                        .symbolSize(d == 1 || d == activeDay || d == comp.totalDaysInCycle ? 14 : 6)
                        .foregroundStyle(Color.secondary.opacity(d == activeDay ? 0.6 : 0.25))
                    }

                    // Last Month cumulative curve up to current/scrubbed point (solid grey)
                    ForEach(comp.lastMonthUpToTodayPoints) { pt in
                        LineMark(
                            x: .value("Day", pt.dayNumber),
                            y: .value("LastMonth", pt.cumulativeAmount),
                            series: .value("Series", "LastMonthSolid")
                        )
                        .foregroundStyle(mutedGrey)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.catmullRom)
                    }

                    // Remainder of Last Month after today (dashed dimmer grey)
                    ForEach(comp.lastMonthAfterTodayPoints) { pt in
                        LineMark(
                            x: .value("Day", pt.dayNumber),
                            y: .value("LastMonthTail", pt.cumulativeAmount),
                            series: .value("Series", "LastMonthTail")
                        )
                        .foregroundStyle(Color.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [4, 3]))
                        .interpolationMethod(.catmullRom)
                    }

                    // This Month cumulative curve so far (solid cobalt accent)
                    ForEach(comp.thisMonthPoints) { pt in
                        LineMark(
                            x: .value("Day", pt.dayNumber),
                            y: .value("ThisMonth", pt.cumulativeAmount),
                            series: .value("Series", "ThisMonth")
                        )
                        .foregroundStyle(accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.catmullRom)
                    }

                    // Vertical reference line + dots at Today (or scrubbed day)
                    RuleMark(x: .value("Marker", activeDay))
                        .foregroundStyle(Color.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1.4))

                    if let lPt = lastPt {
                        PointMark(
                            x: .value("Marker", activeDay),
                            y: .value("Last", lPt.cumulativeAmount)
                        )
                        .symbolSize(55)
                        .foregroundStyle(Color.secondary)
                    }

                    if let tPt = thisPt {
                        PointMark(
                            x: .value("Marker", activeDay),
                            y: .value("This", tPt.cumulativeAmount)
                        )
                        .symbolSize(65)
                        .foregroundStyle(accentColor)
                    }
                }
                .chartXScale(domain: 1...max(2, comp.totalDaysInCycle))
                .chartYScale(domain: 0...yTop)
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard let plotAnchor = proxy.plotFrame else { return }
                                        let plotFrame = geo[plotAnchor]
                                        let relX = value.location.x - plotFrame.origin.x
                                        guard relX >= 0, relX <= plotFrame.width,
                                              let dayFloat: Double = proxy.value(atX: relX) else { return }
                                        let snapped = min(comp.totalDaysInCycle, max(1, Int(dayFloat.rounded())))
                                        scrubbedComparisonDay = snapped
                                    }
                                    .onEnded { _ in
                                        scrubbedComparisonDay = nil
                                    }
                            )
                    }
                }
                .frame(height: 155)

                HStack {
                    Text(startLabel)
                    Spacer()
                    if !midLabel.isEmpty {
                        Text(midLabel)
                            .fontWeight(.semibold)
                            .foregroundStyle(scrubbedComparisonDay != nil ? accentColor : Theme.secondaryInk)
                        Spacer()
                    }
                    Text(endLabel)
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.secondaryInk)
            }
        }
        .card()
    }

    private func miniStat(_ label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Theme.secondaryInk)
                .lineLimit(1)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Interactive Projection Graph with Actual vs Projected & Event Markers

    private func projectionGraphCard(
        _ p: FinancialProjectionResult,
        graphGroups: [FinancialEventGroup],
        buyNowVerdict: BuyNowQuickVerdict?
    ) -> some View {
        let previewDrop = buyNowVerdict?.amount ?? 0
        let hasPreview = previewDrop > 0.0005
        let markerGroups = Array(graphGroups.prefix(24))
        let activeDate = selectedDate ?? pinnedDate
        let scrubbedPoint: ProjectionTimelinePoint? = {
            guard let sel = activeDate else { return nil }
            let all = p.actualPoints + p.projectedPoints
            return all.min(by: { abs($0.date.timeIntervalSince(sel)) < abs($1.date.timeIntervalSince(sel)) })
        }()
        let hoveredGroups: [FinancialEventGroup] = {
            if selectedDate == nil,
               let pid = pinnedGroupID,
               let pinned = markerGroups.first(where: { $0.id == pid }) {
                let sameDay = markerGroups.filter {
                    abs($0.bucketDate.timeIntervalSince(pinned.bucketDate)) <= 0.6 * 86_400
                }
                return [pinned] + sameDay.filter { $0.id != pinned.id }
            }
            guard let sel = activeDate else { return [] }
            let tolerance: TimeInterval = (p.period == .oneMonth ? 1.5 : 4.0) * 86_400
            let nearby = markerGroups.filter { abs($0.bucketDate.timeIntervalSince(sel)) <= tolerance }
            guard let nearest = nearby.min(by: { abs($0.bucketDate.timeIntervalSince(sel)) < abs($1.bucketDate.timeIntervalSince(sel)) }) else {
                return []
            }
            return nearby.filter { abs($0.bucketDate.timeIntervalSince(nearest.bucketDate)) <= 0.6 * 86_400 }
        }()
        let hoveredPrimary = hoveredGroups.first

        let allPoints = p.actualPoints + p.projectedPoints
        let baseMinCandidates = allPoints.flatMap { [$0.balance, $0.bandLow, $0.bandHigh] }
        let previewMinCandidates = hasPreview
            ? p.projectedPoints.flatMap { [$0.balance - previewDrop, $0.bandLow - previewDrop] }
            : []
        let rawYMin = (baseMinCandidates + previewMinCandidates).min() ?? 0
        let rawYMax = baseMinCandidates.max() ?? 100
        let rawSpread = rawYMax - rawYMin
        let minPad = max(10.0, max(abs(rawYMax), abs(rawYMin)) * 0.08)
        let includeZero = rawYMin <= 0 || (rawSpread > 1 && rawYMin < (rawYMax * 0.25))
        let baseMin = includeZero ? min(0, rawYMin) : (rawSpread < minPad ? rawYMin - minPad * 0.5 : rawYMin)
        let baseMax = rawSpread < minPad ? max(rawYMax + minPad * 0.5, baseMin + minPad) : max(rawYMax, baseMin + 1)
        let ySpan = max(1.0, baseMax - baseMin)
        let yMin = baseMin - ySpan * 0.08
        let yMax = baseMax + ySpan * 0.22

        let minChartDate = p.actualPoints.first?.date ?? p.projectedPoints.first?.date ?? p.now
        let maxChartDate = p.horizonEnd > minChartDate
            ? p.horizonEnd
            : (Calendar.current.date(byAdding: .day, value: 1, to: minChartDate) ?? p.horizonEnd)

        let isSalaryStartPoint: Bool = {
            guard let pt = scrubbedPoint, pt.isActual, p.actualPoints.count >= 2 else { return false }
            return pt.id == p.actualPoints[0].id
                && Calendar.current.isDate(p.actualPoints[0].date, inSameDayAs: p.actualPoints[1].date)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Balance Projection")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Spacer()
                if let pt = scrubbedPoint {
                    let prefix = isSalaryStartPoint ? "Start" : (pt.isActual ? "Actual" : "Projected")
                    Text("\(prefix) · \(pt.date.formatted(.dateTime.day().month(.abbreviated)))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(pt.isActual ? Theme.secondaryInk : Theme.cobalt)
                        .lineLimit(1)
                }
            }

            ZStack(alignment: .leading) {
                if let pt = scrubbedPoint {
                    let drop = pt.isActual ? 0 : previewDrop
                    let shownBalance = pt.balance - drop
                    let shownExpected = pt.expectedWithVariable - drop
                    let shownLow = pt.bandLow - drop
                    let shownHigh = pt.bandHigh - drop
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isSalaryStartPoint ? "Starting Balance" : (pt.isActual ? "Actual Balance" : (hasPreview ? "After Buy Now" : "Committed")))
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                            Text(Money.format(shownBalance, currency))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(shownBalance < 0 ? Theme.negative : (hasPreview && !pt.isActual ? (buyNowVerdict?.status.color ?? Theme.ink) : Theme.ink))
                                .lineLimit(1)
                        }
                        if !pt.isActual && p.hasVariableBand {
                            Divider().frame(height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Expected w/ spending")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.secondaryInk)
                                Text(Money.format(shownExpected, currency))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(shownExpected < 0 ? Theme.negative : Theme.cobalt)
                                    .lineLimit(1)
                            }
                            if abs(shownHigh - shownLow) > 0.01 {
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Range")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.secondaryInk)
                                    HStack(spacing: 0) {
                                        Text(Money.shortSigned(shownLow))
                                            .foregroundStyle(shownLow.rounded() < 0 ? Theme.negative : Theme.secondaryInk)
                                        Text("–")
                                            .foregroundStyle(Theme.secondaryInk)
                                        Text(Money.shortSigned(shownHigh))
                                            .foregroundStyle(shownHigh.rounded() < 0 ? Theme.negative : Theme.secondaryInk)
                                    }
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .lineLimit(1)
                                }
                            }
                        } else {
                            Spacer()
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(Theme.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if let hovered = hoveredPrimary {
                    let eventNames = hoveredGroups
                        .flatMap(\.events)
                        .map(\.title)
                    let displayName = eventNames.isEmpty ? hovered.title : eventNames.prefix(3).joined(separator: ", ")
                    HStack(spacing: 6) {
                        Image(systemName: hovered.symbol)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(eventColor(hovered.primaryKind))
                        Text("\(displayName) · \(hovered.dateLabel)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.cobalt)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(Theme.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Current Balance")
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                            Text(Money.format(p.startingBalance, currency))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(p.startingBalance < 0 ? Theme.negative : Theme.ink)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if let v = buyNowVerdict {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("After Buy Now")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.secondaryInk)
                                Text(Money.format(v.expectedAfter, currency))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(v.status.color)
                                    .lineLimit(1)
                            }
                        } else {
                            Text(p.hasSufficientData ? "Drag chart to inspect" : "More history needed")
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(Theme.track.opacity(0.32), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .frame(height: 50)

            if !hoveredGroups.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(hoveredGroups) { grp in
                            let itemNames = grp.events.map(\.title).joined(separator: " · ")
                            Button {
                                selectedGroup = grp
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: grp.symbol)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(eventColor(grp.primaryKind))
                                    Text(itemNames.isEmpty ? grp.title : itemNames)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.ink)
                                        .lineLimit(1)
                                    if grp.totalAmount > 0 {
                                        Text(Money.format(grp.totalSignedImpact != 0 ? grp.totalSignedImpact : grp.totalAmount, currency, signed: grp.totalSignedImpact != 0))
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(grp.totalSignedImpact > 0 ? Theme.positive : Theme.negative)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    (pinnedGroupID == grp.id ? Theme.cobalt.opacity(0.16) : Theme.track.opacity(0.65)),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if selectedDate == nil, pinnedGroupID != nil, let primary = hoveredPrimary {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(primary.events.prefix(3)) { ev in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("• \(ev.title)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(Money.format(ev.signedImpact != 0 ? ev.signedImpact : ev.amount, currency, signed: ev.signedImpact != 0))
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(ev.signedImpact > 0 ? Theme.positive : Theme.negative)
                            }
                            Text(ev.explanation)
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .background(Theme.track.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if !p.hasSufficientData {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.title2)
                        .foregroundStyle(Theme.secondaryInk)
                    Text("Waiting for more data")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.ink)
                    Text("Add at least 7 days of transactions, bills, or savings goals to see your projected balance.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryInk)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
            } else {
                Chart {
                    // Actual balance line (solid)
                    ForEach(p.actualPoints) { pt in
                        LineMark(
                            x: .value("Date", pt.date),
                            y: .value("Balance", pt.balance),
                            series: .value("Series", "Actual")
                        )
                        .foregroundStyle(Theme.ink)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.monotone)
                    }

                    // Shaded variable spending band (25th-75th percentile, weekday-aware) when sufficient history exists
                    if p.hasVariableBand {
                        ForEach(p.projectedPoints) { pt in
                            AreaMark(
                                x: .value("Date", pt.date),
                                yStart: .value("BandLow", max(yMin, min(yMax, pt.bandLow))),
                                yEnd: .value("BandHigh", max(yMin, min(yMax, pt.bandHigh))),
                                series: .value("AreaSeries", "VarBand")
                            )
                            .foregroundStyle(Theme.cobalt.opacity(0.14))
                            .interpolationMethod(.monotone)

                            LineMark(
                                x: .value("Date", pt.date),
                                y: .value("ExpectedVariable", pt.expectedWithVariable),
                                series: .value("Series", "ExpectedVariable")
                            )
                            .foregroundStyle(Theme.cobalt.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [2, 3]))
                            .interpolationMethod(.monotone)
                        }
                    }

                    // Committed projected balance area + shortfall zone + dashed line
                    ForEach(p.projectedPoints) { pt in
                        if !p.hasVariableBand {
                            let fillFloor = max(0, yMin)
                            let fillCeiling = max(fillFloor, min(yMax, pt.balance))
                            AreaMark(
                                x: .value("Date", pt.date),
                                yStart: .value("CommittedStart", fillFloor),
                                yEnd: .value("CommittedEnd", fillCeiling),
                                series: .value("AreaSeries", "CommittedFill")
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Theme.cobalt.opacity(0.20), Theme.cobalt.opacity(0.01)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .interpolationMethod(.monotone)
                        }

                        if p.lowestBalance < 0 {
                            AreaMark(
                                x: .value("Date", pt.date),
                                yStart: .value("DeficitStart", max(yMin, min(0, pt.balance))),
                                yEnd: .value("DeficitEnd", min(yMax, 0)),
                                series: .value("AreaSeries", "ShortfallZone")
                            )
                            .foregroundStyle(Theme.negative.opacity(0.16))
                            .interpolationMethod(.monotone)
                        }

                        LineMark(
                            x: .value("Date", pt.date),
                            y: .value("Balance", pt.balance),
                            series: .value("Series", "Committed")
                        )
                        .foregroundStyle((p.lowestBalance < 0 ? Theme.negative : (p.payCycleStatus == .tight ? Theme.warning : Theme.cobalt)).opacity(hasPreview ? 0.35 : 1.0))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                        .interpolationMethod(.monotone)
                    }

                    // Buy Now? live preview line showing the balance drop across the projection window
                    if let v = buyNowVerdict {
                        ForEach(p.projectedPoints) { pt in
                            let previewVal = pt.balance - v.amount
                            LineMark(
                                x: .value("Date", pt.date),
                                y: .value("BuyNowPreview", previewVal),
                                series: .value("Series", "BuyNowPreview")
                            )
                            .foregroundStyle(v.status.color)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, dash: [4, 3]))
                            .interpolationMethod(.monotone)
                        }
                        if let lastPt = p.projectedPoints.last {
                            PointMark(
                                x: .value("Date", lastPt.date),
                                y: .value("BuyNowEnd", lastPt.balance - v.amount)
                            )
                            .symbolSize(55)
                            .foregroundStyle(v.status.color)
                        }
                    }

                    // Today divider kept strictly inside the chart plot so it never overlaps the header
                    let todayMarker = Calendar.current.startOfDay(for: p.now)
                    if todayMarker >= minChartDate && todayMarker < maxChartDate {
                        RuleMark(x: .value("Today", todayMarker))
                            .foregroundStyle(Theme.secondaryInk.opacity(0.38))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        if scrubbedPoint == nil {
                            PointMark(x: .value("Today", todayMarker), y: .value("TodayTop", yMax))
                                .symbolSize(0)
                                .annotation(position: .bottom, spacing: 2, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                                    Text("Today")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Theme.secondaryInk)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Theme.track.opacity(0.9), in: Capsule())
                                }
                        }
                    }

                    // Visible zero line scaled to the cycle
                    if yMin <= 0 {
                        RuleMark(y: .value("Zero", 0))
                            .foregroundStyle(Theme.negative.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }

                    // Separate category icons plotted on the projected curve (daily obligations & holidays)
                    ForEach(markerGroups) { grp in
                        let isHighlighted = hoveredGroups.contains(where: { $0.id == grp.id })
                        if let nearest = p.projectedPoints.min(by: { abs($0.date.timeIntervalSince(grp.bucketDate)) < abs($1.date.timeIntervalSince(grp.bucketDate)) }) {
                            PointMark(
                                x: .value("Date", grp.bucketDate),
                                y: .value("Balance", nearest.balance)
                            )
                            .symbol {
                                ZStack {
                                    Circle()
                                        .fill(eventColor(grp.primaryKind))
                                        .frame(width: isHighlighted ? 26 : 22, height: isHighlighted ? 26 : 22)
                                        .overlay(
                                            Circle().stroke(Color.white.opacity(isHighlighted ? 0.95 : 0), lineWidth: 2)
                                        )
                                        .shadow(color: .black.opacity(isHighlighted ? 0.28 : 0.15), radius: isHighlighted ? 4 : 2, y: 1)
                                    Image(systemName: grp.symbol)
                                        .font(.system(size: isHighlighted ? 11 : 10, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                                .animation(.snappy(duration: 0.16), value: isHighlighted)
                            }
                        }
                    }

                    if let pt = scrubbedPoint {
                        let dotY = pt.isActual ? pt.balance : (pt.balance - previewDrop)
                        let dotColor = (hasPreview && !pt.isActual) ? (buyNowVerdict?.status.color ?? Theme.cobalt) : Theme.cobalt
                        RuleMark(x: .value("Selected", pt.date))
                            .foregroundStyle(dotColor.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1.4))
                        PointMark(x: .value("Selected", pt.date), y: .value("Balance", dotY))
                            .symbolSize(75)
                            .foregroundStyle(dotColor)
                    }
                }
                .chartXScale(domain: minChartDate...maxChartDate)
                .chartYScale(domain: yMin...yMax)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard let plotAnchor = proxy.plotFrame else { return }
                                        let plotFrame = geo[plotAnchor]
                                        let relX = value.location.x - plotFrame.origin.x
                                        guard relX >= 0, relX <= plotFrame.width,
                                              let draggedDate: Date = proxy.value(atX: relX) else { return }
                                        pinnedGroupID = nil
                                        pinnedDate = nil
                                        selectedDate = draggedDate
                                    }
                                    .onEnded { value in
                                        let travel = hypot(value.translation.width, value.translation.height)
                                        if travel < 12, let plotAnchor = proxy.plotFrame {
                                            let plotFrame = geo[plotAnchor]
                                            let tapX = value.location.x - plotFrame.origin.x
                                            let tapY = value.location.y - plotFrame.origin.y

                                            var bestMatch: (group: FinancialEventGroup, distance: CGFloat)? = nil
                                            for grp in markerGroups {
                                                guard let nearest = p.projectedPoints.min(by: {
                                                    abs($0.date.timeIntervalSince(grp.bucketDate)) < abs($1.date.timeIntervalSince(grp.bucketDate))
                                                }),
                                                let pos = proxy.position(for: (x: grp.bucketDate, y: nearest.balance)) else {
                                                    continue
                                                }
                                                let dist = hypot(tapX - pos.x, tapY - pos.y)
                                                if dist <= 30, bestMatch == nil || dist < bestMatch!.distance {
                                                    bestMatch = (grp, dist)
                                                }
                                            }

                                            if let hit = bestMatch?.group {
                                                pinnedGroupID = hit.id
                                                pinnedDate = hit.bucketDate
                                                selectedDate = nil
                                                return
                                            }
                                        }
                                        selectedDate = nil
                                    }
                            )
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(Theme.track)
                        AxisValueLabel {
                            if let d = value.as(Date.self) {
                                Text(d.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine().foregroundStyle(Theme.track)
                        AxisValueLabel {
                            if let d = v.as(Double.self) {
                                Text(Money.shortSigned(d))
                            }
                        }
                    }
                }
                .chartPlotStyle { plot in
                    plot.clipped()
                }
                .frame(height: 235)
                .clipped()

                // Legend distinguishing Actual, Committed, and Variable Band
                HStack(spacing: 12) {
                    HStack(spacing: 5) {
                        Capsule().fill(Theme.ink).frame(width: 14, height: 3)
                        Text("Actual").font(.caption2).foregroundStyle(Theme.secondaryInk)
                    }
                    HStack(spacing: 5) {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 2))
                            path.addLine(to: CGPoint(x: 16, y: 2))
                        }
                        .stroke(
                            p.lowestBalance < 0 ? Theme.negative : (p.payCycleStatus == .tight ? Theme.warning : Theme.cobalt),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [4, 3])
                        )
                        .frame(width: 16, height: 4)
                        Text("Committed").font(.caption2).foregroundStyle(Theme.secondaryInk)
                    }
                    if p.hasVariableBand {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(Theme.cobalt.opacity(0.25)).frame(width: 12, height: 8)
                            Text("Var. band").font(.caption2).foregroundStyle(Theme.secondaryInk)
                        }
                    }
                    if let v = buyNowVerdict {
                        HStack(spacing: 5) {
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: 2))
                                path.addLine(to: CGPoint(x: 16, y: 2))
                            }
                            .stroke(v.status.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [3, 2.5]))
                            .frame(width: 16, height: 4)
                            Text("Buy Now").font(.caption2).foregroundStyle(v.status.color)
                        }
                    }
                    Spacer()
                }
            }
        }
        .card()
    }

    // MARK: Interactive Upcoming Financial Events List

    private func upcomingEventsCard(_ p: FinancialProjectionResult, eventGroups: [FinancialEventGroup]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Upcoming Financial Events")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Remaining obligations grouped per day")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                }
                Spacer()
                Text("\(eventGroups.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryInk)
            }

            if eventGroups.isEmpty {
                Text("No scheduled bills, installments, or upcoming events found for this account in this period.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryInk)
            } else {
                ForEach(eventGroups.prefix(15)) { grp in
                    let groupIDs = grp.events.map(\.id)
                    let isGroupPaused = !groupIDs.isEmpty && groupIDs.allSatisfy { excludedEventIDs.contains($0) }
                    HStack(spacing: 10) {
                        Button {
                            selectedGroup = grp
                        } label: {
                            HStack(spacing: 10) {
                                IconBadge(symbol: grp.symbol, color: isGroupPaused ? Theme.secondaryInk : eventColor(grp.primaryKind), size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(grp.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isGroupPaused ? Theme.secondaryInk : Theme.ink)
                                            .strikethrough(isGroupPaused)
                                            .lineLimit(1)
                                        if grp.events.count > 1 {
                                            Text("\(grp.events.count)")
                                                .font(.caption2.weight(.bold).monospacedDigit())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Theme.track, in: Capsule())
                                                .foregroundStyle(Theme.secondaryInk)
                                        }
                                        if isGroupPaused {
                                            Text("Paused")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Theme.track, in: Capsule())
                                                .foregroundStyle(Theme.secondaryInk)
                                        }
                                    }
                                    Text(grp.dateLabel)
                                        .font(.caption2)
                                        .foregroundStyle(Theme.secondaryInk)
                                }
                                Spacer()
                                if grp.totalAmount > 0 {
                                    Text(Money.format(grp.totalSignedImpact != 0 ? grp.totalSignedImpact : grp.totalAmount, currency, signed: grp.totalSignedImpact != 0))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(isGroupPaused ? Theme.secondaryInk : (grp.totalSignedImpact > 0 ? Theme.positive : Theme.ink))
                                        .strikethrough(isGroupPaused)
                                } else {
                                    Text("Plan")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.secondaryInk)
                                }
                            }
                            .opacity(isGroupPaused ? 0.65 : 1.0)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if grp.totalSignedImpact != 0 {
                            Button {
                                withAnimation(.snappy) {
                                    if isGroupPaused {
                                        for id in groupIDs { excludedEventIDs.remove(id) }
                                    } else {
                                        for id in groupIDs { excludedEventIDs.insert(id) }
                                    }
                                }
                            } label: {
                                Image(systemName: isGroupPaused ? "eye.slash" : "eye")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(isGroupPaused ? Theme.secondaryInk : Theme.cobalt)
                                    .padding(6)
                                    .background(Theme.track.opacity(0.55), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isGroupPaused ? "Include in forecast" : "Pause in forecast")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .card()
    }

    private func assumptionsCard(_ p: FinancialProjectionResult) -> some View {
        DisclosureGroup("Forecast Assumptions & Data Notes") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(p.assumptions, id: \.self) { a in
                    Label(a, systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryInk)
                }
                ForEach(p.missingData, id: \.self) { m in
                    Label(m, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.ink)
        .card()
    }

    private func eventColor(_ kind: ProjectionEventKind) -> Color {
        switch kind {
        case .expectedIncome: return Theme.positive
        case .upcomingBill, .loanInstallment, .scheduledExpense: return Theme.negative
        case .plannedSavings, .goalDeadline: return Theme.cobalt
        case .recurringExpense: return Theme.warning
        case .seasonalRamadan, .seasonalEid: return Color(hex: 0x8B5CF6)
        }
    }
}

// MARK: - Grouped Event Detail Sheet

private struct ProjectionEventGroupSheet: View {
    let group: FinancialEventGroup
    let currency: String
    @Binding var excludedEventIDs: Set<String>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Category", value: group.title)
                    LabeledContent(group.isWeeklyBucket ? "Week" : "Date", value: group.dateLabel)
                    LabeledContent("Events", value: "\(group.events.count)")
                    if group.totalAmount > 0 {
                        LabeledContent("Total Impact") {
                            Text(Money.format(group.totalSignedImpact != 0 ? group.totalSignedImpact : group.totalAmount, currency, signed: group.totalSignedImpact != 0))
                                .fontWeight(.semibold)
                                .foregroundStyle(group.totalSignedImpact > 0 ? Theme.positive : Theme.negative)
                        }
                    }
                }
                Section("Included Events (What-If Toggle)") {
                    ForEach(group.events) { ev in
                        let isPaused = excludedEventIDs.contains(ev.id)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(ev.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isPaused ? Theme.secondaryInk : Theme.ink)
                                    .strikethrough(isPaused)
                                Spacer()
                                if ev.amount > 0 {
                                    Text(Money.format(ev.signedImpact != 0 ? ev.signedImpact : ev.amount, currency, signed: ev.signedImpact != 0))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(isPaused ? Theme.secondaryInk : (ev.signedImpact > 0 ? Theme.positive : Theme.ink))
                                        .strikethrough(isPaused)
                                }
                                if ev.signedImpact != 0 {
                                    Button {
                                        if isPaused {
                                            excludedEventIDs.remove(ev.id)
                                        } else {
                                            excludedEventIDs.insert(ev.id)
                                        }
                                    } label: {
                                        Image(systemName: isPaused ? "eye.slash" : "eye")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(isPaused ? Theme.secondaryInk : Theme.cobalt)
                                            .padding(6)
                                            .background(Theme.track.opacity(0.6), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Text("\(ev.date.formatted(.dateTime.month(.abbreviated).day().year())) · \(ev.kind.title)\(isPaused ? " · Paused in forecast" : "")")
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                            if !ev.explanation.isEmpty {
                                Text(ev.explanation)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle(group.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Event Detail Sheet

private struct ProjectionEventDetailSheet: View {
    let event: FinancialProjectionEvent
    let currency: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Event", value: event.title)
                    LabeledContent("Type", value: event.kind.title)
                    LabeledContent("Date", value: event.date.formatted(date: .complete, time: .omitted))
                    if event.amount > 0 {
                        LabeledContent("Amount", value: Money.format(event.amount, currency))
                    }
                    if let acc = event.accountOrCategory {
                        LabeledContent("Account / Category", value: acc)
                    }
                    LabeledContent("Projection Effect") {
                        if event.signedImpact > 0 {
                            Text("Increases balance by \(Money.format(event.signedImpact, currency))")
                                .foregroundStyle(Theme.positive)
                        } else if event.signedImpact < 0 {
                            Text("Reduces balance by \(Money.format(abs(event.signedImpact), currency))")
                                .foregroundStyle(Theme.negative)
                        } else {
                            Text("Informational / planning marker")
                                .foregroundStyle(Theme.secondaryInk)
                        }
                    }
                }
                Section("Explanation") {
                    Text(event.explanation)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Event Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Buy Now? Purchase Simulation (Sub-feature inside Time Machine)

struct BuyNowSimulationView: View {
    var initialAmount: Double = 0
    var initialName: String = ""

    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"

    @State private var amountText = ""
    @State private var purchaseName = ""
    @State private var purchaseDate = Date()
    @State private var selectedCategory: SpendCategory = .shopping
    @State private var aiRecommendation: String? = nil
    @State private var loadingAI = false
    @State private var initialized = false

    private var parsedAmount: Double {
        max(0, Money.parse(amountText) ?? 0)
    }

    var body: some View {
        let f = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let simulation: BuyNowSimulationResult? = parsedAmount > 0
            ? FinancialProjectionEngine.simulateBuyNow(
                input: BuyNowSimulationInput(amount: parsedAmount, name: purchaseName, date: purchaseDate, category: selectedCategory),
                finance: f,
                currency: currency
            )
            : nil

        ScrollView {
            VStack(spacing: 16) {
                // Inputs Card
                VStack(alignment: .leading, spacing: 12) {
                    Text("Hypothetical Purchase")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)

                    HStack {
                        Text("Amount (\(Money.symbol(currency)))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                        TextField("0.000", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .frame(width: 140)
                    }
                    Divider()
                    TextField("Purchase name (optional)", text: $purchaseName)
                        .font(.subheadline)
                    Divider()
                    DatePicker("Purchase date", selection: $purchaseDate, displayedComponents: .date)
                        .font(.subheadline)
                    Divider()
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(SpendCategory.expenseCases) { cat in
                            Text(cat.title).tag(cat)
                        }
                    }
                    .font(.subheadline)
                }
                .card()

                if let sim = simulation {
                    // Overall Status Banner
                    HStack(spacing: 12) {
                        IconBadge(symbol: sim.overallStatus.symbol, color: sim.overallStatus.color, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sim.overallStatus.title)
                                .font(.headline)
                                .foregroundStyle(sim.overallStatus.color)
                            Text(sim.summaryReason)
                                .font(.caption)
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                    .card()

                    // 4 Analysis Pillars (strict Current -> After Purchase format, NO separate Impact line)
                    pillarCard(
                        title: "SAFE TO SPEND",
                        comparison: "Current: \(Money.format(sim.safeToSpend.before, currency)) → After Purchase: \(Money.format(sim.safeToSpend.after, currency))",
                        status: sim.safeToSpend.status,
                        explanation: sim.safeToSpend.explanation
                    )

                    pillarCard(
                        title: "SAVING GOALS",
                        comparison: sim.savingGoals.totalTarget > 0
                            ? "Current: \(Int((sim.savingGoals.currentProgress * 100).rounded()))% → After Purchase: \(Int((sim.savingGoals.projectedProgress * 100).rounded()))%"
                            : "Current: No active goals",
                        status: sim.savingGoals.status,
                        explanation: sim.savingGoals.explanation
                    )

                    pillarCard(
                        title: "BUDGET · \(sim.budget.categoryTitle.uppercased())",
                        comparison: sim.budget.hasBudgetConfigured
                            ? "Current: \(Money.format(sim.budget.beforeRemaining, currency)) → After Purchase: \(Money.format(sim.budget.afterRemaining, currency))"
                            : "No budget configured",
                        status: sim.budget.status,
                        explanation: sim.budget.explanation
                    )

                    pillarCard(
                        title: "BILLS & INSTALLMENTS",
                        comparison: sim.bills.billsCovered && sim.bills.loansCovered && !sim.bills.createsCashShortfall
                            ? "Upcoming bills & installments remain covered"
                            : "Cash shortfall risk detected",
                        status: sim.bills.status,
                        explanation: sim.bills.explanation
                    )

                    // Recommendations Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("FALAK Recommendation", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.cobalt)
                            Spacer()
                            if loadingAI { ProgressView().scaleEffect(0.7) }
                        }
                        if let aiRec = aiRecommendation {
                            Text(aiRec)
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink)
                        } else {
                            ForEach(sim.recommendations, id: \.self) { rec in
                                Text("• \(rec)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                            }
                        }
                    }
                    .card()

                    Text("Simulation only — no transaction is created and your balances stay untouched.")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    ContentUnavailableView(
                        "Enter a Purchase Amount",
                        systemImage: "cart.badge.questionmark",
                        description: Text("See how a hypothetical purchase affects your Safe to Spend, goals, budgets, and upcoming bills.")
                    )
                    .padding(.top, 24)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .canvasBackground()
        .navigationTitle("Buy Now?")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if initialAmount > 0 {
                amountText = Money.number(initialAmount, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
            }
            if !initialName.isEmpty {
                purchaseName = initialName
            }
        }
        .task(id: "\(parsedAmount)-\(purchaseName)-\(selectedCategory.rawValue)") {
            aiRecommendation = nil
            guard let sim = simulation, GeminiAccount.isConfigured else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            loadingAI = true
            aiRecommendation = await InsightsAIService.generateBuyNowRecommendation(simulation: sim, currency: currency)
            loadingAI = false
        }
    }

    private func pillarCard(title: String, comparison: String, status: SimulationStatus, explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondaryInk)
                Spacer()
                Circle()
                    .fill(status.color)
                    .frame(width: 9, height: 9)
            }
            Text(comparison)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
            Text(explanation)
                .font(.caption)
                .foregroundStyle(Theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14)
    }
}

// MARK: - Saving Goal Simulation (Sub-feature inside Time Machine)

struct SavingGoalSimulationView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"

    @State private var goalName = ""
    @State private var targetText = ""
    @State private var savedText = ""
    @State private var selectedPreset: SavingGoalPeriodPreset? = nil
    @State private var customDate = Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now
    @State private var showCreateConfirmation = false
    @State private var aiAdvice: String? = nil

    private var parsedTarget: Double { max(0, Money.parse(targetText) ?? 0) }
    private var parsedSaved: Double { max(0, Money.parse(savedText) ?? 0) }

    private var resolvedTargetDate: Date? {
        guard let preset = selectedPreset else { return nil }
        if let months = preset.months {
            return Calendar.current.date(byAdding: .month, value: months, to: .now)
        }
        return customDate
    }

    var body: some View {
        let f = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let simulation: SavingGoalSimulationResult? = {
            guard parsedTarget > 0, let tDate = resolvedTargetDate else { return nil }
            return FinancialProjectionEngine.simulateSavingGoal(
                input: SavingGoalSimulationInput(name: goalName, targetAmount: parsedTarget, currentSaved: parsedSaved, targetDate: tDate),
                finance: f,
                currency: currency
            )
        }()

        ScrollView {
            VStack(spacing: 16) {
                // Goal Inputs
                VStack(alignment: .leading, spacing: 12) {
                    Text("Simulate a Savings Goal")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)

                    TextField("Goal name (e.g. Emergency Fund, Car)", text: $goalName)
                        .font(.subheadline)
                    Divider()
                    HStack {
                        Text("Target amount")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                        TextField("0.000", text: $targetText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .frame(width: 130)
                    }
                    Divider()
                    HStack {
                        Text("Current saved (optional)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                        TextField("0.000", text: $savedText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.subheadline.monospacedDigit())
                            .frame(width: 130)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Saving Period (Required)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selectedPreset == nil ? Theme.warning : Theme.secondaryInk)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(SavingGoalPeriodPreset.allCases) { preset in
                                    let active = selectedPreset == preset
                                    Button {
                                        withAnimation(.snappy) { selectedPreset = preset }
                                    } label: {
                                        Text(preset.rawValue)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(active ? Theme.cobalt : Theme.track.opacity(0.7), in: Capsule())
                                            .foregroundStyle(active ? .white : Theme.ink)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if selectedPreset == .customDate {
                            DatePicker(
                                "Target date",
                                selection: $customDate,
                                in: (Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now)...,
                                displayedComponents: .date
                            )
                            .font(.subheadline)
                        }
                    }
                }
                .card()

                if let sim = simulation {
                    // Automatic Calculation Summary
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            IconBadge(symbol: sim.overallStatus.symbol, color: sim.overallStatus.color, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sim.isAchievable ? (sim.isSustainable ? "Achievable & Sustainable" : "Achievable (Tight)") : "Needs Adjustment")
                                    .font(.headline)
                                    .foregroundStyle(sim.overallStatus.color)
                                Text(sim.summaryReason)
                                    .font(.caption)
                                    .foregroundStyle(Theme.ink)
                            }
                            Spacer()
                        }

                        Divider()

                        HStack(spacing: 12) {
                            metricBox("Remaining", Money.format(sim.remainingAmount, currency))
                            metricBox("Required / mo", Money.format(sim.requiredMonthlyContribution, currency))
                            metricBox("Required / wk", Money.format(sim.requiredWeeklyContribution, currency))
                        }

                        HStack {
                            Text("Expected completion")
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryInk)
                            Spacer()
                            Text(sim.expectedCompletionDate.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                    .card()

                    // 4-Pillar Evaluation
                    goalPillar("SAFE TO SPEND", status: sim.safeToSpendStatus, detail: "Current: \(Money.format(sim.safeToSpendBeforeMonthly, currency)) → After Saving: \(Money.format(sim.safeToSpendAfterMonthly, currency))", explanation: sim.safeToSpendExplanation)
                    goalPillar("SAVING GOALS", status: sim.goalsStatus, detail: "Current: \(Int((sim.currentProgress * 100).rounded()))% → Projected: \(Int((sim.projectedProgressAtTargetDate * 100).rounded()))%", explanation: sim.goalsExplanation)
                    goalPillar("BUDGET", status: sim.budgetStatus, detail: "Current: \(Money.format(sim.budgetRemainingBefore, currency)) → After Saving: \(Money.format(sim.budgetRemainingAfter, currency))", explanation: sim.budgetExplanation)
                    goalPillar("BILLS & INSTALLMENTS", status: sim.billsStatus, detail: sim.billsCovered && sim.loansCovered ? "Covered" : "At risk", explanation: sim.billsExplanation)

                    // Smart Suggestions
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Smart Suggestions", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.cobalt)
                        if let advice = aiAdvice {
                            Text(advice).font(.subheadline).foregroundStyle(Theme.ink)
                        }
                        ForEach(sim.smartSuggestions, id: \.self) { s in
                            Text("• \(s)").font(.caption).foregroundStyle(Theme.secondaryInk)
                        }
                    }
                    .card()

                    // Explicit User Confirmation to Save Real Goal
                    Button {
                        showCreateConfirmation = true
                    } label: {
                        Text("Create Real Savings Goal")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .alert("Create this savings goal?", isPresented: $showCreateConfirmation) {
                        Button("Create Goal") {
                            let finalName = goalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Savings Goal" : goalName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let newGoal = SavingsGoal(
                                name: finalName,
                                symbol: "star.fill",
                                target: parsedTarget,
                                saved: parsedSaved,
                                targetDate: sim.input.targetDate,
                                monthlyCommitment: sim.requiredMonthlyContribution
                            )
                            context.insert(newGoal)
                            try? context.save()
                            Ledger.notifyDataChanged()
                            appState.show("Created \(finalName) goal")
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) { }
                    } message: {
                        Text("Adds \(goalName.isEmpty ? "this goal" : goalName) with a \(Money.format(sim.requiredMonthlyContribution, currency))/mo plan to your Budgets tab.")
                    }
                } else {
                    ContentUnavailableView(
                        "Enter Target & Choose Period",
                        systemImage: "target",
                        description: Text("Enter a target amount and select a saving period or custom date to automatically calculate your monthly saving plan.")
                    )
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .canvasBackground()
        .navigationTitle("Saving Goal")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(parsedTarget)-\(parsedSaved)-\(selectedPreset?.rawValue ?? "")-\(Int(customDate.timeIntervalSinceReferenceDate))") {
            aiAdvice = nil
            guard let sim = simulation, GeminiAccount.isConfigured else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            aiAdvice = await InsightsAIService.generateSavingGoalAdvice(simulation: sim, currency: currency)
        }
    }

    private func metricBox(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(Theme.secondaryInk)
            Text(value).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func goalPillar(_ title: String, status: SimulationStatus, detail: String, explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryInk)
                Spacer()
                Circle().fill(status.color).frame(width: 9, height: 9)
            }
            Text(detail).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
            Text(explanation).font(.caption).foregroundStyle(Theme.secondaryInk).fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14)
    }
}

private struct TimeMachineAccountsSheet: View {
    let accounts: [Account]
    let currency: String
    @Binding var excludedRaw: String
    @Environment(\.dismiss) private var dismiss

    private var effectiveExcludedSet: Set<UUID> {
        let resolvedIDs = Set(FinancialProjectionEngine.resolveTimeMachineAccounts(from: accounts).map(\.id))
        return Set(accounts.map(\.id)).subtracting(resolvedIDs)
    }

    var body: some View {
        let excluded = effectiveExcludedSet
        let bankAccounts = accounts.filter { $0.kind == .bank }
        let otherAssets = accounts.filter { !$0.kind.isLiability && $0.kind != .bank }
        let liabilities = accounts.filter { $0.kind.isLiability }
        let selectedBank = bankAccounts.first { !excluded.contains($0.id) }
        let allNonBanksIncluded = accounts.filter { $0.kind != .bank }.allSatisfy { !excluded.contains($0.id) }
        let isMaxSelected = !accounts.isEmpty && allNonBanksIncluded && (bankAccounts.isEmpty || selectedBank != nil)

        NavigationStack {
            List {
                if !bankAccounts.isEmpty {
                    Section {
                        ForEach(bankAccounts) { account in
                            accountRow(account, excluded: excluded)
                        }
                    } header: {
                        Text("Bank Account")
                    } footer: {
                        if bankAccounts.count > 1 {
                            Text("Select one bank account at a time.")
                        }
                    }
                }
                if !otherAssets.isEmpty {
                    Section("Other Assets") {
                        ForEach(otherAssets) { account in
                            accountRow(account, excluded: excluded)
                        }
                    }
                }
                if !liabilities.isEmpty {
                    Section("Loans & liabilities") {
                        ForEach(liabilities) { account in
                            accountRow(account, excluded: excluded)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Time Machine Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isMaxSelected ? "Clear all" : "Select all") {
                        if isMaxSelected {
                            excludedRaw = AppSettings.setAllTimeMachineExcluded(accounts)
                        } else {
                            excludedRaw = AppSettings.selectDefaultTimeMachineExcluded(accounts, preferredBankID: selectedBank?.id)
                        }
                    }
                    .foregroundStyle(Theme.cobalt)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .onAppear {
            let preferred = UUID(uuidString: UserDefaults.standard.string(forKey: Keys.timeMachineMainAccountID) ?? "")
            let normalized = AppSettings.normalizedTimeMachineExcluded(excludedRaw, accounts: accounts, preferredBankID: preferred)
            if normalized != excludedRaw {
                excludedRaw = normalized
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func accountRow(_ account: Account, excluded: Set<UUID>) -> some View {
        let isIncluded = !excluded.contains(account.id)
        let signed = account.kind.isLiability ? -account.netWorthLiabilityAmount : account.balance
        let baseRaw = excluded.map(\.uuidString).sorted().joined(separator: ",")
        return Button {
            excludedRaw = AppSettings.toggleTimeMachineAccount(account.id, in: baseRaw, accounts: accounts)
        } label: {
            HStack(spacing: 12) {
                AccountIcon(account: account, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                    Text(account.kind == .loan
                        ? "Loan · \(Money.format(account.loanMonthlyInstallment, currency))/mo"
                        : account.kind.title)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryInk)
                }
                Spacer()
                Text(Money.format(signed, currency))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(account.kind.isLiability ? Theme.negative : Theme.secondaryInk)
                Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isIncluded ? Theme.cobalt : Theme.secondaryInk.opacity(0.45))
            }
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
    }
}
