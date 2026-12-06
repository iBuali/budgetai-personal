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
}
