import SwiftUI
import SwiftData

struct BudgetsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query private var accounts: [Account]
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query(sort: \SavingsGoal.createdAt) private var goals: [SavingsGoal]
    @Query private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.cycleStartDay) private var cycleStartDay = 1
    @State private var monthOffset = 0
    @State private var editingBudget: Budget?
    @State private var showNewBudget = false
    @State private var editingGoal: SavingsGoal?
    @State private var showNewGoal = false
    @State private var expandedBudgets: Set<UUID> = []
    @State private var expandedGoals: Set<UUID> = []
    @State private var showMonthStrip = false
    @State private var cachedInterval: DateInterval = Cycle.interval(containing: .now)
    @State private var cachedSpentByCategory: [String: Double] = [:]
    @State private var cachedGoalCycleTotals: [UUID: Double] = [:]
    @State private var cachedGoalAllTimeTotals: [UUID: Double] = [:]
    @State private var cachedGoalTransactions: [UUID: [MoneyTransaction]] = [:]
    @State private var cachedTotalBudget: Double = 0
    @State private var cachedDaysLeft: Int = 0
    @State private var lastSnapshotKey: Int? = nil

    private var snapshotKey: Int {
        var hasher = Hasher()
        hasher.combine(transactions.count)
        hasher.combine(budgets.count)
        hasher.combine(goals.count)
        hasher.combine(monthOffset)
        hasher.combine(cycleStartDay)
        hasher.combine(appState.dataVersion)
        return hasher.finalize()
    }

    private func recomputeSnapshotIfNeeded() {
        let key = snapshotKey
        guard key != lastSnapshotKey else { return }
        let f = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let interval = f.monthInterval(selectedMonth)
        cachedInterval = interval
        cachedSpentByCategory = f.spendingTotalsByCategory(in: interval)
        var cycleTotals: [UUID: Double] = [:]
        var allTimeTotals: [UUID: Double] = [:]
        var txsByGoal: [UUID: [MoneyTransaction]] = [:]
        for tx in transactions where !tx.isPending {
            guard let gid = tx.goalID, tx.amount > 0 else { continue }
            allTimeTotals[gid, default: 0] += tx.amount
            if tx.date >= interval.start && tx.date < interval.end {
                cycleTotals[gid, default: 0] += tx.amount
                txsByGoal[gid, default: []].append(tx)
            }
        }
        cachedGoalCycleTotals = cycleTotals
        cachedGoalAllTimeTotals = allTimeTotals
        cachedGoalTransactions = txsByGoal
        cachedTotalBudget = f.totalBudget
        cachedDaysLeft = f.daysLeftInMonth
        lastSnapshotKey = key
    }

    private var monthStrip: some View {
        let offsets = Array((-2...5).reversed()) // e.g. 5 months back through 2 months ahead
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(offsets, id: \.self) { offset in
                        let date = Calendar.current.date(byAdding: .month, value: -offset, to: .now) ?? .now
                        let isSelected = offset == monthOffset
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                monthOffset = offset
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(isSelected ? .white : Theme.ink)
                                Text(date.formatted(.dateTime.year()))
                                    .font(.caption2)
                                    .foregroundStyle(isSelected ? .white.opacity(0.9) : Theme.secondaryInk)
                            }
                            .frame(width: 70, height: 54)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isSelected ? Theme.cobalt : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(offset)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
            .onAppear {
                proxy.scrollTo(monthOffset, anchor: .center)
            }
            .onChange(of: monthOffset) { _, newValue in
                withAnimation(.snappy) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: monthOffset)
    }

    private var selectedMonth: Date {
        Calendar.current.date(byAdding: .month, value: -monthOffset, to: .now) ?? .now
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if showMonthStrip {
                        monthStrip
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    overview(spentByCategory: cachedSpentByCategory, interval: cachedInterval)
                    categorySection(spentByCategory: cachedSpentByCategory)
                    goalsSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .canvasBackground()
            .navigationTitle(showMonthStrip || monthOffset != 0 ? selectedMonth.formatted(.dateTime.month(.abbreviated).year()) : "Budgets")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { recomputeSnapshotIfNeeded() }
            .onChange(of: snapshotKey) { _, _ in recomputeSnapshotIfNeeded() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    DrawerMenuToolbarButtons()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            showMonthStrip.toggle()
                        }
                    } label: {
                        Image(systemName: showMonthStrip ? "calendar.circle.fill" : "calendar")
                            .font(.body.weight(.medium))
                            .foregroundStyle(showMonthStrip ? Theme.cobalt : Theme.ink)
                    }
                    .accessibilityLabel("Select month")
                }
            }
            .sheet(item: $editingBudget) { BudgetEditor(budget: $0) }
            .sheet(isPresented: $showNewBudget) { BudgetEditor(budget: nil) }
            .sheet(item: $editingGoal) { GoalSheet(goal: $0) }
            .sheet(isPresented: $showNewGoal) { GoalSheet(goal: nil) }
            .sensoryFeedback(.selection, trigger: expandedBudgets)
            .sensoryFeedback(.selection, trigger: expandedGoals)
            .sensoryFeedback(.selection, trigger: monthOffset)
        }
    }

    private func overview(spentByCategory: [String: Double], interval: DateInterval) -> some View {
        let uniqueKeys = Set(budgets.flatMap(\.categories).map(\.rawValue))
        let spent = uniqueKeys.reduce(0) { $0 + (spentByCategory[$1] ?? 0) }
        let total = cachedTotalBudget
        let used = total > 0 ? spent / total : 0
        let pct = Int(used * 100)
        return HStack(spacing: 20) {
            ZStack {
                RingView(progress: used, lineWidth: 16, color: used > 1 ? Theme.negative : Theme.cobalt)
                VStack(spacing: 0) {
                    Text(total > 0 ? "\(pct)%" : "—")
                        .font(.title2.bold().monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .animatedNumber(Double(pct))
                    Text("used").font(.caption).foregroundStyle(Theme.secondaryInk)
                }
            }
            .frame(width: 120, height: 120)
            VStack(alignment: .leading, spacing: 4) {
                Text(Cycle.label(interval)).font(.subheadline).foregroundStyle(Theme.secondaryInk)
                Text(Money.format(spent, currency))
                    .font(.title.bold().monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .animatedNumber(spent)
                Text("of \(Money.number(total, decimals: Money.digits(currency)))")
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(Theme.secondaryInk)
                    .animatedNumber(total)
                Text(monthOffset == 0 ? "\(pct)% used · \(cachedDaysLeft) days left" : (spent <= total ? "Finished under budget" : "Went over budget"))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
                    .animatedNumber(Double(pct))
            }
            Spacer(minLength: 0)
        }
        .card(padding: 20)
    }

    private func categorySection(spentByCategory: [String: Double]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Category budgets") {
                Button { showNewBudget = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("Add budget")
            }
            if budgets.isEmpty {
                Text("Create custom budgets and assign one or more categories to track your monthly spending.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryInk)
            }
            ForEach(budgets) { budget in
                let cats = budget.categories
                let spent = Set(cats.map(\.rawValue)).reduce(0) { $0 + (spentByCategory[$1] ?? 0) }
                let ratio = budget.limit > 0 ? spent / budget.limit : 0
                let pct = Int(ratio * 100)
                let isExpanded = expandedBudgets.contains(budget.id)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Button {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.82, blendDuration: 0.12)) {
                                if isExpanded {
                                    expandedBudgets.remove(budget.id)
                                } else {
                                    expandedBudgets.insert(budget.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CategoryIcon(category: budget.category)
                                    .scaleEffect(isExpanded ? 1.04 : 1.0)
                                    .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isExpanded)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(budget.displayName)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Theme.ink)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                            Text("\(cats.count) categor\(cats.count == 1 ? "y" : "ies")")
                                                .font(.caption2)
                                                .foregroundStyle(Theme.secondaryInk)
                                        }
                                        Spacer(minLength: 8)
                                        HStack(spacing: 0) {
                                            Text(Money.format(spent, currency, decimals: 0))
                                                .fontWeight(.semibold)
                                                .foregroundStyle(Theme.ink)
                                                .animatedNumber(spent)
                                            Text(" / \(Money.number(budget.limit, decimals: 0))")
                                                .foregroundStyle(Theme.secondaryInk)
                                                .animatedNumber(budget.limit)
                                            Text(" · \(pct)%")
                                                .foregroundStyle(ratio >= 1 ? Theme.negative : (ratio >= 0.8 ? Theme.warning : Theme.secondaryInk))
                                                .animatedNumber(Double(pct))
                                        }
                                        .font(.footnote.monospacedDigit())
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .layoutPriority(1)
                                    }
                                    ProgressBar(progress: ratio, color: ratio >= 0.9 ? Theme.negative : (ratio >= 0.8 ? Theme.warning : Theme.cobalt))
                                }
                                Image(systemName: "chevron.down")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(isExpanded ? Theme.cobalt : Color(uiColor: .tertiaryLabel))
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                    .animation(.spring(response: 0.38, dampingFraction: 0.72), value: isExpanded)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())

                        Button {
                            editingBudget = budget
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.subheadline)
                                .foregroundStyle(Theme.cobalt)
                                .frame(width: 30, height: 30)
                                .background(Theme.cobaltSoft, in: Circle())
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel("Edit \(budget.displayName)")
                    }
                    .zIndex(1)

                    if isExpanded {
                        VStack(alignment: .leading, spacing: 11) {
                            ForEach(Array(cats.enumerated()), id: \.element.id) { index, cat in
                                let catSpent = spentByCategory[cat.rawValue] ?? 0
                                let catRatio = budget.limit > 0 ? catSpent / budget.limit : (spent > 0 ? catSpent / spent : 0)
                                MiniCategorySpendRow(
                                    category: cat,
                                    spent: catSpent,
                                    ratio: catRatio,
                                    currency: currency,
                                    index: index
                                )
                            }
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.track.opacity(0.38))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Theme.cobalt.opacity(0.12), lineWidth: 1)
                                )
                        )
                        .clipped()
                        .zIndex(0)
                        .transition(
                            .asymmetric(
                                insertion: .opacity
                                    .combined(with: .scale(scale: 0.96, anchor: .top))
                                    .combined(with: .offset(y: -6)),
                                removal: .opacity
                                    .combined(with: .scale(scale: 0.97, anchor: .top))
                                    .combined(with: .offset(y: -4))
                            )
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .card()
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Savings goals") {
                Button { showNewGoal = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("Add goal")
            }
            if goals.isEmpty {
                Text("Save for an emergency fund, a trip or a new car. Monthly commitments are set aside in Safe to Spend.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryInk)
            }
            ForEach(goals) { goal in
                let linkedAcc = accounts.first { $0.id == goal.linkedAccountID }
                let linkedSuffix = !goal.smsMatch.trimmingCharacters(in: .whitespaces).isEmpty
                    ? goal.smsMatch.trimmingCharacters(in: .whitespaces)
                    : (linkedAcc.flatMap { !$0.smsMatch.trimmingCharacters(in: .whitespaces).isEmpty ? $0.smsMatch.trimmingCharacters(in: .whitespaces) : nil })
                let hasCommitment = goal.monthlyCommitment > 0
                let linkedInCycle = cachedGoalCycleTotals[goal.id] ?? 0
                let effectiveSaved = max(goal.saved, cachedGoalAllTimeTotals[goal.id] ?? 0)
                let effectiveProgress = goal.target > 0 ? min(effectiveSaved / goal.target, 1) : 0
                let effectiveComplete = effectiveSaved >= goal.target && goal.target > 0
                let monthlyPaid = monthOffset == 0
                    ? max(goal.contributedThisMonth(now: .now), linkedInCycle)
                    : linkedInCycle
                let monthlyRatio = hasCommitment ? min(monthlyPaid / goal.monthlyCommitment, 1.0) : effectiveProgress
                let monthlyPct = hasCommitment ? Int((monthlyPaid / goal.monthlyCommitment) * 100) : Int(effectiveProgress * 100)
                let isExpanded = expandedGoals.contains(goal.id)
                let goalTxs = cachedGoalTransactions[goal.id] ?? []

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Button {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.82, blendDuration: 0.12)) {
                                if isExpanded {
                                    expandedGoals.remove(goal.id)
                                } else {
                                    expandedGoals.insert(goal.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                IconBadge(symbol: goal.symbol, color: (hasCommitment && monthlyPaid >= goal.monthlyCommitment) || effectiveComplete ? Theme.positive : Theme.cobalt)
                                    .scaleEffect(isExpanded ? 1.04 : 1.0)
                                    .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isExpanded)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(goal.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Theme.ink)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                            if hasCommitment {
                                                Text("Total: \(Money.format(effectiveSaved, currency, decimals: 0)) / \(Money.number(goal.target, decimals: 0))")
                                                    .font(.caption2)
                                                    .foregroundStyle(Theme.secondaryInk)
                                            } else {
                                                Text("Target: \(goal.targetDate.formatted(.dateTime.month(.abbreviated).year()))")
                                                    .font(.caption2)
                                                    .foregroundStyle(Theme.secondaryInk)
                                            }
                                        }
                                        Spacer(minLength: 8)
                                        HStack(spacing: 0) {
                                            if hasCommitment {
                                                Text(Money.format(monthlyPaid, currency, decimals: 0))
                                                    .fontWeight(.semibold)
                                                    .foregroundStyle(Theme.ink)
                                                    .animatedNumber(monthlyPaid)
                                                Text(" / \(Money.number(goal.monthlyCommitment, decimals: 0))")
                                                    .foregroundStyle(Theme.secondaryInk)
                                                    .animatedNumber(goal.monthlyCommitment)
                                                Text(" · \(monthlyPct)%")
                                                    .foregroundStyle(monthlyPaid >= goal.monthlyCommitment ? Theme.positive : Theme.secondaryInk)
                                                    .animatedNumber(Double(monthlyPct))
                                            } else {
                                                Text(Money.format(effectiveSaved, currency, decimals: 0))
                                                    .fontWeight(.semibold)
                                                    .foregroundStyle(Theme.ink)
                                                    .animatedNumber(effectiveSaved)
                                                Text(" / \(Money.number(goal.target, decimals: 0))")
                                                    .foregroundStyle(Theme.secondaryInk)
                                                    .animatedNumber(goal.target)
                                                Text(" · \(monthlyPct)%")
                                                    .foregroundStyle(effectiveComplete ? Theme.positive : Theme.secondaryInk)
                                                    .animatedNumber(Double(monthlyPct))
                                            }
                                        }
                                        .font(.footnote.monospacedDigit())
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .layoutPriority(1)
                                    }

                                    ProgressBar(
                                        progress: hasCommitment ? monthlyRatio : effectiveProgress,
                                        color: (hasCommitment && monthlyPaid >= goal.monthlyCommitment) || effectiveComplete ? Theme.positive : Theme.cobalt
                                    )

                                    let showPaidBadge = hasCommitment && monthlyPaid >= goal.monthlyCommitment
                                    let showLinkedBadge = linkedAcc != nil || linkedSuffix != nil
                                    if showPaidBadge || showLinkedBadge {
                                        HStack(spacing: 8) {
                                            if showPaidBadge {
                                                Label("Monthly commitment paid", systemImage: "checkmark.circle.fill")
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(Theme.positive)
                                            }
                                            Spacer(minLength: 4)
                                            if showLinkedBadge {
                                                Label(
                                                    linkedSuffix.map { "••\($0)" } ?? (linkedAcc?.name ?? "Linked"),
                                                    systemImage: "link"
                                                )
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Theme.cobalt)
                                                .lineLimit(1)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Theme.cobalt.opacity(0.12), in: Capsule())
                                            }
                                        }
                                    }
                                }
                                Image(systemName: "chevron.down")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(isExpanded ? Theme.cobalt : Color(uiColor: .tertiaryLabel))
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                    .animation(.spring(response: 0.38, dampingFraction: 0.72), value: isExpanded)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())

                        Button {
                            editingGoal = goal
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.subheadline)
                                .foregroundStyle(Theme.cobalt)
                                .frame(width: 30, height: 30)
                                .background(Theme.cobaltSoft, in: Circle())
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel("Edit \(goal.name)")
                    }
                    .zIndex(1)

                    if isExpanded {
                        VStack(alignment: .leading, spacing: 10) {
                            if goalTxs.isEmpty {
                                Text("No transactions for this goal in this period.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                ForEach(goalTxs) { tx in
                                    NavigationLink {
                                        TransactionDetailView(tx: tx)
                                    } label: {
                                        HStack(spacing: 10) {
                                            IconBadge(
                                                symbol: tx.isTransfer ? "arrow.left.arrow.right" : tx.displayCategory.symbol,
                                                color: tx.isTransfer ? SpendCategory.internalTransferColor : tx.displayCategory.color,
                                                size: 28
                                            )
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(tx.merchant)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(Theme.ink)
                                                    .lineLimit(1)
                                                Text(tx.date.formatted(.dateTime.day().month(.abbreviated).year()))
                                                    .font(.caption2)
                                                    .foregroundStyle(Theme.secondaryInk)
                                            }
                                            Spacer(minLength: 8)
                                            Text("+\(Money.format(tx.amount, currency))")
                                                .font(.caption.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(Theme.positive)
                                            Image(systemName: "chevron.right")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.track.opacity(0.38))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Theme.cobalt.opacity(0.12), lineWidth: 1)
                                )
                        )
                        .clipped()
                        .zIndex(0)
                        .transition(
                            .asymmetric(
                                insertion: .opacity
                                    .combined(with: .scale(scale: 0.96, anchor: .top))
                                    .combined(with: .offset(y: -6)),
                                removal: .opacity
                                    .combined(with: .scale(scale: 0.97, anchor: .top))
                                    .combined(with: .offset(y: -4))
                            )
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .card()
    }
}

private struct MiniCategorySpendRow: View {
    let category: SpendCategory
    let spent: Double
    let ratio: Double
    let currency: String
    let index: Int
    @State private var appeared = false
    @State private var displayedSpent: Double = 0
    @State private var displayedRatio: Double = 0

    var body: some View {
        let targetPct = Int(min(max(ratio, 0), 9.99) * 100)
        let shownPct = Int(min(max(displayedRatio, 0), 9.99) * 100)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(category.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 8)
                if targetPct > 0 || shownPct > 0 {
                    Text("\(shownPct)%")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(Theme.secondaryInk)
                        .animatedNumber(Double(shownPct))
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                Text(Money.format(displayedSpent, currency))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .animatedNumber(displayedSpent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
            }
            ProgressBar(
                progress: ratio,
                color: category.color,
                height: 6.5,
                delay: 0.06 + Double(index) * 0.055,
                trackColor: Theme.surface
            )
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 6)
        .scaleEffect(appeared ? 1 : 0.985, anchor: .leading)
        .onAppear {
            let rowDelay = Double(index) * 0.045
            withAnimation(.spring(response: 0.44, dampingFraction: 0.84).delay(rowDelay)) {
                appeared = true
            }
            withAnimation(.spring(response: 0.52, dampingFraction: 0.85).delay(rowDelay + 0.04)) {
                displayedSpent = spent
                displayedRatio = ratio
            }
        }
        .onChange(of: spent) { _, newValue in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                displayedSpent = newValue
            }
        }
        .onChange(of: ratio) { _, newValue in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                displayedRatio = newValue
            }
        }
    }
}

// MARK: - Editors

struct BudgetEditor: View {
    let budget: Budget?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Keys.currency) private var currency = "BHD"
    @State private var name = ""
    @State private var selectedCategories: [SpendCategory] = []
    @State private var limitText = ""

    private var availableCategories: [SpendCategory] {
        SpendCategory.expenseCases.filter { $0 != .transfers && $0 != .internalTransfer && $0 != .visaTransfer }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Budget details") {
                    TextField("Budget name (e.g. Daily Living)", text: $name)
                        .textInputAutocapitalization(.words)
                    HStack {
                        Text("Monthly limit")
                        Spacer()
                        TextField(Money.format(0, currency), text: $limitText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    }
                }

                Section {
                    ForEach(availableCategories) { c in
                        let isSelected = selectedCategories.contains(c)
                        Button {
                            toggleCategory(c)
                        } label: {
                            HStack(spacing: 12) {
                                CategoryIcon(category: c, size: 34)
                                Text(c.title)
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Theme.cobalt : Color(hex: 0xC7CCD6))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Categories (\(selectedCategories.count) selected)")
                } footer: {
                    Text("Select one or more categories to track together under this budget. You'll get alerts at 80% and 100% of the limit.")
                }

                if let budget {
                    Section {
                        Button("Delete budget", role: .destructive) {
                            context.delete(budget)
                            try? context.save()
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle(budget == nil ? "New budget" : "Edit budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled((Money.parse(limitText) ?? 0) <= 0 || selectedCategories.isEmpty)
                }
            }
            .onAppear {
                CategoryRegistry.shared.reload(context: context)
                if let budget {
                    name = budget.displayName
                    selectedCategories = budget.categories
                    limitText = Money.number(budget.limit, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
                } else if let first = availableCategories.first {
                    selectedCategories = [first]
                }
            }
        }
        .presentationDetents([.large])
    }

    private func toggleCategory(_ category: SpendCategory) {
        if let idx = selectedCategories.firstIndex(of: category) {
            selectedCategories.remove(at: idx)
        } else {
            selectedCategories.append(category)
        }
    }

    private func save() {
        let limit = Money.parse(limitText) ?? 0
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String = {
            if !trimmedName.isEmpty { return trimmedName }
            if selectedCategories.count == 1 { return selectedCategories[0].title }
            return selectedCategories.map(\.shortTitle).joined(separator: " & ")
        }()
        if let budget {
            budget.name = resolvedName
            budget.categories = selectedCategories
            budget.limit = limit
        } else {
            context.insert(Budget(name: resolvedName, categories: selectedCategories, limit: limit))
        }
        try? context.save()
        dismiss()
    }
}

struct GoalSheet: View {
    let goal: SavingsGoal?
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @State private var name = ""
    @State private var symbol = "star.fill"
    @State private var targetText = ""
    @State private var savedText = ""
    @State private var commitmentText = ""
    @State private var targetDate = Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now
    @State private var contributionText = ""
    @State private var fromAccount: UUID?
    @State private var linkedAccountID: UUID?
    @State private var smsMatch = ""

    private let symbols = ["star.fill", "shield.lefthalf.filled", "airplane", "car.fill", "house.fill", "graduationcap.fill", "gift.fill", "heart.fill", "laptopcomputer", "ring"]

    var body: some View {
        NavigationStack {
            Form {
                if let goal {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 0) {
                                Text(Money.format(goal.saved, currency))
                                    .animatedNumber(goal.saved)
                                Text(" of \(Money.format(goal.target, currency))")
                                    .animatedNumber(goal.target)
                            }
                            .font(.headline.monospacedDigit())
                            ProgressBar(progress: goal.progress, color: Theme.positive, height: 9)
                            Text(suggestion(goal)).font(.footnote).foregroundStyle(Theme.secondaryInk)
                        }
                        .padding(.vertical, 4)
                    }
                    Section("Add money") {
                        if goal.monthlyCommitment > 0 && goal.remainingCommitment() > 0 {
                            Button {
                                contributionText = plain(goal.remainingCommitment())
                                contribute(goal)
                            } label: {
                                Label("Pay monthly commitment (\(Money.format(goal.remainingCommitment(), currency)))", systemImage: "arrow.up.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        HStack {
                            TextField(Money.format(0, currency), text: $contributionText).keyboardType(.decimalPad).monospacedDigit()
                            Button("Add") { contribute(goal) }
                                .buttonStyle(.borderedProminent)
                                .disabled((Money.parse(contributionText) ?? 0) <= 0)
                        }
                        AccountPickerRow(
                            title: "From",
                            selection: $fromAccount,
                            accounts: accounts.filter { $0.kind.isLiquid },
                            noneLabel: "Don't move money"
                        )
                    }
                }
                Section("Goal") {
                    TextField("Name (e.g. Emergency fund)", text: $name)
                    HStack {
                        Text("Target")
                        Spacer()
                        TextField(Money.format(0, currency), text: $targetText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    }
                    if goal == nil {
                        HStack {
                            Text("Already saved")
                            Spacer()
                            TextField(Money.format(0, currency), text: $savedText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                        }
                    }
                    HStack {
                        Text("Monthly commitment")
                        Spacer()
                        TextField(Money.format(0, currency), text: $commitmentText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    }
                    DatePicker("Target date", selection: $targetDate, in: Date.now..., displayedComponents: .date)
                }
                Section {
                    AccountPickerRow(
                        title: "Linked savings account",
                        selection: $linkedAccountID,
                        accounts: accounts.filter { !$0.kind.isLiability },
                        noneLabel: "None"
                    )
                    .onChange(of: linkedAccountID) { _, newID in
                        if smsMatch.trimmingCharacters(in: .whitespaces).isEmpty,
                           let newID,
                           let acc = accounts.first(where: { $0.id == newID }),
                           !acc.smsMatch.trimmingCharacters(in: .whitespaces).isEmpty {
                            smsMatch = acc.smsMatch
                        }
                    }
                    HStack {
                        Text("Savings IBAN / account suffix")
                        Spacer()
                        TextField("e.g. 0846", text: $smsMatch)
                            .keyboardType(.asciiCapable)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    }
                } header: {
                    Text("Auto-save from SMS / Transfers")
                } footer: {
                    Text("Matching SMS or account transfers are automatically added to this goal.")
                }
                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(symbols, id: \.self) { s in
                            Button { symbol = s } label: {
                                IconBadge(symbol: s, color: symbol == s ? Theme.cobalt : Theme.secondaryInk, size: 44)
                                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(symbol == s ? Theme.cobalt : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let goal {
                    Section {
                        Button("Delete goal", role: .destructive) {
                            let deletedID = goal.id
                            let linkedTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
                            for tx in linkedTxs where tx.goalID == deletedID {
                                tx.goalID = nil
                            }
                            context.delete(goal)
                            try? context.save()
                            Ledger.notifyDataChanged()
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle(goal == nil ? "New goal" : goal!.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (Money.parse(targetText) ?? 0) <= 0)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func plain(_ v: Double) -> String {
        Money.number(v, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
    }

    private func load() {
        fromAccount = accounts.first(where: { $0.kind == .bank })?.id
        guard let goal else { return }
        name = goal.name
        symbol = goal.symbol
        targetText = plain(goal.target)
        commitmentText = plain(goal.monthlyCommitment)
        targetDate = goal.targetDate
        linkedAccountID = goal.linkedAccountID
        smsMatch = goal.smsMatch
    }

    private func suggestion(_ goal: SavingsGoal) -> String {
        if goal.isComplete { return "Goal reached. Nicely done." }
        let months = max(1, Calendar.current.dateComponents([.month], from: .now, to: goal.targetDate).month ?? 1)
        let needed = (goal.target - goal.saved) / Double(months)
        return "Save \(Money.format(needed, currency)) a month to reach it by \(goal.targetDate.formatted(.dateTime.month(.wide).year()))."
    }

    private func contribute(_ goal: SavingsGoal) {
        let amount = Money.parse(contributionText) ?? 0
        guard amount > 0 else { return }
        Ledger.contribute(to: goal, amount: amount, fromAccountID: fromAccount, context: context)
        contributionText = ""
        appState.show(goal.isComplete ? "\(goal.name) reached!" : "Added \(Money.format(amount, currency)) to \(goal.name)")
    }

    private func save() {
        let target = Money.parse(targetText) ?? 0
        let commitment = Money.parse(commitmentText) ?? 0
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let cleanSuffix = smsMatch.trimmingCharacters(in: .whitespacesAndNewlines)
        if let goal {
            goal.name = trimmed
            goal.symbol = symbol
            goal.target = target
            goal.monthlyCommitment = commitment
            goal.targetDate = targetDate
            goal.linkedAccountID = linkedAccountID
            goal.smsMatch = cleanSuffix
        } else {
            context.insert(SavingsGoal(name: trimmed, symbol: symbol, target: target, saved: Money.parse(savedText) ?? 0,
                                       targetDate: targetDate, monthlyCommitment: commitment,
                                       linkedAccountID: linkedAccountID, smsMatch: cleanSuffix))
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Safe to spend

struct SafeToSpendView: View {
    @Query private var transactions: [MoneyTransaction]
    @Query private var accounts: [Account]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"

    var body: some View {
        let f = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let s = f.safeToSpend
        List {
            Section {
                let isOver = s.isShort || s.isOverToday || s.dailyProgress >= 1.0
                let isWarning = !isOver && s.dailyProgress >= 0.55
                VStack(spacing: 8) {
                    Text("Safe to spend today").font(.subheadline).foregroundStyle(Theme.secondaryInk)
                    Text(Money.format(s.remainingToday, currency))
                        .font(.system(size: 46, weight: .bold).monospacedDigit())
                        .foregroundStyle(isOver ? Theme.negative : (isWarning ? Theme.warning : Theme.cobalt))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .animatedNumber(s.remainingToday)
                    Text("Today limit \(Money.format(s.dailyLimit, currency)) · \(Money.format(s.monthly, currency)) for \(s.daysLeft) day\(s.daysLeft == 1 ? "" : "s")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }

            Section {
                row("Spendable balance", "Assets included in net worth", s.spendable, symbol: "building.columns.fill", color: Theme.cobalt, sign: 1)
                row("Upcoming bills", "Due before month end", s.billsDue, symbol: "calendar", color: Theme.warning, sign: -1)
                row("Essential spending", "Left in essential budgets", s.essentials, symbol: "cart.fill", color: Color(hex: 0x22A565), sign: -1)
                row("Savings commitments", "Still to set aside this month", s.savings, symbol: "banknote.fill", color: Color(hex: 0x8B5CF6), sign: -1)
                row("Loans & liabilities", "Monthly loan payments & card balances", s.liabilities, symbol: "creditcard.trianglebadge.exclamationmark", color: Theme.negative, sign: -1)
                row("Spent today", "Discretionary only · bills, essentials & goals excluded", s.spentToday, symbol: "flame.fill", color: Theme.warning, sign: -1)
                LabeledContent {
                    Text(Money.format(s.remainingToday, currency))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(s.isShort || s.isOverToday ? Theme.negative : Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                        .animatedNumber(s.remainingToday)
                } label: {
                    Text("Safe to spend today").font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            } header: {
                Text("How it's calculated")
            } footer: {
                Text(s.isShort
                     ? "Your commitments and liabilities are higher than your spendable balance. Consider pausing a savings goal or moving money from savings."
                     : "Today limit (\(Money.format(s.dailyLimit, currency))) is divided across the \(s.daysLeft) days left this cycle and updates live as you spend today.")
            }

            let assets = accounts.filter { !$0.kind.isLiability && $0.includeInNetWorth }
            if !assets.isEmpty {
                Section("Assets") {
                    ForEach(assets) { acc in
                        LabeledContent {
                            Text(Money.format(acc.balance, currency, signed: acc.includeInNetWorth))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(acc.includeInNetWorth ? Theme.positive : Theme.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .layoutPriority(1)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(acc.name)
                                    .foregroundStyle(acc.includeInNetWorth ? Theme.ink : Theme.secondaryInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                let baseSub = acc.institution.isEmpty ? acc.kind.title : "\(acc.kind.title) · \(acc.institution)"
                                Text(acc.includeInNetWorth ? "\(baseSub) · Included in net worth" : "\(baseSub) · Excluded from net worth")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }

            if !bills.isEmpty {
                Section("Bills counted") {
                    ForEach(f.upcomingBills.filter { $0.nextDueDate < f.thisMonth.end }) { bill in
                        LabeledContent {
                            Text(Money.format(bill.amount, currency))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .layoutPriority(1)
                        } label: {
                            Text(bill.name)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }
                }
            }

            let liabilities = accounts.filter { f.safeToSpendLiability(for: $0) > 0 }
            if !liabilities.isEmpty {
                Section("Loans & liabilities") {
                    ForEach(liabilities) { acc in
                        let counted = f.safeToSpendLiability(for: acc)
                        LabeledContent {
                            Text(Money.format(-counted, currency, signed: true))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(Theme.negative)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .layoutPriority(1)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(acc.name)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                let baseSub = acc.institution.isEmpty ? acc.kind.title : "\(acc.kind.title) · \(acc.institution)"
                                Text(acc.kind == .loan ? "\(baseSub) · Monthly payment" : baseSub)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .canvasBackground()
        .navigationTitle("Safe to Spend")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func row(_ title: String, _ subtitle: String, _ value: Double, symbol: String, color: Color, sign: Double) -> some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, color: color, size: 38)
            Text(title)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            Text(Money.format(value * sign, currency, signed: sign > 0))
                .font(.body.weight(.medium).monospacedDigit())
                .foregroundStyle(sign > 0 ? Theme.positive : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
                .animatedNumber(value * sign)
        }
    }
}
