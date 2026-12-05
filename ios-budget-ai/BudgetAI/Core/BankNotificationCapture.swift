import Foundation
import SwiftData

// MARK: - Shared Transaction Capture Input (SMS + Bank Notification)

/// Shared input passed into FALAK's existing `SMSImporter` + `SMSParser` pipeline
/// from both SMS automations and iOS Shortcuts bank notification automations.
struct TransactionCaptureInput: Hashable, Sendable {
    var source: TxSource
    var title: String?
    var body: String
    var sourceAppIdentifier: String?
    var receivedDate: Date?
    var sender: String?
    var manualBank: String?
    var accountID: UUID?
    var forceApprove: Bool
    var location: String?
    var latitude: Double?
    var longitude: Double?
    var autoCaptureLocation: Bool

    init(
        source: TxSource,
        title: String? = nil,
        body: String,
        sourceAppIdentifier: String? = nil,
        receivedDate: Date? = nil,
        sender: String? = nil,
        manualBank: String? = nil,
        accountID: UUID? = nil,
        forceApprove: Bool = false,
        location: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        autoCaptureLocation: Bool = false
    ) {
        self.source = source
        self.title = title
        self.body = body
        self.sourceAppIdentifier = sourceAppIdentifier
        self.receivedDate = receivedDate
        self.sender = sender
        self.manualBank = manualBank
        self.accountID = accountID
        self.forceApprove = forceApprove
        self.location = location
        self.latitude = latitude
        self.longitude = longitude
        self.autoCaptureLocation = autoCaptureLocation
    }

    /// Combines notification title + body cleanly for the shared `SMSParser` when `title` adds useful context.
    var composedText: String {
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source == .bankNotification else { return cleanBody }
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if cleanTitle.isEmpty { return cleanBody }
        if cleanBody.localizedCaseInsensitiveContains(cleanTitle) { return cleanBody }
        return "\(cleanTitle)\n\(cleanBody)"
    }

    /// Maps known banking app bundle identifiers or notification titles to canonical bank names.
    static func inferBank(fromAppIdentifier appID: String?, title: String?) -> String? {
        let combined = [appID, title]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !combined.isEmpty else { return nil }

        let mappings: [(tokens: [String], bank: String)] = [
            (["com.bbk", "bbk", "bank of bahrain and kuwait"], "BBK"),
            (["com.bisb", "bisb", "bahrain islamic"], "BisB"),
            (["com.nbb", "nbbonline", "national bank of bahrain", "nbb mobile"], "NBB"),
            (["ila", "alab", "bank abc", "arab banking corporation"], "ila"),
            (["khaleeji", "khcb"], "Khaleeji"),
            (["benefitpay", "bh.benefit", "benefit"], "BenefitPay"),
            (["alsalam", "al salam"], "Al Salam"),
            (["kfh", "kuwait finance"], "KFH"),
            (["aub", "ahli united"], "AUB"),
            (["stcpay", "stc pay"], "STC Pay"),
            (["beyonmoney", "beyon money"], "Beyon Money"),
            (["credimax"], "CrediMax")
        ]

        for mapping in mappings {
            if mapping.tokens.contains(where: { token in
                if token.count <= 3 {
                    return combined.range(of: "\\b\(NSRegularExpression.escapedPattern(for: token))\\b", options: .regularExpression) != nil
                }
                return combined.contains(token)
            }) {
                return mapping.bank
            }
        }
        return nil
    }
}

// MARK: - Structured Entity Extraction for Notifications & SMS

struct ExtractedTransactionDetails: Hashable, Sendable {
    var senderName: String?
    var recipientName: String?
    var merchantName: String?
    var senderAccountOrIBAN: String?
    var recipientAccountOrIBAN: String?
    var ownAccountSuffix: String?
    var counterpartyAccountSuffix: String?
    var referenceNumber: String?
}

/// Pure, non-destructive entity extractor that augments `SMSParser` without replacing its classification engine.
enum BankNotificationExtractor {

    static func extract(from input: TransactionCaptureInput, parsed: ParsedSMS) -> ExtractedTransactionDetails {
        let text = SMSParser.normalizeText(input.composedText)
        let titleClean = input.title.map { SMSParser.normalizeText($0) } ?? ""
        let bodyClean = SMSParser.normalizeText(input.body)
        var out = ExtractedTransactionDetails()

        let isIncomeDirection = parsed.transactionType.isIncomeDirection || parsed.isIncome
        let isCardOrPurchase = parsed.transactionType == .expense || parsed.transactionType == .refund || parsed.transactionType == .fee

        // 1. Reference extraction (augments SMSParser.referenceNumber)
        out.referenceNumber = nonEmpty(parsed.referenceNumber)
            ?? SMSParser.referenceNumber(in: text)
            ?? extractReference(in: text)

        // 2. Masked Account / IBAN extraction with direction-aware ownership
        let parties = extractDirectionAwareAccountsAndIBANs(
            in: text,
            parsed: parsed,
            isIncomeDirection: isIncomeDirection
        )
        out.senderAccountOrIBAN = parties.senderAccountOrIBAN
        out.recipientAccountOrIBAN = parties.recipientAccountOrIBAN
        out.ownAccountSuffix = parties.ownSuffix
        out.counterpartyAccountSuffix = parties.counterpartySuffix

        // 3. Party Name Extraction (Sender / Recipient / Merchant)
        if isIncomeDirection {
            out.senderName = extractNamedParty(
                in: [bodyClean, titleClean],
                patterns: [
                    #"(?i)\b(?:received\s+from|incoming\s+transfer\s+from|credited\s+from|sent\s+by|sender(?:\s+name)?|remitter|from)\s*[:\-]?\s*([^\n,;•|]+)"#,
                    #"(?:من\s+الحساب|من|المرسل)\s*[:\-]?\s*([^\n,;•|]+)"#
                ]
            )
        } else if parsed.transactionType == .transferOut {
            out.recipientName = extractNamedParty(
                in: [bodyClean, titleClean],
                patterns: [
                    #"(?i)\b(?:transferred\s+to|transfer\s+to|sent\s+to|paid\s+to|beneficiary(?:\s+name)?|recipient(?:\s+name)?|to)\s*[:\-]?\s*([^\n,;•|]+)"#,
                    #"(?:إلى|الى|المستفيد)\s*[:\-]?\s*([^\n,;•|]+)"#
                ]
            )
        }

        if isCardOrPurchase || out.recipientName == nil && !isIncomeDirection {
            out.merchantName = extractCleanMerchant(
                in: [bodyClean, titleClean],
                parsedMerchant: parsed.merchant
            )
        }

        // If outgoing Fawri+/transfer had a named recipient and parsed merchant is generic, surface it as merchant display too
        if out.merchantName == nil {
            if let recip = out.recipientName, !TransactionEnrichmentEngine.isGenericMerchant(recip) {
                out.merchantName = recip
            } else if let sender = out.senderName, isIncomeDirection, !TransactionEnrichmentEngine.isGenericMerchant(sender) {
                out.merchantName = sender
            }
        }

        return out
    }

    // MARK: - Private Helpers

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func extractReference(in text: String) -> String? {
        let patterns = [
            #"(?i)\b(?:ref(?:erence)?(?:\s*(?:no\.?|number|#|id))?|rrn|txn\s*id|trx\s*(?:ref|id|no)?)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9\-]{4,31})\b"#,
            #"(?:رقم\s+المرجع|المرجع)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9\-]{4,31})"#
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                let candidate = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.rangeOfCharacter(from: .decimalDigits) != nil {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func extractCleanMerchant(in texts: [String], parsedMerchant: String) -> String? {
        let merchantPatterns = [
            #"(?i)\b(?:merchant|pos\s+purchase\s+at|card\s+purchase\s+at|spent\s+at|purchase\s+at|payment\s+at|paid\s+at|refund\s+from|credited\s+from|at)\s*[:\-]?\s*([^\n,;•|]+)"#,
            #"(?:لدى|في|التاجر)\s*[:\-]?\s*([^\n,;•|]+)"#
        ]
        for text in texts where !text.isEmpty {
            if let extracted = extractNamedParty(in: [text], patterns: merchantPatterns),
               !TransactionEnrichmentEngine.isGenericMerchant(extracted) {
                return extracted
            }
        }
        let cleanParsed = cleanPartyCandidate(parsedMerchant)
        if let cleanParsed, !TransactionEnrichmentEngine.isGenericMerchant(cleanParsed) {
            return cleanParsed
        }
        return nil
    }

    private static func extractNamedParty(in texts: [String], patterns: [String]) -> String? {
        for text in texts where !text.isEmpty {
            for pat in patterns {
                guard let regex = try? NSRegularExpression(pattern: pat) else { continue }
                let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
                for match in matches {
                    guard let range = Range(match.range(at: 1), in: text) else { continue }
                    let rawCandidate = String(text[range])
                    if let cleaned = cleanPartyCandidate(rawCandidate), isValidNamedParty(cleaned) {
                        return cleaned
                    }
                }
            }
        }
        return nil
    }

    private static func cleanPartyCandidate(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        // Trim trailing clauses like "using card...", "from A/C...", "on 05/12...", "Ref...", "Bal...", "(BH...)"
        let trailingSeparators = [
            #"(?i)\s+(?:using|via|through|from\s+(?:card|account|a/c|acct|iban)|on\s+\d|at\s+\d|with\s+ref|ref\.?|reference|rrn|bal\.?|available\s+bal|avbl|date|time)\b.*$"#,
            #"(?i)\s+(?:ending|ending\s+with|xx+|\*{2,})\s*\d+.*$"#,
            #"\s*\([^)]*(?:\*{2,}|xx+|\d{4,})[^)]*\)\s*$"#
        ]
        for pat in trailingSeparators {
            s = s.replacingOccurrences(of: pat, with: "", options: .regularExpression)
        }
        // Strip leading payment-rail prefixes that hide the actual merchant name
        let leadingPrefixes = [
            #"(?i)^(?:apple\s*pay|benefit\s*pay|benefit|fawri\+?)\s*[-:/·]\s*"#,
            #"(?i)^(?:pos\s+purchase|card\s+purchase|purchase|payment)\s+(?:at\s+)?"#
        ]
        for pat in leadingPrefixes {
            s = s.replacingOccurrences(of: pat, with: "", options: .regularExpression)
        }
        s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":-·.,\"'")))
        return s.isEmpty ? nil : s
    }

    private static func isValidNamedParty(_ candidate: String) -> Bool {
        let lower = candidate.lowercased()
        if candidate.count < 2 || candidate.count > 70 { return false }
        if TransactionEnrichmentEngine.isGenericMerchant(candidate) { return false }

        // Reject account/IBAN/card literals masquerading as names
        if lower.hasPrefix("bh") && candidate.rangeOfCharacter(from: .decimalDigits) != nil { return false }
        if lower.contains("iban") || lower.contains("a/c") || lower.contains("acct") || lower.contains("xxxx") || lower.contains("***") {
            return false
        }
        if candidate.allSatisfy({ $0.isNumber || $0 == "*" || $0 == "X" || $0 == "x" || $0 == "-" || $0 == " " }) {
            return false
        }

        // Reject pure bank names / payment rails
        let nonPartyTerms: Set<String> = [
            "bbk", "bisb", "nbb", "ila", "khaleeji", "bank abc", "al salam", "kfh", "aub",
            "benefit", "benefitpay", "fawri", "fawri+", "apple pay", "visa", "mastercard",
            "debit card", "credit card", "your account", "account", "card"
        ]
        if nonPartyTerms.contains(lower) { return false }
        return true
    }

    private struct AccountDirectionResult {
        var senderAccountOrIBAN: String?
        var recipientAccountOrIBAN: String?
        var ownSuffix: String?
        var counterpartySuffix: String?
    }

    private static func extractDirectionAwareAccountsAndIBANs(
        in text: String,
        parsed: ParsedSMS,
        isIncomeDirection: Bool
    ) -> AccountDirectionResult {
        var result = AccountDirectionResult()

        // Explicit sender / source token
        let explicitSource = firstToken(
            in: text,
            patterns: [
                #"(?i)\b(?:from\s+(?:your\s+)?(?:account|acct|a/c|card|iban)|debited\s+from|charged\s+to|using\s+(?:card|account|a/c)|card\s+ending(?:\s+in|\s+with)?|account\s+ending(?:\s+in|\s+with)?|a/c)\s*[:#\-]?\s*([A-Z0-9\*\-]{4,26})"#
            ]
        )

        // Explicit recipient / destination token
        let explicitDest = firstToken(
            in: text,
            patterns: [
                #"(?i)\b(?:to\s+(?:beneficiary\s+|recipient\s+)?(?:account|acct|a/c|iban)|beneficiary\s+(?:account|iban)|recipient\s+(?:account|iban)|credited\s+to\s+(?:your\s+)?(?:account|acct|a/c|card|iban)|iban\s+ending(?:\s+in|\s+with)?)\s*[:#\-]?\s*([A-Z0-9\*\-]{4,26})"#
            ]
        )

        // Generic IBAN token anywhere in text (e.g., "(IBAN BH**XXXX0846)")
        let genericIBAN = firstToken(
            in: text,
            patterns: [
                #"(?i)\biban\s*[:#\-]?\s*([A-Z]{2}[A-Z0-9\*\-]{4,26})"#
            ]
        )

        let rawOwnSuffix = nonEmpty(parsed.accountSuffix)
        let rawCounterpartySuffix = nonEmpty(parsed.recipientSuffix)

        if isIncomeDirection {
            // Incoming: own account is the credited destination; counterparty is the sender
            let ownToken = nonEmpty(explicitDest) ?? rawOwnSuffix
            let computedOwnSuffix = suffixDigits(of: ownToken) ?? rawOwnSuffix
            let senderToken = nonEmpty(explicitSource)
                ?? nonEmpty(genericIBAN).flatMap { suffixDigits(of: $0) != computedOwnSuffix ? $0 : nil }
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)

            result.recipientAccountOrIBAN = ownToken
            result.senderAccountOrIBAN = senderToken
            result.ownSuffix = computedOwnSuffix
            let computedCpty = suffixDigits(of: senderToken)
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)
            result.counterpartySuffix = (computedCpty == computedOwnSuffix) ? nil : computedCpty
        } else {
            // Outgoing / purchase / Fawri+: own account is the debited source; counterparty is the recipient
            let ownToken = nonEmpty(explicitSource) ?? rawOwnSuffix
            let computedOwnSuffix = suffixDigits(of: ownToken) ?? rawOwnSuffix
            let candidateDest = nonEmpty(explicitDest)
                ?? nonEmpty(genericIBAN).flatMap { suffixDigits(of: $0) != computedOwnSuffix ? $0 : nil }
            let recipToken = candidateDest
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)

            result.senderAccountOrIBAN = ownToken
            result.recipientAccountOrIBAN = recipToken
            result.ownSuffix = computedOwnSuffix
            let computedCpty = suffixDigits(of: recipToken)
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)
            result.counterpartySuffix = (computedCpty == computedOwnSuffix) ? nil : computedCpty
        }

        // Guard: never assign the same counterparty IBAN token to the user's own account if distinct
        if let own = result.ownSuffix, let cpty = result.counterpartySuffix,
           own == cpty, result.senderAccountOrIBAN == nil || result.recipientAccountOrIBAN == nil {
            if parsed.transactionType == .transferOut && explicitSource == nil {
                result.ownSuffix = rawOwnSuffix
            }
        }
        return result
    }

    private static func firstToken(in text: String, patterns: [String]) -> String? {
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                let token = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if token.rangeOfCharacter(from: .decimalDigits) != nil {
                    return token
                }
            }
        }
        return nil
    }

    static func suffixDigits(of token: String?) -> String? {
        guard let token else { return nil }
        let digits = String(token.filter(\.isNumber))
        guard digits.count >= 4 else { return nil }
        return String(digits.suffix(4))
    }
}

// MARK: - Cross-Source Duplicate Detection & Enrichment Engine

enum TransactionEnrichmentEngine {

    static func isGenericMerchant(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        if lower.hasPrefix("iban ending") || lower.hasPrefix("account ending") || lower.hasPrefix("card ending") {
            return true
        }
        let generics: Set<String> = [
            "purchase", "card purchase", "pos purchase", "expense", "debit", "credit",
            "income", "refund", "payment", "transaction", "fawri", "fawri+",
            "fawri transfer", "bank transfer", "transfer", "transfer out", "transfer in",
            "incoming transfer", "outgoing transfer", "benefit", "benefitpay", "iban",
            "unknown", "atm", "atm withdrawal", "cash withdrawal", "other"
        ]
        return generics.contains(lower)
    }

    /// Finds an existing transaction corresponding to the same real-world bank event across SMS and Bank Notification sources.
    static func findMatchingTransaction(
        incomingSource: TxSource = .bankNotification,
        parsed: ParsedSMS,
        extracted: ExtractedTransactionDetails,
        bank: String?,
        accountID: UUID?,
        date: Date,
        in existing: [MoneyTransaction]
    ) -> MoneyTransaction? {
        let incomingRef = (extracted.referenceNumber ?? parsed.referenceNumber ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let incomingIsIncome = parsed.transactionType.isIncomeDirection || parsed.isIncome
        let incomingBank = bank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Pass 1: Strongest match — exact reference number + compatible amount & direction
        if !incomingRef.isEmpty {
            for tx in existing {
                if incomingSource == .sms && tx.source == .sms { continue }
                guard let txRef = tx.smsReference?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                      !txRef.isEmpty,
                      txRef == incomingRef else { continue }
                guard abs(tx.amount - parsed.amount) < 0.001 else { continue }
                guard isDirectionCompatible(existing: tx, incomingIsIncome: incomingIsIncome, incomingType: parsed.transactionType) else {
                    continue
                }
                return tx
            }
        }

        // Pass 2: Same bank/account + exact amount + same direction within ±15 min (or same day when lacking time-of-day)
        let cal = Calendar.current
        let incomingHasExplicitTime = parsed.timeString != nil || hasNonMidnightTime(date, calendar: cal)

        for tx in existing {
            if incomingSource == .sms && tx.source == .sms { continue }
            guard abs(tx.amount - parsed.amount) < 0.001 else { continue }
            guard isDirectionCompatible(existing: tx, incomingIsIncome: incomingIsIncome, incomingType: parsed.transactionType) else {
                continue
            }

            // Never merge two transactions that carry different explicit references
            if !incomingRef.isEmpty,
               let txRef = tx.smsReference?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !txRef.isEmpty,
               txRef != incomingRef {
                continue
            }

            // Bank must not conflict
            if let b1 = incomingBank, !b1.isEmpty,
               let b2 = tx.smsBank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !b2.isEmpty,
               !banksAreCompatible(b1, b2) {
                continue
            }

            // Account must not conflict
            if let a1 = accountID, let a2 = tx.accountID, a1 != a2 {
                continue
            }
            if let s1 = extracted.ownAccountSuffix, !s1.isEmpty,
               let s2 = tx.smsAccountSuffix, !s2.isEmpty,
               !SMSParser.digitsMatch(accountMatch: s1, query: s2) {
                continue
            }

            let timeDiff = abs(tx.date.timeIntervalSince(date))
            let txHasExplicitTime = hasNonMidnightTime(tx.date, calendar: cal)
            let isTimeMatch: Bool
            if incomingHasExplicitTime && txHasExplicitTime {
                isTimeMatch = timeDiff <= 15 * 60
            } else {
                isTimeMatch = cal.isDate(tx.date, inSameDayAs: date)
            }
            guard isTimeMatch else { continue }

            // Require at least one reinforcing corroborator (same bank, same account/suffix, or matching merchant)
            let sameBank: Bool = {
                guard let b1 = incomingBank, !b1.isEmpty,
                      let b2 = tx.smsBank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !b2.isEmpty else {
                    return false
                }
                return banksAreCompatible(b1, b2)
            }()
            let sameAccount = (accountID != nil && tx.accountID == accountID)
                || (extracted.ownAccountSuffix != nil && tx.smsAccountSuffix != nil && SMSParser.digitsMatch(accountMatch: extracted.ownAccountSuffix!, query: tx.smsAccountSuffix!))
            let sameMerchant = !isGenericMerchant(tx.merchant) && !isGenericMerchant(parsed.merchant) &&
                (tx.merchant.localizedCaseInsensitiveContains(parsed.merchant) || parsed.merchant.localizedCaseInsensitiveContains(tx.merchant))

            if sameBank || sameAccount || sameMerchant {
                return tx
            }
        }
        return nil
    }

    /// Combines new source information into `existing` while preserving original classification and user edits.
    @discardableResult
    static func enrich(
        existing: MoneyTransaction,
        input: TransactionCaptureInput,
        parsed: ParsedSMS,
        extracted: ExtractedTransactionDetails,
        resolvedBank: String?,
        resolvedAccountID: UUID?
    ) -> Bool {
        var changed = false
        let srcLabel = input.source.rawValue
        var provenance = decodeProvenance(existing.fieldProvenanceRaw)

        // 1. Upgrade generic merchant or fill missing counterparty details
        let betterName = extracted.merchantName
            ?? extracted.recipientName
            ?? extracted.senderName
            ?? (!isGenericMerchant(parsed.merchant) ? parsed.merchant : nil)

        if let betterName, !betterName.isEmpty, !isGenericMerchant(betterName) {
            if isGenericMerchant(existing.merchant) {
                existing.merchant = betterName
                provenance["merchant"] = srcLabel
                changed = true
            } else if input.source == .bankNotification && betterName.count > existing.merchant.count &&
                        betterName.localizedCaseInsensitiveContains(existing.merchant) {
                existing.merchant = betterName
                provenance["merchant"] = srcLabel
                changed = true
            }
        }

        if let senderName = extracted.senderName, (existing.counterpartySenderName?.isEmpty ?? true) {
            existing.counterpartySenderName = senderName
            provenance["counterpartySenderName"] = srcLabel
            changed = true
        }
        if let recipName = extracted.recipientName, (existing.counterpartyRecipientName?.isEmpty ?? true) {
            existing.counterpartyRecipientName = recipName
            provenance["counterpartyRecipientName"] = srcLabel
            changed = true
        }

        // 2. Account & IBAN enrichment (never overwrite confirmed existing values with less reliable data)
        if let sAcct = extracted.senderAccountOrIBAN, (existing.senderAccountOrIBAN?.isEmpty ?? true) {
            existing.senderAccountOrIBAN = sAcct
            provenance["senderAccountOrIBAN"] = srcLabel
            changed = true
        }
        if let rAcct = extracted.recipientAccountOrIBAN, (existing.recipientAccountOrIBAN?.isEmpty ?? true) {
            existing.recipientAccountOrIBAN = rAcct
            provenance["recipientAccountOrIBAN"] = srcLabel
            changed = true
        }
        if let ownSuffix = extracted.ownAccountSuffix, (existing.smsAccountSuffix?.isEmpty ?? true) {
            existing.smsAccountSuffix = ownSuffix
            provenance["smsAccountSuffix"] = srcLabel
            changed = true
        }
        if let cptySuffix = extracted.counterpartyAccountSuffix, (existing.smsRecipientSuffix?.isEmpty ?? true) {
            existing.smsRecipientSuffix = cptySuffix
            provenance["smsRecipientSuffix"] = srcLabel
            changed = true
        }
        if existing.accountID == nil, let resolvedAccountID {
            existing.accountID = resolvedAccountID
            provenance["accountID"] = srcLabel
            changed = true
        }
        if (existing.smsBank?.isEmpty ?? true), let resolvedBank, !resolvedBank.isEmpty {
            existing.smsBank = resolvedBank
            provenance["smsBank"] = srcLabel
            changed = true
        }

        // 3. Transaction Reference & Balance
        let ref = extracted.referenceNumber ?? parsed.referenceNumber
        if let ref, !ref.isEmpty, (existing.smsReference?.isEmpty ?? true) {
            existing.smsReference = ref
            provenance["smsReference"] = srcLabel
            changed = true
        }
        if existing.smsBalance == nil, let bal = parsed.balance {
            existing.smsBalance = bal
            provenance["smsBalance"] = srcLabel
            changed = true
        }

        // 4. Preserve audit trail for notifications & raw messages
        if input.source == .bankNotification {
            if let t = input.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, existing.notificationTitle == nil {
                existing.notificationTitle = t
                changed = true
            }
            let b = input.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if !b.isEmpty, existing.notificationBody == nil {
                existing.notificationBody = b
                changed = true
            }
            if let appID = input.sourceAppIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !appID.isEmpty, existing.notificationAppID == nil {
                existing.notificationAppID = appID
                changed = true
            }
            if existing.notificationReceivedAt == nil {
                existing.notificationReceivedAt = input.receivedDate ?? parsed.date
                changed = true
            }
        }

        let incomingText = input.composedText
        if !incomingText.isEmpty {
            let currentRaw = existing.rawText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if currentRaw.isEmpty {
                existing.rawText = incomingText
                changed = true
            } else if !currentRaw.localizedCaseInsensitiveContains(incomingText) {
                existing.rawText = currentRaw + "\n\n---\n\n" + incomingText
                changed = true
            }
        }

        existing.fieldProvenanceRaw = encodeProvenance(provenance)
        return changed
    }

    static func initialProvenance(
        for source: TxSource,
        parsed: ParsedSMS,
        extracted: ExtractedTransactionDetails,
        resolvedBank: String?
    ) -> String {
        let src = source.rawValue
        var map: [String: String] = ["classification": src]
        if !isGenericMerchant(parsed.merchant) || extracted.merchantName != nil { map["merchant"] = src }
        if extracted.senderName != nil { map["counterpartySenderName"] = src }
        if extracted.recipientName != nil { map["counterpartyRecipientName"] = src }
        if extracted.senderAccountOrIBAN != nil { map["senderAccountOrIBAN"] = src }
        if extracted.recipientAccountOrIBAN != nil { map["recipientAccountOrIBAN"] = src }
        if extracted.ownAccountSuffix != nil { map["smsAccountSuffix"] = src }
        if extracted.counterpartyAccountSuffix != nil { map["smsRecipientSuffix"] = src }
        if (extracted.referenceNumber ?? parsed.referenceNumber) != nil { map["smsReference"] = src }
        if resolvedBank != nil { map["smsBank"] = src }
        return encodeProvenance(map)
    }

    static func decodeProvenance(_ raw: String) -> [String: String] {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    static func encodeProvenance(_ dict: [String: String]) -> String {
        guard !dict.isEmpty,
              let data = try? JSONEncoder().encode(dict),
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    private static func isDirectionCompatible(
        existing: MoneyTransaction,
        incomingIsIncome: Bool,
        incomingType: SMSTransactionType
    ) -> Bool {
        if existing.isIncome == incomingIsIncome { return true }
        if existing.smsTransactionType == .refund || incomingType == .refund {
            return existing.smsTransactionType == incomingType
        }
        return false
    }

    private static func banksAreCompatible(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let pair = Set([a, b])
        return pair == Set(["ila", "bank abc"])
    }

    private static func hasNonMidnightTime(_ date: Date, calendar cal: Calendar) -> Bool {
        let comps = cal.dateComponents([.hour, .minute, .second], from: date)
        return (comps.hour ?? 0) != 0 || (comps.minute ?? 0) != 0 || (comps.second ?? 0) != 0
    }
}
