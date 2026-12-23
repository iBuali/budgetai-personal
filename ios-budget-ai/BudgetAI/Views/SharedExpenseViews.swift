import SwiftUI
import SwiftData

// MARK: - Transaction Detail Card (Isolated Overlay UI)

/// Displays contextual shared-expense suggestions, active adjustment audit info, and
/// one-tap reversal inside `TransactionDetailView`. Renders nothing when the feature is disabled.
struct SharedExpenseTransactionSection: View {
    let tx: MoneyTransaction
    @Binding var showManualSheet: Bool
    @Binding var showLinkSheet: Bool

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.sharedExpenseIntelligenceEnabled) private var enabled = true
    @AppStorage(Keys.transactionReviewEnabled) private var transactionReviewEnabled = true

    private let adjustmentStore = SharedExpenseAdjustmentStore.shared
    private let memoryStore = SharedExpenseMemoryStore.shared

    @State private var showReverseConfirm = false
    @State private var reverseTargetID: UUID?
    @State private var trustSenderOnConfirm = false

    var body: some View {
        if enabled {
            let activeExpenseAdj = adjustmentStore.activeAdjustment(forExpenseID: tx.id)
            let linkedReimbAdjs = adjustmentStore.activeAdjustments(forReimbursementID: tx.id)
            let pendingSug = adjustmentStore.pendingSuggestion(forTransactionID: tx.id)

            Group {
                if let adj = activeExpenseAdj {
                    activeAdjustmentSection(adj)
                } else if !linkedReimbAdjs.isEmpty {
                    reimbursementLinksSection(linkedReimbAdjs)
                } else if let suggestion = pendingSug {
                    suggestionSection(suggestion)
                } else if tx.isSpending && !tx.isPending {
                    manualExpenseActionSection
                } else if (tx.isTransferIn || (tx.isIncome && !tx.isTransfer))
                            && !tx.isPending
                            && !SharedExpenseClassifier.isInternalTransfer(tx) {
                    manualReimbursementActionSection
                }
            }
        }
    }

    // MARK: Suggestion Card (Medium / Low Confidence)

    private func suggestionSection(_ suggestion: SharedExpenseSuggestion) -> some View {
        let suggestedCat = SpendCategory.resolve(suggestion.suggestedCategoryRaw)
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Theme.cobalt.opacity(0.16))
                            .frame(width: 42, height: 42)
                        Image(systemName: "person.2.wave.2.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.cobalt)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("Possible Shared Expense")
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                            Text("\(Int((suggestion.confidence * 100).rounded()))%")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.cobalt.opacity(0.14), in: Capsule())
                                .foregroundStyle(Theme.cobalt)
                        }
                        Text(suggestion.promptMessage)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }

                VStack(spacing: 6) {
                    infoRow("Suggested Category", value: suggestedCat.title)
                    infoRow("Original Amount", value: Money.format(suggestion.originalExpenseAmount, currency))
                    infoRow("Estimated Personal Share", value: Money.format(suggestion.suggestedPersonalAmount, currency))
                    infoRow("Estimated Reimbursable", value: Money.format(suggestion.suggestedReimbursableAmount, currency), valueColor: Theme.positive)
                    if let reimb = suggestion.potentialReimbursementAmount {
                        infoRow("Potential Reimbursement", value: Money.format(reimb, currency), valueColor: Theme.positive)
                    }
                    infoRow("Expected Budget Impact", value: Money.format(suggestion.expectedBudgetImpact, currency, signed: true), valueColor: Theme.cobalt)
                }
                .padding(10)
                .background(Theme.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(spacing: 8) {
                    if !suggestion.candidateReimbursementIDs.isEmpty {
                        Toggle(isOn: $trustSenderOnConfirm) {
                            Text("Auto-match exact reimbursements from this sender next time")
                                .font(.caption)
                                .foregroundStyle(Theme.ink)
                        }
                        .padding(.vertical, 4)
                    }

                    Button {
                        let all = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
                        let result = SharedExpenseIntelligenceService.shared.confirmSuggestion(
                            suggestion,
                            allTransactions: all,
                            trustSender: trustSenderOnConfirm,
                            currency: currency
                        )
                        switch result {
                        case .success(let adj):
                            appState.show("Adjusted personal spend to \(Money.format(adj.personalAmount, currency))")
                        case .failure:
                            appState.show("Could not validate reimbursement split")
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Confirm Shared Expense")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        let all = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
                        let expenseTx = all.first(where: { $0.id == suggestion.expenseTransactionID })
                        SharedExpenseIntelligenceService.shared.rejectSuggestion(suggestion, expenseTransaction: expenseTx)
                        appState.show("Kept as personal expense · FALAK will remember")
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "xmark.circle")
                            Text("Not Shared (Keep Personal)")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundStyle(Theme.negative)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.negative.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Shared Expense Intelligence")
        } footer: {
            Text("Original bank transaction stays unchanged. Budget impact is applied through a reversible adjustment layer.")
        }
    }

    // MARK: Active Adjustment Audit & Reversal Card

    private func activeAdjustmentSection(_ adj: SharedExpenseAdjustment) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    IconBadge(symbol: "person.2.fill", color: Theme.positive, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shared Expense Adjusted")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text("\(adj.confirmationSource.title) · \(Int((adj.aiConfidence * 100).rounded()))% confidence")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    Spacer()
                }

                VStack(spacing: 6) {
                    infoRow("Original Bank Amount", value: Money.format(adj.originalExpenseAmount, currency))
                    infoRow("Your Personal Spend", value: Money.format(adj.personalAmount, currency))
                    infoRow("Reimbursable Portion", value: Money.format(adj.reimbursableAmount, currency), valueColor: Theme.positive)
                    infoRow("Reimbursed So Far", value: Money.format(adj.totalReceivedReimbursementAmount, currency))
                    infoRow("Outstanding Reimbursement", value: Money.format(adj.outstandingReimbursementAmount, currency),
                            valueColor: adj.outstandingReimbursementAmount > 0.0005 ? Theme.warning : Theme.positive)
                    if let catRaw = adj.effectiveCategoryRaw {
                        infoRow("Budget Category", value: SpendCategory.resolve(catRaw).title)
                    }
                    infoRow("Linked Reimbursements", value: "\(adj.reimbursementAllocations.count)")
                }
                .padding(10)
                .background(Theme.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if !adj.explanation.isEmpty {
                    Text(adj.explanation)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryInk)
                }

                if adj.outstandingReimbursementAmount > 0.0005 {
                    Button {
                        showManualSheet = true
                    } label: {
                        Label("Link Incoming Transfer (\(Money.format(adj.outstandingReimbursementAmount, currency)) waiting)", systemImage: "link.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.cobalt)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.cobalt.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    reviewMonitorButton(waitingAmount: adj.outstandingReimbursementAmount)
                }

                Button(role: .destructive) {
                    reverseTargetID = adj.id
                    showReverseConfirm = true
                } label: {
                    Label("Reverse Shared Adjustment", systemImage: "arrow.uturn.backward.circle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.negative)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.negative.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
            .alert("Reverse shared expense adjustment?", isPresented: $showReverseConfirm) {
                Button("Reverse & Restore Budget", role: .destructive) {
                    if let id = reverseTargetID {
                        _ = SharedExpenseIntelligenceService.shared.reverseAdjustment(id: id)
                        appState.show("Shared adjustment reversed · Original budget restored")
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This restores the full expense amount to your personal budget and updates shared expense learning memory. Your original bank transaction is untouched.")
            }
        } header: {
            Text("Shared Expense Intelligence")
        }
    }

    // MARK: Incoming Reimbursement Links Card

    private func reimbursementLinksSection(_ adjs: [SharedExpenseAdjustment]) -> some View {
        let totalAllocated = adjs
            .flatMap(\.reimbursementAllocations)
            .filter { $0.reimbursementTransactionID == tx.id }
            .reduce(0.0) { $0 + $1.allocatedAmount }
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    IconBadge(symbol: "arrow.uturn.left.circle.fill", color: Theme.positive, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Linked as Reimbursement")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text("Excluded from new income · \(Money.format(totalAllocated, currency)) allocated across \(adjs.count) expense(s).")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
                ForEach(adjs) { adj in
                    let alloc = adj.reimbursementAllocations
                        .filter { $0.reimbursementTransactionID == tx.id }
                        .reduce(0.0) { $0 + $1.allocatedAmount }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(SpendCategory.resolve(adj.effectiveCategoryRaw).title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Text("Allocated \(Money.format(alloc, currency)) · \(adj.confirmationSource.title)")
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryInk)
                        }
                        Spacer()
                        Button("Reverse") {
                            _ = SharedExpenseIntelligenceService.shared.reverseAdjustment(id: adj.id)
                            appState.show("Reimbursement link reversed")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.negative)
                        .buttonStyle(.plain)
                    }
                    .padding(8)
                    .background(Theme.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Shared Expense Intelligence")
        }
    }

    private var manualExpenseActionSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    IconBadge(symbol: "person.2.wave.2.fill", color: Theme.cobalt, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paid for Someone Else / Shared?")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text("Exclude what isn't your personal spending without changing your bank record.")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }

                Button {
                    let result = SharedExpenseIntelligenceService.shared.applyManualAdjustment(
                        for: tx,
                        personalAmount: 0,
                        reimbursableAmount: tx.amount,
                        currency: currency
                    )
                    if case .success = result {
                        appState.show("Excluded \(Money.format(tx.amount, currency)) from your budget")
                    }
                } label: {
                    Label("100% For Someone Else (Remove from Budget)", systemImage: "person.crop.circle.badge.minus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    showManualSheet = true
                } label: {
                    Label("Split or Link Incoming Transfer…", systemImage: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.cobalt)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.cobalt.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                reviewMonitorButton(waitingAmount: nil)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Shared Expense Intelligence")
        }
    }

    @ViewBuilder
    private func reviewMonitorButton(waitingAmount: Double?) -> some View {
        let isMonitored = adjustmentStore.isMonitoredForReview(tx.id)
        Button {
            adjustmentStore.setMonitoredForReview(tx.id, monitored: !isMonitored)
            Ledger.notifyDataChanged()
            if isMonitored {
                appState.show(transactionReviewEnabled ? "Removed from Review section" : "Stopped monitoring reimbursement")
            } else {
                appState.show(transactionReviewEnabled ? "Added to Review to monitor reimbursement" : "Marked as Shared · Waiting")
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isMonitored ? "clock.badge.checkmark.fill" : "clock.badge.questionmark")
                Text(
                    isMonitored
                        ? (transactionReviewEnabled ? "In Review (Tap to Remove)" : "Shared · Waiting (Tap to Stop)")
                        : (transactionReviewEnabled
                            ? (waitingAmount != nil ? "Keep in Review Until Received" : "Add to Review (Decide / Monitor Later)")
                            : (waitingAmount != nil ? "Keep Marked Waiting Until Received" : "Mark as Waiting for Reimbursement"))
                )
                .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(isMonitored ? Theme.warning : Theme.secondaryInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                (isMonitored ? Theme.warning.opacity(0.14) : Theme.track.opacity(0.65)),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private var manualReimbursementActionSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    IconBadge(symbol: "arrow.uturn.left.circle.fill", color: Theme.positive, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reimbursement for a Purchase?")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text("Link this incoming transfer to adjust that purchase's category budget.")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }

                Button {
                    showLinkSheet = true
                } label: {
                    Label("Link to a Purchase…", systemImage: "link.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.positive, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Shared Expense Intelligence")
        }
    }

    private func infoRow(_ label: String, value: String, valueColor: Color = Theme.ink) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.secondaryInk)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(valueColor)
        }
    }
}

// MARK: - Settings Hub View (Review, Audit & Learning Memory)

struct SharedExpenseCenterView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.sharedExpenseIntelligenceEnabled) private var enabled = true
    @AppStorage(Keys.transactionReviewEnabled) private var transactionReviewEnabled = true

    private let adjustmentStore = SharedExpenseAdjustmentStore.shared
    private let memoryStore = SharedExpenseMemoryStore.shared

    @State private var confirmClearMemory = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: $enabled) {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "person.2.wave.2.fill", color: Theme.cobalt, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AI Shared Expense Intelligence")
                                .foregroundStyle(Theme.ink)
                            Text("Detect shared bills & reimbursements safely")
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryInk)
                        }
                    }
                }
                .onChange(of: enabled) { _, newValue in
                    Ledger.notifyDataChanged()
                    appState.show(newValue ? "Shared Expense Intelligence enabled" : "Shared Expense Intelligence disabled")
                }
            } footer: {
                Text("When disabled, all budgets, spending totals, and transactions behave identically to standard FALAK with zero adjustments applied.")
            }

            if enabled {
                Section("Pending Suggestions (\(adjustmentStore.pendingSuggestions.count))") {
                    if adjustmentStore.pendingSuggestions.isEmpty {
                        Text("No uncertain shared expenses waiting for review.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                    } else {
                        ForEach(adjustmentStore.pendingSuggestions) { suggestion in
                            let tx = transactions.first(where: { $0.id == suggestion.expenseTransactionID })
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(tx?.merchant ?? "Shared Expense")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text("\(Int((suggestion.confidence * 100).rounded()))%")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(Theme.cobalt)
                                }
                                Text(suggestion.promptMessage)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                                HStack(spacing: 10) {
                                    Button("Confirm") {
                                        let res = SharedExpenseIntelligenceService.shared.confirmSuggestion(
                                            suggestion,
                                            allTransactions: transactions,
                                            currency: currency
                                        )
                                        if case .success = res {
                                            appState.show("Confirmed shared expense")
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.cobalt, in: Capsule())
                                    .foregroundStyle(.white)
                                    .buttonStyle(.plain)

                                    Button("Reject") {
                                        SharedExpenseIntelligenceService.shared.rejectSuggestion(suggestion, expenseTransaction: tx)
                                        appState.show("Suggestion rejected")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.negative.opacity(0.12), in: Capsule())
                                    .foregroundStyle(Theme.negative)
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                let monitoredTransactions = transactions.filter { adjustmentStore.isMonitoredForReview($0.id) }
                Section("Waiting for Reimbursement (\(monitoredTransactions.count))") {
                    if monitoredTransactions.isEmpty {
                        Text("No shared expenses currently waiting for reimbursement.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                    } else {
                        ForEach(monitoredTransactions) { tx in
                            VStack(alignment: .leading, spacing: 8) {
                                NavigationLink {
                                    TransactionDetailView(tx: tx)
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(tx.merchant.isEmpty ? tx.displayCategory.title : tx.merchant)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Theme.ink)
                                            Text("\(tx.displayCategory.title) · \(tx.date.formatted(date: .abbreviated, time: .omitted))")
                                                .font(.caption)
                                                .foregroundStyle(Theme.secondaryInk)
                                        }
                                        Spacer()
                                        Text(Money.format(tx.amount, currency))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(Theme.ink)
                                    }
                                }

                                HStack(spacing: 8) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "person.2.fill")
                                            .font(.caption2.weight(.bold))
                                        Text("Shared · Waiting")
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(Theme.warning)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Theme.warning.opacity(0.14), in: Capsule())

                                    Spacer()

                                    Button("Stop Monitoring") {
                                        withAnimation {
                                            adjustmentStore.setMonitoredForReview(tx.id, monitored: false)
                                            Ledger.notifyDataChanged()
                                        }
                                        appState.show("Stopped monitoring reimbursement")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.positive.opacity(0.14), in: Capsule())
                                    .foregroundStyle(Theme.positive)
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("Active Adjustments (\(adjustmentStore.activeAdjustments.count))") {
                    if adjustmentStore.activeAdjustments.isEmpty {
                        Text("No active shared expense budget adjustments.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                    } else {
                        ForEach(adjustmentStore.activeAdjustments) { adj in
                            let tx = transactions.first(where: { $0.id == adj.originalTransactionID })
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(tx?.merchant ?? "Expense")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text(adj.confirmationSource.title)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.positive)
                                }
                                Text("Personal \(Money.format(adj.personalAmount, currency)) · Reimbursable \(Money.format(adj.reimbursableAmount, currency)) · Outstanding \(Money.format(adj.outstandingReimbursementAmount, currency))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.secondaryInk)
                                Button(role: .destructive) {
                                    _ = SharedExpenseIntelligenceService.shared.reverseAdjustment(id: adj.id)
                                    appState.show("Adjustment reversed")
                                } label: {
                                    Label("Reverse Adjustment", systemImage: "arrow.uturn.backward")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section {
                    HStack {
                        Text("Learned Patterns")
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(memoryStore.activeRecords.count)")
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    HStack {
                        Text("Trusted Reimbursement Senders")
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(memoryStore.trustedSenderTokens.count)")
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    if !memoryStore.activeRecords.isEmpty {
                        Button(role: .destructive) {
                            confirmClearMemory = true
                        } label: {
                            Label("Clear Shared Expense Memory", systemImage: "trash")
                        }
                    }
                } header: {
                    Text("Dedicated Learning Memory")
                } footer: {
                    Text("Stored separately from Transaction Rules. Clearing this memory never affects your existing rules or bank transactions.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .canvasBackground()
        .navigationTitle("Shared Expenses")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Clear shared expense learning memory?", isPresented: $confirmClearMemory) {
            Button("Clear Memory", role: .destructive) {
                memoryStore.clearAll()
                appState.show("Shared expense memory cleared")
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Transaction Rules and your bank transactions will remain untouched.")
        }
    }
}

// MARK: - Manual Shared Expense / Link Transfer Sheet

struct ManualSharedExpenseSheet: View {
    let expenseTx: MoneyTransaction

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var allTransactions: [MoneyTransaction]
    @AppStorage(Keys.currency) private var currency = "BHD"

    @State private var personalText = "0"
    @State private var selectedReimbursementIDs: Set<UUID> = []
    @State private var trustSender = false
    @State private var loaded = false

    private var adjustmentStore: SharedExpenseAdjustmentStore { SharedExpenseAdjustmentStore.shared }

    private var parsedPersonal: Double {
        min(expenseTx.amount, max(0, Money.parse(personalText) ?? 0))
    }

    private var reimbursableAmount: Double {
        max(0, expenseTx.amount - parsedPersonal)
    }

    private var candidateIncomingTransfers: [MoneyTransaction] {
        let minDate = expenseTx.date.addingTimeInterval(-600)
        return allTransactions.filter { tx in
            guard tx.id != expenseTx.id, !tx.isPending else { return false }
            guard tx.isTransferIn || (tx.isIncome && !tx.isTransfer) else { return false }
            guard !SharedExpenseClassifier.isInternalTransfer(tx) else { return false }
            guard tx.date >= minDate else { return false }
            let remaining = adjustmentStore.remainingCapacity(forReimbursementID: tx.id, totalAmount: tx.amount)
            let alreadyLinkedToThis = adjustmentStore.activeAdjustment(forExpenseID: expenseTx.id)?
                .reimbursementAllocations.contains(where: { $0.reimbursementTransactionID == tx.id }) ?? false
            return remaining > SharedExpenseFinancialValidator.epsilon || alreadyLinkedToThis
        }
        .sorted { lhs, rhs in
            let lExact = abs(lhs.amount - expenseTx.amount) <= 0.01
            let rExact = abs(rhs.amount - expenseTx.amount) <= 0.01
            if lExact != rExact { return lExact }
            return lhs.date > rhs.date
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Quick Share Presets") {
                    HStack(spacing: 8) {
                        presetButton("100% Not Mine", personal: 0)
                        presetButton("50 / 50", personal: expenseTx.amount / 2.0)
                        presetButton("1/3 Mine", personal: expenseTx.amount / 3.0)
                        presetButton("1/4 Mine", personal: expenseTx.amount / 4.0)
                    }
                    .padding(.vertical, 4)

                    HStack {
                        Text("Your Personal Share")
                        Spacer()
                        TextField("0", text: $personalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 110)
                    }

                    HStack {
                        Text("Excluded from Budget")
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                        Text(Money.format(reimbursableAmount, currency))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(Theme.positive)
                    }
                }

                Section {
                    if candidateIncomingTransfers.isEmpty {
                        Text("No recent incoming transfers yet — saving now immediately protects your budget and waits for reimbursement.")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    } else {
                        ForEach(candidateIncomingTransfers.prefix(20)) { reimb in
                            let isSelected = selectedReimbursementIDs.contains(reimb.id)
                            let avail = adjustmentStore.remainingCapacity(forReimbursementID: reimb.id, totalAmount: reimb.amount)
                            let isExact = abs(reimb.amount - expenseTx.amount) <= 0.01
                            Button {
                                if isSelected {
                                    selectedReimbursementIDs.remove(reimb.id)
                                } else {
                                    selectedReimbursementIDs.insert(reimb.id)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? Theme.cobalt : Theme.secondaryInk)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(reimb.merchant)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(Theme.ink)
                                                .lineLimit(1)
                                            if isExact {
                                                Text("Exact")
                                                    .font(.caption2.weight(.bold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(Theme.positive.opacity(0.15), in: Capsule())
                                                    .foregroundStyle(Theme.positive)
                                            }
                                        }
                                        Text(reimb.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(Theme.secondaryInk)
                                    }
                                    Spacer()
                                    Text(Money.format(avail, currency))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(Theme.positive)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !selectedReimbursementIDs.isEmpty {
                        Toggle("Auto-match exact reimbursements from this sender next time", isOn: $trustSender)
                            .font(.caption)
                    }
                } header: {
                    Text("Link Incoming Transfer (Optional)")
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Adjust Budget Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveAdjustment() }
                        .fontWeight(.semibold)
                        .disabled(reimbursableAmount <= 0.0005)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let existing = adjustmentStore.activeAdjustment(forExpenseID: expenseTx.id) {
                    personalText = Money.number(existing.personalAmount, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
                } else {
                    personalText = "0"
                }
            }
        }
    }

    private func presetButton(_ title: String, personal: Double) -> some View {
        let digits = Money.digits(currency)
        let selected = abs(parsedPersonal - personal) < 0.01
        return Button {
            personalText = Money.number(personal, decimals: digits).replacingOccurrences(of: ",", with: "")
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(selected ? Theme.cobalt : Theme.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .foregroundStyle(selected ? .white : Theme.ink)
        }
        .buttonStyle(.plain)
    }

    private func saveAdjustment() {
        var remainingNeed = reimbursableAmount
        if let existing = adjustmentStore.activeAdjustment(forExpenseID: expenseTx.id) {
            remainingNeed = max(0, reimbursableAmount - existing.totalReceivedReimbursementAmount)
        }
        var linked: [(tx: MoneyTransaction, amount: Double)] = []
        for reimb in candidateIncomingTransfers where selectedReimbursementIDs.contains(reimb.id) && remainingNeed > 0.0005 {
            let cap = adjustmentStore.remainingCapacity(forReimbursementID: reimb.id, totalAmount: reimb.amount)
            let alloc = min(remainingNeed, cap)
            if alloc > SharedExpenseFinancialValidator.epsilon {
                linked.append((reimb, alloc))
                remainingNeed = max(0, remainingNeed - alloc)
            }
        }

        let res = SharedExpenseIntelligenceService.shared.applyManualAdjustment(
            for: expenseTx,
            personalAmount: parsedPersonal,
            reimbursableAmount: reimbursableAmount,
            linkedReimbursements: linked,
            trustSender: trustSender,
            currency: currency
        )
        switch res {
        case .success(let adj):
            appState.show("Personal budget adjusted to \(Money.format(adj.personalAmount, currency))")
            dismiss()
        case .failure:
            appState.show("Could not validate reimbursement split", warning: true)
        }
    }
}

// MARK: - Link Incoming Transfer -> Purchases Sheet

struct LinkReimbursementSheet: View {
    let reimbursementTx: MoneyTransaction

    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var allTransactions: [MoneyTransaction]
    @AppStorage(Keys.currency) private var currency = "BHD"

    @State private var selectedExpenseIDs: Set<UUID> = []
    @State private var trustSender = true

    private var adjustmentStore: SharedExpenseAdjustmentStore { SharedExpenseAdjustmentStore.shared }

    private var availableCapacity: Double {
        adjustmentStore.remainingCapacity(forReimbursementID: reimbursementTx.id, totalAmount: reimbursementTx.amount)
    }

    private var candidateExpenses: [MoneyTransaction] {
        let minDate = reimbursementTx.date.addingTimeInterval(-30 * 86_400)
        let maxDate = reimbursementTx.date.addingTimeInterval(600)
        return allTransactions.filter { tx in
            guard tx.id != reimbursementTx.id, !tx.isPending, tx.isSpending, !tx.isIncome, !tx.isTransfer else { return false }
            guard tx.date >= minDate && tx.date <= maxDate else { return false }
            if let adj = adjustmentStore.activeAdjustment(forExpenseID: tx.id) {
                return adj.reimbursementAllocations.allSatisfy { $0.reimbursementTransactionID != reimbursementTx.id }
                    && max(0, tx.amount - adj.totalReceivedReimbursementAmount) > SharedExpenseFinancialValidator.epsilon
            }
            return true
        }
        .sorted { lhs, rhs in
            let lOpen = (adjustmentStore.activeAdjustment(forExpenseID: lhs.id)?.outstandingReimbursementAmount ?? 0) > 0.0005
            let rOpen = (adjustmentStore.activeAdjustment(forExpenseID: rhs.id)?.outstandingReimbursementAmount ?? 0) > 0.0005
            if lOpen != rOpen { return lOpen }
            let lExact = abs(lhs.amount - availableCapacity) <= 0.01
            let rExact = abs(rhs.amount - availableCapacity) <= 0.01
            if lExact != rExact { return lExact }
            return lhs.date > rhs.date
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Transfer Amount")
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                        Text(Money.format(availableCapacity, currency))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundStyle(Theme.positive)
                    }
                    Toggle("Auto-match exact reimbursements from this sender next time", isOn: $trustSender)
                        .font(.caption)
                }

                Section("Select Purchase(s) Paid Back") {
                    if candidateExpenses.isEmpty {
                        Text("No eligible recent purchases found.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryInk)
                    } else {
                        ForEach(candidateExpenses.prefix(30)) { exp in
                            let isSelected = selectedExpenseIDs.contains(exp.id)
                            let isExact = abs(exp.amount - availableCapacity) <= 0.01
                            let isWaiting = (adjustmentStore.activeAdjustment(forExpenseID: exp.id)?.outstandingReimbursementAmount ?? 0) > 0.0005
                            Button {
                                if isSelected {
                                    selectedExpenseIDs.remove(exp.id)
                                } else {
                                    selectedExpenseIDs.insert(exp.id)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? Theme.positive : Theme.secondaryInk)
                                    CategoryIcon(category: exp.category, size: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(exp.merchant)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(Theme.ink)
                                                .lineLimit(1)
                                            if isExact {
                                                Text("100% Match")
                                                    .font(.caption2.weight(.bold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(Theme.positive.opacity(0.15), in: Capsule())
                                                    .foregroundStyle(Theme.positive)
                                            } else if isWaiting {
                                                Text("Waiting")
                                                    .font(.caption2.weight(.bold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(Theme.warning.opacity(0.16), in: Capsule())
                                                    .foregroundStyle(Theme.warning)
                                            }
                                        }
                                        Text("\(exp.category.title) · \(exp.date.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption2)
                                            .foregroundStyle(Theme.secondaryInk)
                                    }
                                    Spacer()
                                    Text(Money.format(exp.amount, currency))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(Theme.ink)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Link to Purchase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Link") { saveLinks() }
                        .fontWeight(.semibold)
                        .disabled(selectedExpenseIDs.isEmpty || availableCapacity <= 0.0005)
                }
            }
        }
    }

    private func saveLinks() {
        var remaining = availableCapacity
        var links: [(expenseTx: MoneyTransaction, amount: Double)] = []
        for exp in candidateExpenses where selectedExpenseIDs.contains(exp.id) && remaining > SharedExpenseFinancialValidator.epsilon {
            let maxForExpense: Double = {
                if let adj = adjustmentStore.activeAdjustment(forExpenseID: exp.id) {
                    if adj.outstandingReimbursementAmount > SharedExpenseFinancialValidator.epsilon {
                        return adj.outstandingReimbursementAmount
                    }
                    return max(0, exp.amount - adj.totalReceivedReimbursementAmount)
                }
                return exp.amount
            }()
            let alloc = min(remaining, maxForExpense)
            if alloc > SharedExpenseFinancialValidator.epsilon {
                links.append((exp, alloc))
                remaining = max(0, remaining - alloc)
            }
        }

        let res = SharedExpenseIntelligenceService.shared.linkReimbursementManually(
            reimbursementTx: reimbursementTx,
            allocations: links,
            trustSender: trustSender,
            currency: currency
        )
        switch res {
        case .success(let adjs):
            appState.show("Linked reimbursement to \(adjs.count) purchase\(adjs.count == 1 ? "" : "s")")
            dismiss()
        case .failure:
            appState.show("Could not link reimbursement safely", warning: true)
        }
    }
}
