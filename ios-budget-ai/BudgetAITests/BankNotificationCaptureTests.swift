import Foundation
import SwiftData
import Testing
@testable import BudgetAI

@Suite(.serialized)
@MainActor
struct BankNotificationCaptureTests {

    private func makeCleanContext() -> ModelContext {
        let context = DataStore.shared.mainContext
        Categorizer.UserCategoryLearningStore.shared.clearAll()
        TransactionRuleStore.shared.deleteAll()
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        for t in txs { context.delete(t) }
        let accs = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        for a in accs { context.delete(a) }
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        for b in budgets { context.delete(b) }
        let goals = (try? context.fetch(FetchDescriptor<SavingsGoal>())) ?? []
        for g in goals { context.delete(g) }
        let bills = (try? context.fetch(FetchDescriptor<Bill>())) ?? []
        for bill in bills { context.delete(bill) }
        try? context.save()
        UserDefaults.standard.removeObject(forKey: Keys.smsAccountID)
        UserDefaults.standard.set(true, forKey: Keys.smsAutoApprove)
        UserDefaults.standard.set(false, forKey: Keys.sharedExpenseIntelligenceEnabled)
        return context
    }

    @Test func bankNotificationAppIdentifierInfersBahrainBanksAndExtractsDetails() async throws {
        let context = makeCleanContext()

        let bbkAcc = Account(name: "BBK Main", kind: .bank, institution: "BBK", balance: 1000.0)
        bbkAcc.smsMatch = "5544"
        let bisbAcc = Account(name: "BisB Account", kind: .bank, institution: "BisB", balance: 900.0)
        bisbAcc.smsMatch = "7788"
        let nbbAcc = Account(name: "NBB Visa", kind: .creditCard, institution: "NBB", balance: 50.0)
        nbbAcc.smsMatch = "4321"
        context.insert(bbkAcc)
        context.insert(bisbAcc)
        context.insert(nbbAcc)
        try? context.save()

        // 1. BisB outgoing Fawri+ notification with recipient name and masked IBAN
        let bisbNotif = TransactionCaptureInput(
            source: .bankNotification,
            title: "BisB Fawri+ Transfer",
            body: "BHD 25.000 debited from A/C ****7788 transferred to Ahmed Ali (IBAN BH**XXXX0846) Ref BISB991122.",
            sourceAppIdentifier: "com.bisb.mobile",
            receivedDate: Date(timeIntervalSince1970: 1_796_400_000),
            forceApprove: true
        )
        let bisbOutcome = await SMSImporter.importCapture(bisbNotif, context: context)
        let bisbTx = try #require(bisbOutcome.transaction)
        #expect(bisbTx.source == .bankNotification)
        #expect(bisbTx.sourceRaw == "BANK_NOTIFICATION")
        #expect(bisbTx.smsBank == "BisB")
        #expect(bisbTx.accountID == bisbAcc.id)
        #expect(bisbTx.counterpartyRecipientName == "Ahmed Ali")
        #expect(bisbTx.smsAccountSuffix == "7788")
        #expect(bisbTx.smsRecipientSuffix == "0846")
        #expect(bisbTx.smsReference == "BISB991122")
        #expect(bisbTx.notificationAppID == "com.bisb.mobile")
        #expect(!bisbTx.isIncome)

        // 2. BBK incoming transfer notification with sender name and masked IBANs
        let bbkNotif = TransactionCaptureInput(
            source: .bankNotification,
            title: "BBK Notification",
            body: "BHD 150.000 credited to A/C ****5544 received from Sara Hasan from IBAN BH**XXXX9012 Ref BBK884411.",
            sourceAppIdentifier: "com.bbk.mobile",
            receivedDate: Date(timeIntervalSince1970: 1_796_403_600),
            forceApprove: true
        )
        let bbkOutcome = await SMSImporter.importCapture(bbkNotif, context: context)
        let bbkTx = try #require(bbkOutcome.transaction)
        #expect(bbkTx.source == .bankNotification)
        #expect(bbkTx.smsBank == "BBK")
        #expect(bbkTx.accountID == bbkAcc.id)
        #expect(bbkTx.isIncome)
        #expect(bbkTx.counterpartySenderName == "Sara Hasan")
        #expect(bbkTx.smsAccountSuffix == "5544")
        #expect(bbkTx.smsRecipientSuffix != "5544")
        #expect(bbkTx.smsReference == "BBK884411")

        // 3. NBB card purchase notification with clean merchant extraction
        let nbbPurchase = TransactionCaptureInput(
            source: .bankNotification,
            title: "NBB Card Alert",
            body: "BHD 12.500 spent on card ending 4321 at Lulu Hypermarket Ref NBB771100.",
            sourceAppIdentifier: "com.nbb.mobile",
            receivedDate: Date(timeIntervalSince1970: 1_796_407_200),
            forceApprove: true
        )
        let nbbOutcome = await SMSImporter.importCapture(nbbPurchase, context: context)
        let nbbTx = try #require(nbbOutcome.transaction)
        #expect(nbbTx.smsBank == "NBB")
        #expect(nbbTx.accountID == nbbAcc.id)
        #expect(!nbbTx.isIncome)
        #expect(nbbTx.merchant.contains("Lulu Hypermarket"))
        #expect(nbbTx.smsReference == "NBB771100")

        // 4. Refund notification classified as credit/refund
        let nbbRefund = TransactionCaptureInput(
            source: .bankNotification,
            title: "NBB Refund",
            body: "Refund of BHD 6.000 credited to card ending 4321 from Talabat Ref NBBREF01.",
            sourceAppIdentifier: "com.nbb.mobile",
            receivedDate: Date(timeIntervalSince1970: 1_796_410_800),
            forceApprove: true
        )
        let refundOutcome = await SMSImporter.importCapture(nbbRefund, context: context)
        let refundTx = try #require(refundOutcome.transaction)
        #expect(refundTx.isIncome)
        #expect(refundTx.smsBank == "NBB")
    }

    @Test func smsThenBankNotificationEnrichesExistingTransactionWithoutDuplicating() async throws {
        let context = makeCleanContext()

        let bankAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 500.0)
        bankAcc.smsMatch = "1101"
        context.insert(bankAcc)
        try? context.save()

        let eventDate = Date()

        // Step 1: Bank SMS arrives first with amount, account, ref, and generic merchant
        let smsOutcome = await SMSImporter.importText(
            "Dear Customer, BHD 18.750 debited from A/C ****1101 for Card Purchase. Ref REF552211. Avbl Bal BHD 481.250.",
            context: context,
            forceApprove: true,
            sender: "BisB"
        )
        let firstTx = try #require(smsOutcome.transaction)
        #expect(firstTx.source == .sms)
        #expect(firstTx.smsBalance == 481.250)

        // User or rule sets category to dining
        firstTx.category = .dining
        try? context.save()

        // Step 2: Banking app notification arrives with rich merchant/recipient details & matching Ref
        let notifInput = TransactionCaptureInput(
            source: .bankNotification,
            title: "BisB Purchase Alert",
            body: "BHD 18.750 purchase at Caribou Coffee using card ****1101 Ref REF552211.",
            sourceAppIdentifier: "com.bisb.mobile",
            receivedDate: eventDate,
            forceApprove: true
        )
        let notifOutcome = await SMSImporter.importCapture(notifInput, context: context)
        #expect(notifOutcome.enrichedExisting)
        #expect(notifOutcome.transaction?.id == firstTx.id)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
        #expect(firstTx.category == .dining) // original classification preserved
        #expect(firstTx.merchant == "Caribou Coffee") // upgraded from generic placeholder
        #expect(firstTx.notificationTitle == "BisB Purchase Alert")
        #expect(firstTx.notificationAppID == "com.bisb.mobile")
        #expect(abs(bankAcc.balance - 481.250) < 0.01) // balance not deducted twice

        let provenance = TransactionEnrichmentEngine.decodeProvenance(firstTx.fieldProvenanceRaw)
        #expect(provenance["merchant"] == TxSource.bankNotification.rawValue)
    }

    @Test func notificationThenSMSEnrichesMissingBalanceAndPreservesSingleRecord() async throws {
        let context = makeCleanContext()

        let bbkAcc = Account(name: "BBK", kind: .bank, institution: "BBK", balance: 1000.0)
        bbkAcc.smsMatch = "5544"
        context.insert(bbkAcc)
        try? context.save()

        let eventDate = Date()

        // Step 1: Banking app notification arrives first without available balance
        let notifInput = TransactionCaptureInput(
            source: .bankNotification,
            title: "BBK Fawri+",
            body: "BHD 40.000 sent to Khalid Yusuf (IBAN BH**XXXX3399) from A/C ****5544.",
            sourceAppIdentifier: "com.bbk.mobile",
            receivedDate: eventDate,
            forceApprove: true
        )
        let firstOutcome = await SMSImporter.importCapture(notifInput, context: context)
        let firstTx = try #require(firstOutcome.transaction)
        #expect(firstTx.source == .bankNotification)
        #expect(firstTx.counterpartyRecipientName == "Khalid Yusuf")
        #expect(firstTx.smsBalance == nil)

        // Step 2: Matching SMS arrives within 2 minutes carrying Reference and Balance
        let smsOutcome = await SMSImporter.importText(
            "BBK: Transfer Out BHD 40.000 from A/C ****5544 to IBAN ending 3399 Ref BBKTX9901 Avbl Bal BHD 960.000",
            context: context,
            forceApprove: true,
            sender: "BBK"
        )
        #expect(smsOutcome.enrichedExisting)
        #expect(smsOutcome.transaction?.id == firstTx.id)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
        #expect(firstTx.counterpartyRecipientName == "Khalid Yusuf")
        #expect(firstTx.smsReference == "BBKTX9901")
        #expect(firstTx.smsBalance == 960.0)
    }

    @Test func distinctTransactionsWithSameAmountAreNotMergedWhenReferencesDiffer() async {
        let context = makeCleanContext()

        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 400.0)
        bisbAcc.smsMatch = "1101"
        context.insert(bisbAcc)
        try? context.save()

        let date = Date()

        let first = TransactionCaptureInput(
            source: .bankNotification,
            title: "BisB",
            body: "BHD 3.500 spent at Costa Coffee card ****1101 Ref REF-AAA-111.",
            sourceAppIdentifier: "com.bisb.mobile",
            receivedDate: date,
            forceApprove: true
        )
        let second = TransactionCaptureInput(
            source: .bankNotification,
            title: "BisB",
            body: "BHD 3.500 spent at Costa Coffee card ****1101 Ref REF-BBB-222.",
            sourceAppIdentifier: "com.bisb.mobile",
            receivedDate: date.addingTimeInterval(60),
            forceApprove: true
        )

        let r1 = await SMSImporter.importCapture(first, context: context)
        let r2 = await SMSImporter.importCapture(second, context: context)

        #expect(!r1.enrichedExisting)
        #expect(!r2.enrichedExisting)
        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 2)
    }

    @Test func fullIBANAndMaskedPrefixSuffixMatchingResolvesAccurateAccount() async throws {
        let context = makeCleanContext()

        // Two bank accounts ending with the SAME last 4 digits ("3876") at different banks:
        // Tiered Full IBAN matching must disambiguate BisB (BIBB) from BBK (BBKU).
        let bbkSameTail = Account(name: "BBK Savings", kind: .bank, institution: "BBK", balance: 400.0)
        bbkSameTail.iban = "BH22BBKU00100000993876"
        let bisbAcc = Account(name: "BisB Current", kind: .bank, institution: "BisB", balance: 1000.0)
        bisbAcc.iban = "BH85BIBB00100001233876"
        let ilaAcc = Account(name: "ila Bank", kind: .bank, institution: "ila", balance: 500.0)
        ilaAcc.iban = "BH79ABCO00100000991001"
        context.insert(bbkSameTail)
        context.insert(bisbAcc)
        context.insert(ilaAcc)
        try? context.save()

        let accounts = [bbkSameTail, bisbAcc, ilaAcc]

        // 1. Exact Full IBAN match
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH85BIBB00100001233876", in: accounts)?.id == bisbAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH79ABCO00100000991001", in: accounts)?.id == ilaAcc.id)

        // 2. Masked prefix + bank code + last-4 match disambiguates matching trailing digits
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH85BIBB******3876", in: accounts)?.id == bisbAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH22BBKU******3876", in: accounts)?.id == bbkSameTail.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH79ABCO******1001", in: accounts)?.id == ilaAcc.id)

        // 3. Single-sided incoming notification to ila (BH79ABCO******1001) from an external BisB IBAN (no matching BisB acc)
        context.delete(bisbAcc)
        try? context.save()

        let externalIncoming = TransactionCaptureInput(
            source: .bankNotification,
            title: "BenefitPay",
            body: """
            FAWRI+ Payment - BD 6.0 was credited:
            From IBAN: BH85BIBB******3876
            To IBAN: BH79ABCO******1001
            Reference no: 6378898449-BP1796572004A1MU
            Credited on: 06/12/2026 18:46
            """,
            sourceAppIdentifier: "bh.benefit.benefitpay",
            receivedDate: Date(),
            forceApprove: true
        )
        // Here bbkSameTail ends in 3876 (BBKU) != BH85BIBB******3876 (BIBB), so ONLY To IBAN matches ilaAcc!
        let outcome = await SMSImporter.importCapture(externalIncoming, context: context)
        let tx = try #require(outcome.transaction)
        #expect(tx.accountID == ilaAcc.id)
        #expect(tx.category != .internalTransfer)
        #expect(tx.isIncome)
        #expect(!tx.isPending)
    }

    @Test func benefitPayDualNotificationsCreateSingleInternalTransferWithAccurateAccounts() async throws {
        let context = makeCleanContext()

        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 1000.0)
        bisbAcc.iban = "BH85BIBB00100001233876"
        let ilaAcc = Account(name: "ila", kind: .bank, institution: "ila", balance: 500.0)
        ilaAcc.iban = "BH79ABCO00100000991001"
        context.insert(bisbAcc)
        context.insert(ilaAcc)
        try? context.save()

        let eventDate = Date(timeIntervalSince1970: 1_796_571_960) // 06/12/2026 18:46

        let creditedNotification = TransactionCaptureInput(
            source: .bankNotification,
            title: "BenefitPay",
            body: """
            FAWRI+ Payment - BD 6.0 was credited:
            From IBAN: BH85BIBB******3876
            To IBAN: BH79ABCO******1001
            Reference no: 6378898449-BP1796572004A1MU
            Credited on: 06/12/2026 18:46
            """,
            sourceAppIdentifier: "bh.benefit.benefitpay",
            receivedDate: eventDate,
            forceApprove: true
        )

        let debitedNotification = TransactionCaptureInput(
            source: .bankNotification,
            title: "BenefitPay",
            body: """
            FAWRI+ Payment - BD 6.0 was debited:
            From IBAN: BH85BIBB******3876
            To IBAN: BH79ABCO******1001
            Reference no: 6378898449-BP1796572004A1MU
            Debited on: 06/12/2026 18:46
            """,
            sourceAppIdentifier: "bh.benefit.benefitpay",
            receivedDate: eventDate,
            forceApprove: true
        )

        let res1 = await SMSImporter.importCapture(creditedNotification, context: context)
        let firstTx = try #require(res1.transaction)
        #expect(firstTx.category == .internalTransfer)
        #expect(firstTx.smsTransactionType == .internalTransfer)
        #expect(!firstTx.isIncome)
        #expect(firstTx.accountID == bisbAcc.id)
        #expect(firstTx.toAccountID == ilaAcc.id)
        #expect(!firstTx.isPending)

        let res2 = await SMSImporter.importCapture(debitedNotification, context: context)
        #expect(res2.enrichedExisting)
        #expect(res2.transaction?.id == firstTx.id)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
        #expect(abs(bisbAcc.balance - 994.0) < 0.01)
        #expect(abs(ilaAcc.balance - 506.0) < 0.01)
    }

    @Test func benefitPayNotificationAndBankSMSEnrichWithoutConflict() async throws {
        let context = makeCleanContext()

        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 900.0)
        bisbAcc.iban = "BH85BIBB00100001233876"
        bisbAcc.smsMatch = "3876"
        let ilaAcc = Account(name: "ila", kind: .bank, institution: "ila", balance: 500.0)
        ilaAcc.iban = "BH79ABCO00100000991001"
        ilaAcc.smsMatch = "1001"
        context.insert(bisbAcc)
        context.insert(ilaAcc)
        try? context.save()

        let eventDate = Date(timeIntervalSince1970: 1_796_571_960)

        // 1. BenefitPay notification arrives first
        let notif = TransactionCaptureInput(
            source: .bankNotification,
            title: "BenefitPay",
            body: """
            FAWRI+ Payment - BD 6.0 was credited:
            From IBAN: BH85BIBB******3876
            To IBAN: BH79ABCO******1001
            Reference no: 6378898449-BP1796572004A1MU
            Credited on: 06/12/2026 18:46
            """,
            sourceAppIdentifier: "bh.benefit.benefitpay",
            receivedDate: eventDate,
            forceApprove: true
        )
        let r1 = await SMSImporter.importCapture(notif, context: context)
        let tx = try #require(r1.transaction)
        #expect(tx.category == .internalTransfer)

        // 2. Bank debit SMS arrives next with base reference & balance
        let debitSMS = await SMSImporter.importText(
            "BisB: Fawri+ Transfer of BHD 6.000 from A/C ****3876 Ref 6378898449 on 06/12/2026 18:46. Avbl Bal BHD 894.000.",
            context: context,
            forceApprove: true,
            sender: "BisB"
        )
        #expect(debitSMS.enrichedExisting)
        #expect(debitSMS.transaction?.id == tx.id)

        // 3. Receiving bank credit SMS arrives with destination balance
        let creditSMS = await SMSImporter.importText(
            "ila: BD 6.000 credited to account ending 1001 Ref 6378898449 on 06/12/2026 18:46. Balance BD 506.000.",
            context: context,
            forceApprove: true,
            sender: "ila"
        )
        #expect(creditSMS.enrichedExisting)
        #expect(creditSMS.transaction?.id == tx.id)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
        #expect(tx.category == .internalTransfer)
        #expect(tx.accountID == bisbAcc.id)
        #expect(tx.toAccountID == ilaAcc.id)
        #expect(tx.smsBalance == 894.0)
        #expect(tx.smsToBalance == 506.0)
        #expect(abs(bisbAcc.balance - 894.0) < 0.01)
        #expect(abs(ilaAcc.balance - 506.0) < 0.01)
    }

    @Test func configuredFullIBANAndElidedIBANAndAmbiguousDigitsProtection() async throws {
        let context = makeCleanContext()

        // User's configured BisB account from Section 5
        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 880.0)
        bisbAcc.iban = "BH85BIBB00200001693876"
        bisbAcc.smsMatch = "3876"

        // Two unrelated accounts sharing last-4 digits "9999" without IBANs to test ambiguity guard
        let sharedA = Account(name: "Savings A", kind: .bank, institution: "", balance: 100.0)
        sharedA.smsMatch = "9999"
        let sharedB = Account(name: "Savings B", kind: .bank, institution: "", balance: 200.0)
        sharedB.smsMatch = "9999"

        context.insert(bisbAcc)
        context.insert(sharedA)
        context.insert(sharedB)
        try? context.save()

        let accounts = [bisbAcc, sharedA, sharedB]

        // 1. Complete vs elided/masked IBAN validation
        #expect(IBANMatcher.isCompleteIBAN("BH85BIBB00200001693876"))
        #expect(!IBANMatcher.isCompleteIBAN("BH85BIBB3876"))
        #expect(!IBANMatcher.isCompleteIBAN("BH85BIBB******3876"))

        // 2. Full IBAN, spaced IBAN, masked IBAN, elided IBAN, and suffix matching
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH85BIBB00200001693876", in: accounts)?.id == bisbAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "bh85 bibb 0020 0001 6938 76", in: accounts)?.id == bisbAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH85BIBB******3876", in: accounts)?.id == bisbAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH85BIBB3876", in: accounts)?.id == bisbAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "****3876", in: accounts)?.id == bisbAcc.id)

        // 3. Masked IBAN stored directly in account.iban (e.g. "BH65ABCO******1101" or "BH65ABCO**1101")
        let maskedIlaAcc = Account(name: "ila Masked", kind: .bank, institution: "ila", balance: 300.0)
        maskedIlaAcc.iban = "BH65ABCO******1101"
        let shortMaskedIlaAcc = Account(name: "ila Short Masked", kind: .bank, institution: "ila", balance: 300.0)
        shortMaskedIlaAcc.iban = "BH65ABCO**1101"
        let wrongSuffixIlaAcc = Account(name: "ila Other", kind: .bank, institution: "ila", balance: 300.0)
        wrongSuffixIlaAcc.iban = "BH65ABCO******2202"
        context.insert(maskedIlaAcc)
        context.insert(shortMaskedIlaAcc)
        context.insert(wrongSuffixIlaAcc)
        try? context.save()

        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH65ABCO00000000001101", in: [maskedIlaAcc, wrongSuffixIlaAcc])?.id == maskedIlaAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH65ABCO**********1101", in: [maskedIlaAcc, wrongSuffixIlaAcc])?.id == maskedIlaAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH65ABCO1101", in: [maskedIlaAcc, wrongSuffixIlaAcc])?.id == maskedIlaAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "****1101", in: [maskedIlaAcc, wrongSuffixIlaAcc])?.id == maskedIlaAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH65ABCO00000000001101", in: [shortMaskedIlaAcc, wrongSuffixIlaAcc])?.id == shortMaskedIlaAcc.id)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "BH65ABCO******1101", in: [shortMaskedIlaAcc, wrongSuffixIlaAcc])?.id == shortMaskedIlaAcc.id)

        // 4. Ambiguous last-4 digits across multiple accounts must NOT select an account arbitrarily
        #expect(IBANMatcher.bestMatchingAccount(forToken: "****9999", in: accounts) == nil)
        #expect(IBANMatcher.bestMatchingAccount(forToken: "9999", in: accounts) == nil)
    }

    @Test func realWorldInternalTransferFourMessagesProduceSingleTransaction() async throws {
        // Tests Section 7 verbatim in BOTH SMS-first and Notification-first arrival orders
        for smsFirst in [true, false] {
            let context = makeCleanContext()

            let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 876.631)
            bisbAcc.iban = "BH85BIBB00200001693876"
            bisbAcc.smsMatch = "3876"

            let ilaAcc = Account(name: "ila Bank", kind: .bank, institution: "ila", balance: 880.174)
            ilaAcc.iban = "BH65ABCO00000000001101"
            ilaAcc.smsMatch = "1101"

            context.insert(bisbAcc)
            context.insert(ilaAcc)
            try? context.save()

            let notif1 = TransactionCaptureInput(
                source: .bankNotification,
                title: "BenefitPay",
                body: """
                FAWRI+ Payment - BD 0.1 was credited to:ila Bank
                From IBAN: BH85BIBB3876
                To IBAN: BH65ABCO1101
                Reference no: 6376621334-BP1796532530BB3B
                Credited on: 06/12/2026 07:48
                """,
                sourceAppIdentifier: "bh.benefit.benefitpay",
                forceApprove: true
            )

            let notif2 = TransactionCaptureInput(
                source: .bankNotification,
                title: "BenefitPay",
                body: """
                FAWRI+ Payment - BD 0.1 received from: Bisb
                From IBAN: BH85BIBB3876
                To IBAN: BH65ABCO1101
                Reference no: 6376621379-BP1796532530BB3B-R
                Credited on: 06/12/2026 07:48
                """,
                sourceAppIdentifier: "bh.benefit.benefitpay",
                forceApprove: true
            )

            let sms1 = "Success! Fawri+ transfer of BHD 0.100 from IBAN ****3876 credited to BHD Ac on 06/12/2026 07:48 Ref BIB103KBO000M9NO Balance BHD 880.274 Enquiry 17123456"
            let sms2 = "Fawri+ payment BHD0.100, ref: BIB103KBO000M9NO was credited to IBAN ending 1101 on 2026/12/06 07:48. Balance BHD876.531. Tel: 17515151"

            if smsFirst {
                _ = await SMSImporter.importText(sms1, context: context, forceApprove: true)
                _ = await SMSImporter.importText(sms2, context: context, forceApprove: true)
                _ = await SMSImporter.importCapture(notif1, context: context)
                _ = await SMSImporter.importCapture(notif2, context: context)
            } else {
                _ = await SMSImporter.importCapture(notif1, context: context)
                _ = await SMSImporter.importCapture(notif2, context: context)
                _ = await SMSImporter.importText(sms1, context: context, forceApprove: true)
                _ = await SMSImporter.importText(sms2, context: context, forceApprove: true)
            }

            let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
            #expect(allTxs.count == 1)
            let tx = try #require(allTxs.first)
            #expect(tx.category == .internalTransfer)
            #expect(tx.smsTransactionType == .internalTransfer)
            #expect(!tx.isIncome)
            #expect(TransactionEnrichmentEngine.normalizedMinorUnits(tx.amount) == 100)
            #expect(tx.accountID == bisbAcc.id)
            #expect(tx.toAccountID == ilaAcc.id)
            #expect(tx.smsReference == "BIB103KBO000M9NO")
            #expect(tx.notificationReference?.contains("6376621334-BP1796532530BB3B") == true)
            #expect(tx.notificationReference?.contains("6376621379-BP1796532530BB3B-R") == true)
            #expect(tx.senderAccountOrIBAN == "BH85BIBB3876")
            #expect(tx.recipientAccountOrIBAN == "BH65ABCO1101")
            #expect(tx.smsBalance == 876.531)
            #expect(tx.smsToBalance == 880.274)
            let smsChunks = (tx.rawText ?? "").components(separatedBy: "\n\n---\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            #expect(smsChunks.count == 2)
            #expect(!smsChunks.contains(where: { $0.contains("FAWRI+ Payment - BD 0.1") }))
            #expect(tx.notificationBody?.contains("FAWRI+ Payment - BD 0.1") == true)
        }
    }

    @Test func realWorldCaseAIncomingTransferEnrichesSenderNajeebAndIBANs() async throws {
        let context = makeCleanContext()

        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 856.631)
        bisbAcc.iban = "BH85BIBB00200001693876"
        bisbAcc.smsMatch = "3876"
        context.insert(bisbAcc)
        try? context.save()

        let sms = "Fawri+ payment BHD20.000 received from IBAN 0020 to IBAN 3876 ref. ALS103KBN005A0I4 on 2026/12/05 20:44. Balance BHD876.631. Tel 17515151"
        let smsRes = await SMSImporter.importText(sms, context: context, forceApprove: true)
        let smsTx = try #require(smsRes.transaction)
        let originalCategory = smsTx.category
        #expect(smsTx.isIncome)
        #expect(smsTx.accountID == bisbAcc.id)

        let notif = TransactionCaptureInput(
            source: .bankNotification,
            body: """
            FAWRI+ Payment - BD 20.0 received from: Najeeb
            From IBAN: BH69ALSA0020
            TO IBAN: BH85BIBB3876
            Reference no: 6375374064-BP17964926713BZV-R
            Credited on: 05/12/2026 20:44
            """,
            forceApprove: true
        )
        let notifRes = await SMSImporter.importCapture(notif, context: context)
        #expect(notifRes.enrichedExisting)
        #expect(notifRes.transaction?.id == smsTx.id)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
        #expect(smsTx.isIncome)
        #expect(smsTx.category == originalCategory)
        #expect(smsTx.counterpartySenderName == "Najeeb")
        #expect(smsTx.merchant == "Najeeb")
        #expect(smsTx.senderAccountOrIBAN == "BH69ALSA0020")
        #expect(smsTx.recipientAccountOrIBAN == "BH85BIBB3876")
        #expect(smsTx.smsReference == "ALS103KBN005A0I4")
        #expect(smsTx.notificationReference == "6375374064-BP17964926713BZV-R")
        let smsChunks = (smsTx.rawText ?? "").components(separatedBy: "\n\n---\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        #expect(smsChunks.count == 1)
        #expect(!smsChunks[0].contains("FAWRI+ Payment - BD 20.0"))
        #expect(smsTx.notificationBody?.contains("received from: Najeeb") == true)
    }

    @Test func realWorldCaseBMerchantPaymentEnrichesShopNameAndPhoneAndStaysOutgoing() async throws {
        let context = makeCleanContext()

        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 858.381)
        bisbAcc.iban = "BH85BIBB00200001693876"
        bisbAcc.smsMatch = "3876"
        context.insert(bisbAcc)
        try? context.save()

        let sms = "Fawri+ payment BHD1.750, ref: BIB103KBN000JYL5 was credited to IBAN ending 0000 on 2026/12/05 19:05. Balance BHD856.631. Tel: 17515151"
        let smsRes = await SMSImporter.importText(sms, context: context, forceApprove: true)
        let smsTx = try #require(smsRes.transaction)
        let originalCategory = smsTx.category
        #expect(!smsTx.isIncome)

        let notif = TransactionCaptureInput(
            source: .bankNotification,
            body: """
            FAWRI+ Payment - BD 1.75 was credited to:tood one mart
            From IBAN: BH85BIBB3876
            TO IBAN: BH89ALSA0000
            Tel: +97335172088
            Reference no: 6374808110-BP17964867185NPJ
            Credited on: 05/12/2026 19:05
            """,
            forceApprove: true
        )
        let notifRes = await SMSImporter.importCapture(notif, context: context)
        #expect(notifRes.enrichedExisting)
        #expect(notifRes.transaction?.id == smsTx.id)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
        #expect(!smsTx.isIncome)
        #expect(smsTx.category == originalCategory)
        #expect(smsTx.merchant == "tood one mart")
        #expect(smsTx.counterpartyRecipientName == "tood one mart")
        #expect(smsTx.counterpartyPhone == "+97335172088")
        #expect(smsTx.senderAccountOrIBAN == "BH85BIBB3876")
        #expect(smsTx.recipientAccountOrIBAN == "BH89ALSA0000")
        #expect(smsTx.smsReference == "BIB103KBN000JYL5")
        #expect(smsTx.notificationReference == "6374808110-BP17964867185NPJ")
        let smsChunks = (smsTx.rawText ?? "").components(separatedBy: "\n\n---\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        #expect(smsChunks.count == 1)
        #expect(!smsChunks[0].contains("FAWRI+ Payment - BD 1.75"))
        #expect(smsTx.notificationBody?.contains("credited to:tood one mart") == true)
    }

    @Test func realWorldCaseCMisleadingWasCreditedWordingIsOutgoingWhenUserOwnsSenderIBAN() async throws {
        let context = makeCleanContext()

        // User ONLY owns BisB ending in 3876; BH79ABCO1001 is an external recipient account
        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 500.0)
        bisbAcc.iban = "BH85BIBB00200001693876"
        bisbAcc.smsMatch = "3876"
        context.insert(bisbAcc)
        try? context.save()

        let notif = TransactionCaptureInput(
            source: .bankNotification,
            body: """
            FAWRI+ Payment - BD 6.0 was credited:
            From IBAN: BH85BIBB3876
            To IBAN: BH79ABCO1001
            Reference no: 6378898449-BP1796572004A1MU
            Credited on: 06/12/2026 18:46
            """,
            forceApprove: true
        )
        let res = await SMSImporter.importCapture(notif, context: context)
        let tx = try #require(res.transaction)

        #expect(tx.accountID == bisbAcc.id)
        #expect(!tx.isIncome)
        #expect(tx.smsTransactionType == .transferOut)
        #expect(tx.category == .transfers)
        #expect(tx.senderAccountOrIBAN == "BH85BIBB3876")
        #expect(tx.recipientAccountOrIBAN == "BH79ABCO1001")
    }

    @Test func sameAmountSameMinuteDifferentRecipientsNeverMerge() async throws {
        let context = makeCleanContext()

        let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 500.0)
        bisbAcc.iban = "BH85BIBB00200001693876"
        bisbAcc.smsMatch = "3876"
        context.insert(bisbAcc)
        try? context.save()

        // SMS transfer to IBAN ending 0001 at 19:05
        _ = await SMSImporter.importText(
            "Fawri+ payment BHD5.000, ref: BIB103KBN000AAA1 was credited to IBAN ending 0001 on 2026/12/05 19:05. Balance BHD495.000. Tel: 17515151",
            context: context,
            forceApprove: true
        )

        // Separate notification in the SAME minute for the SAME amount, but to a DIFFERENT recipient IBAN (9999)
        let secondNotif = TransactionCaptureInput(
            source: .bankNotification,
            body: """
            FAWRI+ Payment - BD 5.0 was credited to:Shop Two
            From IBAN: BH85BIBB3876
            TO IBAN: BH89ALSA9999
            Reference no: 6374808999-BP1796486718ZZZZ
            Credited on: 05/12/2026 19:05
            """,
            forceApprove: true
        )
        let r2 = await SMSImporter.importCapture(secondNotif, context: context)
        #expect(!r2.enrichedExisting)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 2)
    }

    @Test func internalTransferBankAlertsViaNotificationIntentAssignBalancesToCorrectAccounts() async throws {
        // Reproduces user's screenshot scenario where BisB & ila alerts also arrive via bankNotification
        // (and verifies BenefitPay notifications + single-IBAN BisB/ila alerts always assign balances to the matching account).
        for orderReversed in [false, true] {
            let context = makeCleanContext()

            let bisbAcc = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 868.631)
            bisbAcc.iban = "BH85BIBB00200001693876"
            bisbAcc.smsMatch = "3876"

            let ilaAcc = Account(name: "ila", kind: .bank, institution: "ila", balance: 880.274)
            ilaAcc.iban = "BH65ABCO00000000001101"
            ilaAcc.smsMatch = "1101"

            context.insert(bisbAcc)
            context.insert(ilaAcc)
            try? context.save()

            let bpCreditNotif = TransactionCaptureInput(
                source: .bankNotification,
                title: "BenefitPay",
                body: """
                FAWRI+ Payment - BD 0.1 was credited to:ila Bank
                From IBAN: BH85BIBB******3876
                To IBAN: BH65ABCO******1101
                Reference no: 6381719201-BP1796637805XOYJ-R
                Credited on: 06/12/2026 07:48
                """,
                sourceAppIdentifier: "bh.benefit.benefitpay",
                forceApprove: true
            )

            let bpDebitNotif = TransactionCaptureInput(
                source: .bankNotification,
                title: "BenefitPay",
                body: """
                FAWRI+ Payment - BD 0.1 received from: Bisb
                From IBAN: BH85BIBB******3876
                To IBAN: BH65ABCO******1101
                Reference no: 6381719121-BP1796637805XOYJ
                Credited on: 06/12/2026 07:48
                """,
                sourceAppIdentifier: "bh.benefit.benefitpay",
                forceApprove: true
            )

            let ilaAlertViaNotif = TransactionCaptureInput(
                source: .bankNotification,
                body: "Success! Fawri+ transfer of BHD 0.100 from IBAN ****3876 credited to BHD Ac on 06/12/2026 07:48 Ref BIB103KBP000SR52 Balance BHD 880.374 Enquiry 17123456",
                forceApprove: true
            )

            let bisbAlertViaNotif = TransactionCaptureInput(
                source: .bankNotification,
                body: "Fawri+ payment BHD0.100, ref: BIB103KBP000SR52 was credited to IBAN ending 1101 on 2026/12/06 07:48. Balance BHD868.531. Tel: 17515151",
                forceApprove: true
            )

            if orderReversed {
                _ = await SMSImporter.importCapture(ilaAlertViaNotif, context: context)
                _ = await SMSImporter.importCapture(bisbAlertViaNotif, context: context)
                _ = await SMSImporter.importCapture(bpCreditNotif, context: context)
                _ = await SMSImporter.importCapture(bpDebitNotif, context: context)
            } else {
                _ = await SMSImporter.importCapture(bpCreditNotif, context: context)
                _ = await SMSImporter.importCapture(bpDebitNotif, context: context)
                _ = await SMSImporter.importCapture(ilaAlertViaNotif, context: context)
                _ = await SMSImporter.importCapture(bisbAlertViaNotif, context: context)
            }

            let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
            #expect(allTxs.count == 1)
            let tx = try #require(allTxs.first)
            #expect(tx.category == .internalTransfer)
            #expect(tx.accountID == bisbAcc.id)
            #expect(tx.toAccountID == ilaAcc.id)
            #expect(tx.smsBalance == 868.531)
            #expect(tx.smsToBalance == 880.374)
            #expect(abs(bisbAcc.balance - 868.531) < 0.01)
            #expect(abs(ilaAcc.balance - 880.374) < 0.01)
            let smsChunks = (tx.rawText ?? "").components(separatedBy: "\n\n---\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            #expect(smsChunks.count == 2)
            #expect(!smsChunks.contains(where: { $0.contains("BP1796637805XOYJ") }))
            #expect(tx.notificationBody?.contains("BP1796637805XOYJ") == true)
        }
    }

    @Test func smsTransactionTimeOverridesPhoneTimeAcrossAllDateFormats() async throws {
        let cal = Calendar.current

        // 1. 12-hour PM with single-digit hour & "at": "on 07/12/2026 at 2:15 PM"
        let pmRes = SMSParser.extractDateAndTime(in: "Card ending 1234 used for BHD 10.000 at MUHARRAQ CLUB SERVICE STATIA BH on 07/12/2026 at 2:15 PM")
        let pmDate = try #require(pmRes.date)
        #expect(pmRes.time == "14:15")
        #expect(cal.component(.hour, from: pmDate) == 14)
        #expect(cal.component(.minute, from: pmDate) == 15)

        // 2. 12-hour PM directly after numeric date: "07/12/2026 02:15 PM"
        let inlinePM = SMSParser.extractDateAndTime(in: "Purchase BHD 10.000 at Station on 07/12/2026 02:15 PM")
        let inlinePMDate = try #require(inlinePM.date)
        #expect(inlinePM.time == "14:15")
        #expect(cal.component(.hour, from: inlinePMDate) == 14)
        #expect(cal.component(.minute, from: inlinePMDate) == 15)

        // 3. Yearless dd/MM with time: "on 07/12 at 09:05"
        let yearless = SMSParser.extractDateAndTime(in: "Purchase BHD 10.000 at MUHARRAQ CLUB SERVICE STATIA on 07/12 at 9:05")
        let yearlessDate = try #require(yearless.date)
        #expect(yearless.time == "09:05")
        #expect(cal.component(.month, from: yearlessDate) == 12)
        #expect(cal.component(.day, from: yearlessDate) == 7)
        #expect(cal.component(.hour, from: yearlessDate) == 9)
        #expect(cal.component(.minute, from: yearlessDate) == 5)

        // 4. Dot-separated & month-first & ISO-T date formats
        let dotRes = SMSParser.extractDateAndTime(in: "BHD 10.000 on 07.12.2026 16:40")
        #expect(dotRes.time == "16:40")
        #expect(cal.component(.hour, from: try #require(dotRes.date)) == 16)

        let monthFirstRes = SMSParser.extractDateAndTime(in: "BHD 10.000 on Dec 07, 2026 at 3:45 PM")
        #expect(monthFirstRes.time == "15:45")
        #expect(cal.component(.hour, from: try #require(monthFirstRes.date)) == 15)

        let isoRes = SMSParser.extractDateAndTime(in: "BHD 10.000 at Station 2026-12-07T14:18:30")
        #expect(isoRes.time == "14:18:30")
        #expect(cal.component(.hour, from: try #require(isoRes.date)) == 14)
        #expect(cal.component(.minute, from: try #require(isoRes.date)) == 18)

        // 5. Time-only SMS uses SMS time instead of phone clock when imported
        let context = makeCleanContext()
        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 500.0)
        bisb.smsMatch = "3876"
        context.insert(bisb)
        try? context.save()

        let timeOnlyOutcome = await SMSImporter.importText(
            "BisB: Purchase of BHD 10.000 at MUHARRAQ CLUB SERVICE STATIA BH using card 3876 at 11:22. Avl Bal BHD 490.000. Tel: 17515151",
            context: context,
            forceApprove: true
        )
        let timeOnlyTx = try #require(timeOnlyOutcome.transaction)
        #expect(cal.component(.hour, from: timeOnlyTx.date) == 11)
        #expect(cal.component(.minute, from: timeOnlyTx.date) == 22)

        // 6. Notification received earlier with phone timestamp (no time in body) -> enriched SMS updates tx.date to SMS time
        let latePhoneTime = cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 15, minute: 6))!
        let earlyNotif = TransactionCaptureInput(
            source: .bankNotification,
            title: "BisB Card Alert",
            body: "BHD 11.500 spent on card ****3876 at MUHARRAQ CLUB SERVICE STATIA BH Ref BIB998877",
            sourceAppIdentifier: "com.bisb.mobile",
            receivedDate: latePhoneTime,
            forceApprove: true
        )
        let nOutcome = await SMSImporter.importCapture(earlyNotif, context: context)
        let nTx = try #require(nOutcome.transaction)
        #expect(cal.component(.hour, from: nTx.date) == 15)

        let actualSMS = await SMSImporter.importText(
            "BisB: Purchase of BHD 11.500 at MUHARRAQ CLUB SERVICE STATIA BH using card 3876 on 07/12/2026 14:12. Ref: BIB998877. Avl Bal BHD 490.000. Tel: 17515151",
            context: context,
            forceApprove: true
        )
        let updatedTx = try #require(actualSMS.transaction)
        #expect(updatedTx.id == nTx.id)
        #expect(cal.component(.hour, from: updatedTx.date) == 14)
        #expect(cal.component(.minute, from: updatedTx.date) == 12)
    }

    @Test func shortcutsFastBackgroundModeProcessesSMSAndNotificationsDeterministically() async throws {
        let context = makeCleanContext()

        let bisb = Account(name: "BisB", kind: .bank, institution: "BisB", balance: 856.631)
        bisb.iban = "BH85BIBB00200001693876"
        bisb.smsMatch = "3876"
        context.insert(bisb)
        try? context.save()

        let notifInput = TransactionCaptureInput(
            source: .bankNotification,
            title: "BenefitPay",
            body: """
            FAWRI+ Payment - BD 1.75 was credited to:tood one mart
            From IBAN: BH85BIBB******3876
            TO IBAN: BH89ALSA******0000
            Tel: +97335172088
            Reference no: 6374808110-BP17964867185NPJ
            Credited on: 05/12/2026 19:05
            """,
            sourceAppIdentifier: "bh.benefit.benefitpay",
            forceApprove: true,
            autoCaptureLocation: false,
            fastBackgroundMode: true
        )
        let notifOutcome = await SMSImporter.importCapture(notifInput, context: context)
        let notifTx = try #require(notifOutcome.transaction)
        #expect(notifTx.accountID == bisb.id)
        #expect(!notifTx.isIncome)
        #expect(notifTx.merchant.lowercased().contains("tood one mart"))

        let smsOutcome = await SMSImporter.importText(
            "Fawri+ payment BHD1.750, ref: BIB103KBN000JYL5 was credited to IBAN ending 0000 on 2026/12/05 19:05. Balance BHD854.881. Tel: 17515151",
            context: context,
            forceApprove: true,
            autoCaptureLocation: true,
            source: .sms,
            fastBackgroundMode: true
        )
        let mergedTx = try #require(smsOutcome.transaction)
        #expect(mergedTx.id == notifTx.id)
        #expect(smsOutcome.enrichedExisting)

        let allTxs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        #expect(allTxs.count == 1)
    }
}
