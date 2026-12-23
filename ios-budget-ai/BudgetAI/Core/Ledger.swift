import Foundation
import SwiftData

extension Notification.Name {
    static let budgetDataDidChange = Notification.Name("budgetDataDidChange")
}

struct LedgerResult {
    var flaggedDuplicate = false
    var alerts: [String] = []
    /// Set when the account balance was corrected to match the bank SMS.
    var balanceSynced: Double?
}

/// All writes that touch balances go through here so accounts, alerts and history stay consistent.
enum Ledger {
    @discardableResult
    static func add(_ tx: MoneyTransaction, context: ModelContext, checkDuplicates: Bool = true) -> LedgerResult {
        var result = LedgerResult()
        if checkDuplicates, isLikelyDuplicate(tx, context: context) {
            tx.isPossibleDuplicate = true
            result.flaggedDuplicate = true
        }
        context.insert(tx)
        if tx.isPending {
            try? context.save()
            notifyDataChanged()
            return result
        }
        applyBalance(tx, sign: 1, context: context)
        result.balanceSynced = syncBalanceFromSMS(tx, context: context)
        if tx.isSpending {
            result.alerts = checkBudgetAlerts(for: tx.category, context: context)
        }
        if !tx.isIncome && (tx.source.isBankAlert || tx.source == .manual) {
            _ = matchAndPayBillFromSMS(tx, context: context)
        }
        if !tx.isIncome && (tx.source.isBankAlert || tx.source == .manual || tx.source == .transfer) {
            _ = matchAndApplyLoanInstallment(for: tx, context: context)
        }
        recordSnapshot(context: context)
        try? context.save()
        if tx.category == .visaTransfer { refreshCardReminders(context: context) }
        notifyDataChanged()
        return result
    }

    /// Approve an imported SMS transaction: it now counts toward balances and budgets.
    @discardableResult
    static func approve(_ tx: MoneyTransaction, context: ModelContext) -> LedgerResult {
        guard tx.isPending else { return LedgerResult() }
        var result = LedgerResult()
        if tx.accountID == nil {
            if let matched = SMSParser.findMatchingAccount(forBank: tx.smsBank, senderOrPhone: tx.smsSender, digits: tx.smsAccountSuffix, in: context) {
                tx.accountID = matched.id
            } else if tx.smsBank == nil && tx.smsAccountSuffix == nil {
                tx.accountID = defaultAccountID(context: context, hint: nil)
            }
        }
        tx.isPending = false
        applyBalance(tx, sign: 1, context: context)
        result.balanceSynced = syncBalanceFromSMS(tx, context: context)
        result.flaggedDuplicate = tx.isPossibleDuplicate
        if tx.isSpending { result.alerts = checkBudgetAlerts(for: tx.category, context: context) }
        if !tx.isIncome {
            _ = matchAndPayBillFromSMS(tx, context: context)
            _ = matchAndApplyLoanInstallment(for: tx, context: context)
        }
        recordSnapshot(context: context)
        try? context.save()
        if tx.category == .visaTransfer { refreshCardReminders(context: context) }
        notifyDataChanged()
        return result
    }

    /// Approves oldest first so bank balance syncing ends on the latest message.
    static func approveAll(_ txs: [MoneyTransaction], context: ModelContext) -> [LedgerResult] {
        txs.sorted { $0.date < $1.date }.map { approve($0, context: context) }
    }

    static func delete(_ tx: MoneyTransaction, context: ModelContext) {
        if !tx.isPending {
            applyBalance(tx, sign: -1, context: context)
            if tx.balanceAdjustment != 0, let id = tx.accountID, let account = account(id, context: context) {
                account.balance -= tx.balanceAdjustment
            }
            if tx.toBalanceAdjustment != 0, let toId = tx.toAccountID, let toAccount = account(toId, context: context) {
                toAccount.balance -= tx.toBalanceAdjustment
            }
            // If this transaction was the recorded installment for a loan, reverse the loan payment state
            let loans = ((try? context.fetch(FetchDescriptor<Account>())) ?? []).filter { $0.kind == .loan && $0.lastLoanInstallmentTxID == tx.id }
            for loan in loans {
                if tx.toAccountID != loan.id {
                    loan.balance += tx.amount
                }
                loan.lastLoanInstallmentPaidAt = nil
                loan.lastLoanInstallmentTxID = nil
                loan.lastLoanInstallmentWasAuto = false
            }
        }
        SharedExpenseAdjustmentStore.shared.cleanupDeletedTransaction(tx.id)
        context.delete(tx)
        recordSnapshot(context: context)
        try? context.save()
        reconcileDuplicates(context: context)
        notifyDataChanged()
    }

    /// Reverse the old effect, mutate, then apply the new one.
    static func edit(_ tx: MoneyTransaction, context: ModelContext, change: (MoneyTransaction) -> Void) {
        if tx.isPending {
            change(tx)
            try? context.save()
            notifyDataChanged()
            return
        }
        let oldAccountID = tx.accountID
        let oldToAccountID = tx.toAccountID
        applyBalance(tx, sign: -1, context: context)
        change(tx)
        if tx.accountID != oldAccountID, tx.balanceAdjustment != 0 {
            if let oldID = oldAccountID, let oldAccount = account(oldID, context: context) {
                oldAccount.balance -= tx.balanceAdjustment
            }
            tx.balanceAdjustment = 0
        }
        if tx.toAccountID != oldToAccountID, tx.toBalanceAdjustment != 0 {
            if let oldToID = oldToAccountID, let oldToAccount = account(oldToID, context: context) {
                oldToAccount.balance -= tx.toBalanceAdjustment
            }
            tx.toBalanceAdjustment = 0
        }
        applyBalance(tx, sign: 1, context: context)
        recordSnapshot(context: context)
        try? context.save()
        if tx.category == .visaTransfer { refreshCardReminders(context: context) }
        notifyDataChanged()
    }

    static func applyBalance(_ tx: MoneyTransaction, sign: Double, context: ModelContext) {
        let isCardPayment = tx.category == .visaTransfer
        let isInternal = tx.smsTransactionType == .internalTransfer || tx.category == .internalTransfer || isCardPayment
        let shouldApplyAccountBalances = tx.smsTransactionType != .unknown
            && !(isInternal && !isCardPayment && tx.toAccountID == nil && tx.goalID == nil)

        if shouldApplyAccountBalances {
            if let id = tx.accountID, let account = account(id, context: context) {
                if account.kind.isLiability {
                    account.balance += (tx.isIncome ? -tx.amount : tx.amount) * sign
                    if sign > 0 && tx.isIncome {
                        account.advanceDueDateIfPaid(on: tx.date, paymentAmount: tx.amount)
                    }
                } else {
                    account.balance += tx.signedAmount * sign
                }
            }
            // Internal transfers credit the destination account (paying down a loan or card reduces what's owed).
            if (isInternal || (tx.smsTransactionType == nil && tx.isTransfer)),
               let to = tx.toAccountID, to != tx.accountID, let dest = account(to, context: context) {
                dest.balance += (dest.kind.isLiability ? -tx.amount : tx.amount) * sign
                if sign > 0 && (dest.kind == .creditCard || dest.kind == .loan) {
                    // Paid in full / installment paid shortly before the due date → move the reminder to next month's due date.
                    dest.advanceDueDateIfPaid(on: tx.date, paymentAmount: tx.amount)
                }
            }
        }
        // Automatically update the linked savings goal when a transaction contributes to it.
        if let goalID = tx.goalID, let targetGoal = goal(goalID, context: context) {
            let currentCycle = Cycle.interval(containing: .now)
            let currentCycleKey = DateKeys.month(currentCycle.start)
            if targetGoal.monthKey != currentCycleKey {
                targetGoal.monthKey = currentCycleKey
                targetGoal.monthContributed = 0
            }
            targetGoal.saved = max(0, targetGoal.saved + tx.amount * sign)
            if currentCycle.contains(tx.date) || DateKeys.month(tx.date) == DateKeys.month(.now) {
                targetGoal.monthContributed = max(0, targetGoal.monthContributed + tx.amount * sign)
            }
        }
    }

    /// Applies a user correction to a transaction's SMS classification, bank, category, or destination account,
    /// updating account balances, budgets, and net worth consistently and optionally saving a scoped user rule.
    @discardableResult
    static func applyUserCorrection(
        to tx: MoneyTransaction,
        newType: SMSTransactionType,
        newBank: String? = nil,
        newCategory: SpendCategory? = nil,
        toAccountID: UUID? = nil,
        approveIfPending: Bool = false,
        rememberRule: Bool = false,
        context: ModelContext
    ) -> LedgerResult {
        let resolvedBank: String? = {
            if let newBank {
                let clean = newBank.trimmingCharacters(in: .whitespacesAndNewlines)
                return clean.isEmpty ? nil : clean
            }
            return tx.smsBank
        }()

        func mutate(_ target: MoneyTransaction) {
            target.smsTransactionType = newType
            target.isIncome = newType.isIncomeDirection
            target.smsBank = resolvedBank
            target.smsConfidence = .high
            target.smsClassificationReason = "Corrected by user to \(newType.title)"
            target.aiCategorized = false

            switch newType {
            case .transferIn, .transferOut:
                target.category = .transfers
                target.subcategory = nil
                target.toAccountID = nil
                target.goalID = nil
            case .internalTransfer:
                target.category = newCategory ?? .internalTransfer
                target.subcategory = nil
                if let toAccountID, toAccountID != target.accountID {
                    target.toAccountID = toAccountID
                } else if target.toAccountID == nil || target.toAccountID == target.accountID,
                          let recip = target.smsRecipientSuffix,
                          let matchedDest = SMSParser.findMatchingAccount(suffix: recip, excludingAccountID: target.accountID, in: context) {
                    target.toAccountID = matchedDest.id
                }
                if target.goalID == nil,
                   let matchedGoal = SMSParser.findMatchingGoal(suffix: target.smsRecipientSuffix, accountID: target.toAccountID, in: context),
                   matchedGoal.linkedAccountID == nil || matchedGoal.linkedAccountID != target.accountID {
                    target.goalID = matchedGoal.id
                }
            case .income:
                target.toAccountID = nil
                target.goalID = nil
                if let newCategory {
                    target.category = newCategory
                } else if !target.category.isIncomeCategory {
                    target.category = .income
                }
            case .fee:
                target.toAccountID = nil
                target.goalID = nil
                if let newCategory {
                    target.category = newCategory
                } else if target.category == .transfers || target.category == .internalTransfer || target.category.isIncomeCategory {
                    target.category = .bills
                }
            case .expense, .refund:
                target.toAccountID = nil
                target.goalID = nil
                if let newCategory {
                    target.category = newCategory
                } else if target.category == .transfers || target.category == .internalTransfer || target.category.isIncomeCategory {
                    target.category = Categorizer.guess(target.merchant) ?? .other
                }
            case .unknown:
                target.toAccountID = nil
                target.goalID = nil
                target.category = .other
                target.smsConfidence = .low
            }
        }

        var result = LedgerResult()
        if tx.isPending && approveIfPending && newType != .unknown {
            mutate(tx)
            result = approve(tx, context: context)
        } else {
            edit(tx, context: context) { target in
                mutate(target)
            }
            if !tx.isPending && tx.isSpending {
                result.alerts = checkBudgetAlerts(for: tx.category, context: context)
            }
        }

        return result
    }

    /// Records a transfer between two accounts.
    @discardableResult
    static func transfer(amount: Double, from: Account, to: Account, date: Date, note: String, context: ModelContext) -> LedgerResult {
        let matchedGoal = SMSParser.findMatchingGoal(accountID: to.id, in: context)
        let tx = MoneyTransaction(amount: amount, isIncome: false, merchant: "\(from.name) → \(to.name)", category: .internalTransfer,
                                  date: date, note: note, source: .transfer, accountID: from.id)
        tx.toAccountID = to.id
        tx.goalID = matchedGoal?.id
        return add(tx, context: context, checkDuplicates: false)
    }

    /// Returns true if `tx` is the most recent non-pending transaction affecting `accountID`
    /// (as either the source `accountID` or destination `toAccountID`).
    static func isLatestTransaction(_ tx: MoneyTransaction, forAccountID accountID: UUID, context: ModelContext) -> Bool {
        guard !tx.isPending, (tx.accountID == accountID || tx.toAccountID == accountID) else { return false }
        let txDate = tx.date
        let txID = tx.id
        let descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate { !$0.isPending && $0.date > txDate && $0.id != txID }
        )
        let newerTxs = (try? context.fetch(descriptor)) ?? []
        return !newerTxs.contains { $0.accountID == accountID || $0.toAccountID == accountID }
    }

    /// When the bank SMS includes the available balance, make the app's account match it.
    /// Updates the specified account's balance independently based on the SMS balance.
    @discardableResult
    static func syncBalanceForAccount(
        id: UUID,
        balance: Double,
        on tx: MoneyTransaction,
        isToAccount: Bool = false,
        context: ModelContext,
        force: Bool = false,
        onlyIfLatest: Bool = false
    ) -> Double? {
        guard force || AppSettings.smsSyncBalance, !tx.isPending, !tx.isCardLimitBalance,
              let account = account(id, context: context),
              (!account.kind.isLiability || account.kind == .creditCard) else { return nil }
        if onlyIfLatest && !isLatestTransaction(tx, forAccountID: id, context: context) {
            return nil
        }
        if account.kind == .creditCard && account.creditLimit > 0 {
            if balance > account.creditLimit {
                account.creditLimit = balance
            }
            let currentRemaining = account.cardRemainingBalance
            let diff = balance - currentRemaining
            if abs(diff) >= 0.0005 {
                account.balance = max(0, account.creditLimit - balance)
                if isToAccount {
                    tx.toBalanceAdjustment += diff
                } else {
                    tx.balanceAdjustment += diff
                }
                recordSnapshot(context: context)
                try? context.save()
                notifyDataChanged()
            }
            return balance
        }
        let diff = balance - account.balance
        if abs(diff) >= 0.0005 {
            account.balance = balance
            if isToAccount {
                tx.toBalanceAdjustment += diff
            } else {
                tx.balanceAdjustment += diff
            }
            recordSnapshot(context: context)
            try? context.save()
            notifyDataChanged()
        }
        return balance
    }

    /// When the bank SMS includes the available balance, make the app's account match it.
    /// For internal transfers, matches each account (source `accountID` and destination `toAccountID`)
    /// with its own respective balance from the SMS; balances are never merged or mixed.
    @discardableResult
    static func syncBalanceFromSMS(_ tx: MoneyTransaction, context: ModelContext, force: Bool = false, onlyIfLatest: Bool = false) -> Double? {
        var syncedPrimary: Double? = nil
        if let id = tx.accountID, let bal = tx.smsBalance {
            syncedPrimary = syncBalanceForAccount(id: id, balance: bal, on: tx, isToAccount: false, context: context, force: force, onlyIfLatest: onlyIfLatest)
        }
        if let toId = tx.toAccountID, let toBal = tx.smsToBalance, toId != tx.accountID {
            _ = syncBalanceForAccount(id: toId, balance: toBal, on: tx, isToAccount: true, context: context, force: force, onlyIfLatest: onlyIfLatest)
        }
        return syncedPrimary
    }

    static func account(_ id: UUID, context: ModelContext) -> Account? {
        let descriptor = FetchDescriptor<Account>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    static func goal(_ id: UUID, context: ModelContext) -> SavingsGoal? {
        let descriptor = FetchDescriptor<SavingsGoal>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    /// Account used for SMS imports: prioritizes card/account digits (e.g. matching a credit card),
    /// then the SMS sender bank (`hint` / `sender`), then the user's fallback choice.
    static func smsAccountID(context: ModelContext, digits: String?, hint: String?, sender: String? = nil) -> UUID? {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        // 1. Try finding by matching digits (prioritizes credit cards and matching bank)
        if let digits, !digits.isEmpty,
           let match = SMSParser.findMatchingAccount(forBank: hint, senderOrPhone: sender, digits: digits, in: context) {
            return match.id
        }
        if let digits, !digits.isEmpty,
           let match = SMSParser.findMatchingAccount(suffix: digits, in: context) {
            return match.id
        }
        // 2. Bank or sender without digits
        if let matchedByBank = SMSParser.findMatchingAccount(forBank: hint, senderOrPhone: sender, in: context) {
            return matchedByBank.id
        }
        if let fixed = AppSettings.smsAccountID, accounts.contains(where: { $0.id == fixed }) { return fixed }
        return defaultAccountID(context: context, hint: hint)
    }

    static func defaultAccountID(context: ModelContext, hint: String? = nil) -> UUID? {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        if let hint, !hint.isEmpty {
            if let matchedByBank = SMSParser.findMatchingAccount(forBank: hint, in: context) {
                return matchedByBank.id
            }
            let h = hint.lowercased()
            if let match = accounts.first(where: { $0.name.lowercased().contains(h) || (!$0.institution.isEmpty && h.contains($0.institution.lowercased())) || $0.institution.lowercased().contains(h) }) {
                return match.id
            }
        }
        return accounts.first(where: { $0.kind == .bank })?.id ?? accounts.first(where: { $0.kind == .cash })?.id
    }

    /// Cash/bank account used to pay a credit card (never a card or loan), matched by bank name when possible.
    static func defaultLiquidAccountID(context: ModelContext, hint: String? = nil) -> UUID? {
        let accounts = ((try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? [])
            .filter { $0.kind.isLiquid }
        if let hint, !hint.isEmpty {
            if let matchedByBank = SMSParser.findMatchingAccount(forBank: hint, in: context), matchedByBank.kind.isLiquid {
                return matchedByBank.id
            }
            let h = hint.lowercased()
            if let match = accounts.first(where: { $0.name.lowercased().contains(h) || (!$0.institution.isEmpty && (h.contains($0.institution.lowercased()) || $0.institution.lowercased().contains(h))) }) {
                return match.id
            }
        }
        if let fixed = AppSettings.smsAccountID, accounts.contains(where: { $0.id == fixed }) { return fixed }
        return accounts.first(where: { $0.kind == .bank })?.id ?? accounts.first?.id
    }

    /// Re-schedules Visa card and loan payment-due reminders (e.g. after a payment moved the due date).
    static func refreshCardReminders(context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        guard accounts.contains(where: { $0.kind.isLiability && $0.paymentDueReminder }) else { return }
        Notifier.rescheduleCreditCards(accounts)
    }

    // MARK: Duplicates

    /// Extracts the normalized SMS reference code for a transaction (from `smsReference` or `rawText`).
    static func effectiveReference(for tx: MoneyTransaction) -> String? {
        let direct = tx.smsReference?.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedBankRef: String? = {
            guard let raw = tx.rawText, !raw.isEmpty else { return nil }
            for chunk in raw.components(separatedBy: "\n\n---\n\n") {
                if let ref = SMSParser.referenceNumber(in: chunk)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !ref.isEmpty,
                   TransactionEnrichmentEngine.benefitPayCoreID(of: ref) == nil {
                    return ref
                }
            }
            return nil
        }()
        if let direct, !direct.isEmpty {
            // Never let a BenefitPay gateway ID shadow a real bank EFTS reference present in rawText.
            if TransactionEnrichmentEngine.benefitPayCoreID(of: direct) != nil, let parsedBankRef {
                return parsedBankRef
            }
            return direct
        }
        if let parsedBankRef {
            tx.smsReference = parsedBankRef
            return parsedBankRef
        }
        if let raw = tx.rawText, let parsedRef = SMSParser.referenceNumber(in: raw)?.trimmingCharacters(in: .whitespacesAndNewlines), !parsedRef.isEmpty {
            tx.smsReference = parsedRef
            return parsedRef
        }
        return nil
    }

    /// Strict Reference-Only Duplicate Detection:
    /// A transaction is flagged as a duplicate ONLY if it has a non-empty SMS reference code
    /// that matches the reference code of another transaction. All other conditions (amount, balance, merchant, date, etc.) are ignored.
    static func isLikelyDuplicate(_ tx: MoneyTransaction, context: ModelContext) -> Bool {
        guard let txRef = effectiveReference(for: tx), !txRef.isEmpty else {
            return false
        }
        let all = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        return all.contains { other in
            guard other.id != tx.id,
                  let otherRef = effectiveReference(for: other),
                  !otherRef.isEmpty else {
                return false
            }
            return otherRef.caseInsensitiveCompare(txRef) == .orderedSame
        }
    }

    /// Re-evaluates duplicate status across all stored transactions so that ONLY transactions sharing
    /// an identical non-empty SMS reference code remain flagged as `isPossibleDuplicate`.
    static func reconcileDuplicates(context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<MoneyTransaction>(sortBy: [SortDescriptor(\.date)]))) ?? []
        guard !all.isEmpty else { return }

        var refCounts: [String: Int] = [:]
        for tx in all {
            if let ref = effectiveReference(for: tx)?.uppercased(), !ref.isEmpty {
                refCounts[ref, default: 0] += 1
            }
        }

        var seenFirstForRef: Set<String> = []
        var changed = false
        for tx in all {
            guard let ref = effectiveReference(for: tx)?.uppercased(), !ref.isEmpty, (refCounts[ref] ?? 0) > 1 else {
                if tx.isPossibleDuplicate {
                    tx.isPossibleDuplicate = false
                    changed = true
                }
                continue
            }
            if !seenFirstForRef.contains(ref) {
                seenFirstForRef.insert(ref)
                if tx.isPossibleDuplicate {
                    tx.isPossibleDuplicate = false
                    changed = true
                }
            } else {
                if !tx.isPossibleDuplicate {
                    tx.isPossibleDuplicate = true
                    changed = true
                }
            }
        }
        if changed {
            try? context.save()
        }
    }

    // MARK: Budget alerts

    static func checkBudgetAlerts(for category: SpendCategory, context: ModelContext) -> [String] {
        let allBudgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        let matchingBudgets = allBudgets.filter { $0.limit > 0 && $0.includes(category) }
        guard !matchingBudgets.isEmpty else { return [] }
        let interval = Cycle.interval(containing: .now)
        let start = interval.start, end = interval.end
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>(predicate: #Predicate {
            $0.date >= start && $0.date < end && !$0.isIncome && !$0.isPending
        }))) ?? []
        let code = AppSettings.currency
        var messages: [String] = []
        for budget in matchingBudgets {
            let keys = Set(budget.categories.map(\.rawValue))
            let spent = txs.filter { $0.isSpending && keys.contains($0.categoryRaw) }.reduce(0) { $0 + $1.amount }
            let ratio = spent / budget.limit
            for threshold in [1.0, 0.8] where ratio >= threshold {
                let key = "alert-\(budget.id.uuidString)-\(DateKeys.month(.now))-\(Int(threshold * 100))"
                guard !UserDefaults.standard.bool(forKey: key) else { break }
                UserDefaults.standard.set(true, forKey: key)
                let left = budget.limit - spent
                let message = threshold >= 1
                    ? "\(budget.displayName) budget exceeded by \(Money.format(-left, code).replacingOccurrences(of: "−", with: ""))"
                    : "\(budget.displayName) is at \(Int(ratio * 100))% of budget. \(Money.format(left, code)) left."
                messages.append(message)
                if AppSettings.budgetAlerts {
                    Notifier.post(title: threshold >= 1 ? "Budget exceeded" : "Approaching your limit", body: message, id: key)
                }
                break
            }
        }
        return messages
    }

    // MARK: Bills & goals

    static func payBill(_ bill: Bill, accountID: UUID?, context: ModelContext) {
        let tx = MoneyTransaction(amount: bill.amount, isIncome: false, merchant: bill.name, category: bill.category,
                                  date: .now, source: .bill, accountID: accountID)
        tx.billID = bill.id
        tx.billExpectedAmount = bill.amount
        tx.billReviewStatusRaw = "confirmedBill"
        add(tx, context: context, checkDuplicates: false)
        bill.markPaid(date: .now, method: .manual, amount: bill.amount, txID: tx.id)
        try? context.save()
        let bills = (try? context.fetch(FetchDescriptor<Bill>())) ?? []
        Notifier.rescheduleBills(bills)
        notifyDataChanged()
    }

    static func unpayBill(_ bill: Bill, context: ModelContext) {
        if let txID = bill.lastPaidTxID {
            let descriptor = FetchDescriptor<MoneyTransaction>(predicate: #Predicate { $0.id == txID })
            if let tx = try? context.fetch(descriptor).first {
                delete(tx, context: context)
            }
        }
        bill.unmarkPaid()
        try? context.save()
        let bills = (try? context.fetch(FetchDescriptor<Bill>())) ?? []
        Notifier.rescheduleBills(bills)
        notifyDataChanged()
    }

    /// Automatically matches an incoming expense or SMS payment to an active bill or subscription
    /// using the weighted Subscription Matching Engine (or flags unregistered bills for Review).
    @discardableResult
    static func matchAndPayBillFromSMS(_ tx: MoneyTransaction, context: ModelContext) -> Bill? {
        SubscriptionMatchingEngine.matchAndApply(tx: tx, context: context)
    }

    // MARK: - Loan Installment Matching & Scheduled Auto-Deduction

    /// Matches an incoming SMS or manual transaction against Loan accounts using loan keywords/numbers
    /// (or explicit `toAccountID == loan.id`). Marks the loan installment paid for the current cycle
    /// and deduplicates against any automatic date-based installment so it is never deducted twice.
    @discardableResult
    static func matchAndApplyLoanInstallment(for tx: MoneyTransaction, context: ModelContext) -> Account? {
        guard !tx.isIncome, !tx.isPending, tx.amount > 0 else { return nil }
        let loans = ((try? context.fetch(FetchDescriptor<Account>())) ?? []).filter { $0.kind == .loan && $0.balance > 0.0005 }
        guard !loans.isEmpty else { return nil }

        let merchantLower = tx.merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawLower = (tx.rawText ?? "").lowercased()
        let refLower = (tx.smsReference ?? "").lowercased()
        let suffixLower = (tx.smsAccountSuffix ?? "").lowercased()

        let matchedLoan: Account? = loans.first { loan in
            if tx.toAccountID == loan.id { return true }
            let keywords = loan.loanKeywords
            guard !keywords.isEmpty else { return false }
            let keywordHit = keywords.contains { kw in
                let k = kw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !k.isEmpty else { return false }
                return merchantLower.contains(k) || rawLower.contains(k) || refLower.contains(k) || suffixLower.contains(k)
            }
            guard keywordHit else { return false }
            if loan.loanMonthlyInstallment > 0 {
                let diff = abs(tx.amount - loan.loanMonthlyInstallment)
                let maxAllowed = max(5.0, loan.loanMonthlyInstallment * 0.25)
                return diff <= maxAllowed
            }
            return true
        }

        guard let loan = matchedLoan else { return nil }

        // Deduplication: if this cycle was already paid...
        if loan.isLoanInstallmentPaidForCurrentCycle(now: tx.date) {
            if loan.lastLoanInstallmentWasAuto {
                if let autoTxID = loan.lastLoanInstallmentTxID, autoTxID != tx.id {
                    // Legacy auto transaction: delete it so the real SMS/manual transaction replaces it cleanly
                    let desc = FetchDescriptor<MoneyTransaction>(predicate: #Predicate { $0.id == autoTxID })
                    if let autoTx = try? context.fetch(desc).first {
                        delete(autoTx, context: context)
                    }
                } else if loan.lastLoanInstallmentTxID == nil {
                    // Silent auto-deduction already reduced loan & source account balances without a transaction;
                    // restore that earlier auto-deduction so this real SMS/manual transaction never deducts twice.
                    let prevAuto = loan.loanMonthlyInstallment > 0 ? loan.loanMonthlyInstallment : tx.amount
                    loan.balance += prevAuto
                    if let srcID = loan.loanAutoDeductAccountID, let src = account(srcID, context: context) {
                        src.balance += src.kind.isLiability ? -prevAuto : prevAuto
                    }
                }
            } else {
                // Already paid via SMS or manual payment in this cycle -> do not deduct a second time
                return loan
            }
        }

        if tx.toAccountID != loan.id {
            loan.balance = max(0, loan.balance - tx.amount)
        }
        loan.lastLoanInstallmentPaidAt = tx.date
        loan.lastLoanInstallmentTxID = tx.id
        loan.lastLoanInstallmentWasAuto = false
        loan.advanceDueDateIfPaid(on: tx.date, paymentAmount: tx.amount)
        try? context.save()
        refreshCardReminders(context: context)
        return loan
    }

    /// Processes all Loan accounts with `loanAutoDeduct == true`.
    /// When today is on or after the chosen installment date for the current cycle and no installment
    /// has been paid yet (via SMS or manual transaction), records the installment once and marks it paid.
    @discardableResult
    static func processScheduledLoanInstallments(context: ModelContext, now: Date = .now) -> [Account] {
        let loans = ((try? context.fetch(FetchDescriptor<Account>())) ?? []).filter {
            $0.kind == .loan && $0.loanAutoDeduct && $0.loanMonthlyInstallment > 0 && $0.balance > 0.0005
        }
        guard !loans.isEmpty else { return [] }

        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var processed: [Account] = []

        for loan in loans {
            // Never double-deduct if already paid this cycle (e.g. via SMS or previous auto-deduct)
            if loan.isLoanInstallmentPaidForCurrentCycle(now: now) { continue }

            // Check if the chosen installment day for this month has arrived
            let anchorDay = cal.component(.day, from: loan.paymentDueDate)
            let maxDay = cal.range(of: .day, in: .month, for: today)?.upperBound.advanced(by: -1) ?? 28
            var comps = cal.dateComponents([.year, .month], from: today)
            comps.day = min(max(1, anchorDay), maxDay)
            let scheduledThisMonth = cal.date(from: comps) ?? today
            guard today >= scheduledThisMonth || today >= cal.startOfDay(for: loan.paymentDueDate) else { continue }

            let payment = min(loan.balance, loan.loanMonthlyInstallment)
            guard payment > 0.0005 else { continue }

            // Deduct from loan remaining balance and selected source account directly
            // without creating a visible transaction entry in the Transactions list.
            loan.balance = max(0, loan.balance - payment)
            if let srcID = loan.loanAutoDeductAccountID, let src = account(srcID, context: context) {
                src.balance += src.kind.isLiability ? payment : -payment
            }
            loan.lastLoanInstallmentPaidAt = now
            loan.lastLoanInstallmentTxID = nil
            loan.lastLoanInstallmentWasAuto = true
            loan.advanceDueDateIfPaid(on: now, paymentAmount: payment)
            processed.append(loan)
        }

        if !processed.isEmpty {
            recordSnapshot(context: context)
            try? context.save()
            refreshCardReminders(context: context)
            notifyDataChanged()
        }
        return processed
    }

    static func contribute(to goal: SavingsGoal, amount: Double, fromAccountID: UUID?, context: ModelContext) {
        if let fromAccountID {
            let tx = MoneyTransaction(amount: amount, isIncome: false, merchant: "Saved to \(goal.name)",
                                      category: .internalTransfer, source: .transfer, accountID: fromAccountID)
            tx.goalID = goal.id
            if let linkedAcc = goal.linkedAccountID, linkedAcc != fromAccountID {
                tx.toAccountID = linkedAcc
            }
            add(tx, context: context, checkDuplicates: false)
        } else {
            let key = DateKeys.month(Cycle.interval(containing: .now).start)
            if goal.monthKey != key {
                goal.monthKey = key
                goal.monthContributed = 0
            }
            goal.monthContributed += amount
            goal.saved += amount
            try? context.save()
            notifyDataChanged()
        }
    }

    /// Reconciles every SavingsGoal's `saved` and `monthContributed` totals against approved
    /// transactions linked via `goalID`, ensuring no linked transfer or transaction is ever missed
    /// while preserving any manually entered initial saved balance.
    static func reconcileSavingsGoals(context: ModelContext, now: Date = .now) {
        let goals = (try? context.fetch(FetchDescriptor<SavingsGoal>())) ?? []
        guard !goals.isEmpty else { return }
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        let currentCycle = Cycle.interval(containing: now)
        let currentCycleKey = DateKeys.month(currentCycle.start)

        var totalByGoal: [UUID: Double] = [:]
        var cycleByGoal: [UUID: Double] = [:]
        for tx in txs where !tx.isPending {
            guard let gid = tx.goalID, tx.amount > 0 else { continue }
            totalByGoal[gid, default: 0] += tx.amount
            if currentCycle.contains(tx.date) {
                cycleByGoal[gid, default: 0] += tx.amount
            }
        }

        var changed = false
        for g in goals {
            let linkedTotal = totalByGoal[g.id] ?? 0
            let linkedCycle = cycleByGoal[g.id] ?? 0
            if linkedTotal > g.saved + 0.0005 {
                g.saved = linkedTotal
                changed = true
            }
            if g.monthKey != currentCycleKey {
                g.monthKey = currentCycleKey
                g.monthContributed = linkedCycle
                changed = true
            } else if linkedCycle > g.monthContributed + 0.0005 {
                g.monthContributed = linkedCycle
                changed = true
            }
        }
        if changed {
            try? context.save()
            notifyDataChanged()
        }
    }

    // MARK: Net worth history

    static func recordSnapshot(context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let included = accounts.filter(\.includeInNetWorth)
        let assets = included.filter { !$0.kind.isLiability }.reduce(0) { $0 + $1.balance }
        let liabilities = included.filter { $0.kind.isLiability }.reduce(0) { $0 + $1.netWorthLiabilityAmount }
        let day = Calendar.current.startOfDay(for: .now)
        let existing = (try? context.fetch(FetchDescriptor<NetWorthSnapshot>(predicate: #Predicate { $0.day == day }))) ?? []
        if let snap = existing.first {
            snap.assets = assets
            snap.liabilities = liabilities
        } else if !accounts.isEmpty {
            context.insert(NetWorthSnapshot(day: day, assets: assets, liabilities: liabilities))
        }
    }

    static func eraseAll(context: ModelContext) {
        try? context.delete(model: MoneyTransaction.self)
        try? context.delete(model: Account.self)
        try? context.delete(model: Budget.self)
        try? context.delete(model: SavingsGoal.self)
        try? context.delete(model: Bill.self)
        try? context.delete(model: NetWorthSnapshot.self)
        try? context.delete(model: ChatMessage.self)
        try? context.delete(model: CustomCategory.self)
        try? context.save()
        TransactionRuleStore.shared.deleteAll()
        Categorizer.UserCategoryLearningStore.shared.clearAll()
        SubscriptionLearningStore.shared.clearAll()
        SharedExpenseAdjustmentStore.shared.clearAll()
        SharedExpenseMemoryStore.shared.clearAll()
        WishlistStore.shared.clearAll()
        FinancialAlertStateStore.shared.clearAll()
        CategoryRegistry.shared.reload(context: context)
        Notifier.rescheduleBills([])
        notifyDataChanged()
    }

    static func notifyDataChanged() {
        NotificationCenter.default.post(name: .budgetDataDidChange, object: nil)
    }
}
