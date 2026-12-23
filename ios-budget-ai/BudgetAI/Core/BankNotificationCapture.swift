import Foundation
import SwiftData

// MARK: - Tiered IBAN & Payment-Rail Matching

/// Matches full IBANs, masked IBANs (`BH85BIBB******3876`), elided IBANs (`BH85BIBB3876`),
/// and trailing suffixes against `Account.iban` and `Account.smsMatch`, with ambiguity protection.
enum IBANMatcher {

    static let ibanBankCodeMap: [String: String] = [
        "BIBB": "BisB",
        "ABCO": "Bank ABC",
        "ILAB": "ila",
        "BBKU": "BBK",
        "NBOB": "NBB",
        "KHCB": "Khaleeji",
        "ALSA": "Al Salam",
        "KFHB": "KFH",
        "KFHO": "KFH",
        "AUBB": "AUB",
        "FIBB": "Ithmaar",
        "RJHI": "Al Rajhi",
        "NCBK": "SNB",
        "SABB": "SAB",
        "SCBL": "Standard Chartered",
        "CITI": "Citi",
        "HSBC": "HSBC",
        "BMUS": "Bank Muscat",
        "ARAB": "Arab Bank"
    ]

    /// Standard full IBAN lengths by ISO country code.
    static let countryIBANLengths: [String: Int] = [
        "BH": 22,
        "AE": 23,
        "OM": 23,
        "SA": 24,
        "QA": 29,
        "KW": 30,
        "GB": 22,
        "DE": 22,
        "FR": 27
    ]

    static func cleanFull(_ raw: String) -> String {
        SMSParser.normalizeText(raw)
            .uppercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Normalizes a potentially masked IBAN/card token (`BH85BIBB******3876`, `BH69ALSA00219XXXXX0020`, `BH85 BIBB 3876`),
    /// turning mask symbols (`*`, `•`, `#`, lowercase `x`, or runs of 2+ `X`) into `*`.
    static func cleanMasked(_ raw: String) -> String {
        var s = SMSParser.normalizeText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: #"[*•#]+"#, with: "*", options: .regularExpression)
        s = s.replacingOccurrences(of: #"x{1,}|X{2,}"#, with: "*", options: .regularExpression)
        s = s.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "*" }
        while s.contains("**") {
            s = s.replacingOccurrences(of: "**", with: "*")
        }
        return s
    }

    /// Returns `true` only when `raw` is a complete, unmasked IBAN of full standard length (e.g. 22 chars for `BH`),
    /// never treating masked (`BH85BIBB******3876`) or middle-elided (`BH85BIBB3876`) IBANs as complete.
    static func isCompleteIBAN(_ raw: String) -> Bool {
        let masked = cleanMasked(raw)
        if masked.contains("*") { return false }
        let full = cleanFull(raw)
        guard full.count >= 15 else { return false }
        let chars = Array(full)
        guard chars[0].isLetter, chars[1].isLetter,
              chars[2].isNumber, chars[3].isNumber,
              chars[4..<8].allSatisfy(\.isLetter) else {
            return false
        }
        let country = String(chars[0..<2])
        if let expected = countryIBANLengths[country] {
            return full.count == expected
        }
        return full.count >= 20
    }

    static func bankCode(fromIBAN token: String?) -> String? {
        guard let token else { return nil }
        let clean = cleanMasked(token)
        guard clean.count >= 8 else { return nil }
        let chars = Array(clean)
        guard chars[0].isLetter, chars[1].isLetter else { return nil }
        guard (chars[2].isNumber || chars[2] == "*"), (chars[3].isNumber || chars[3] == "*") else { return nil }
        let code = String(chars[4..<8])
        guard code.allSatisfy(\.isLetter) else { return nil }
        return code
    }

    static func bankName(fromIBAN token: String?) -> String? {
        guard let code = bankCode(fromIBAN: token) else { return nil }
        return ibanBankCodeMap[code]
    }

    static func isPaymentRailBank(_ bank: String?) -> Bool {
        guard let lower = bank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !lower.isEmpty else {
            return false
        }
        return lower == "benefitpay" || lower == "benefit" || lower == "fawri" || lower == "fawri+"
            || lower == "benefitpay · fawri+" || lower == "benefitpay · fawri" || lower == "apple pay"
    }

    /// Checks whether a user `Account` belongs to the bank indicated by an IBAN 4-letter bank code
    /// (treating `ABCO` / `ILAB` as matching both `"ila"` and `"Bank ABC"` accounts).
    static func accountMatchesIBANBank(_ account: Account, ibanCode: String?, ibanBank: String?) -> Bool {
        if let code = ibanCode?.uppercased(), (code == "ABCO" || code == "ILAB") {
            if SMSParser.accountMatchesBank(account, bank: "ila") || SMSParser.accountMatchesBank(account, bank: "Bank ABC") {
                return true
            }
        }
        if let ibanBank, !ibanBank.isEmpty {
            return SMSParser.accountMatchesBank(account, bank: ibanBank)
        }
        return false
    }

    private static func trailingDigits(of maskedOrFull: String) -> String {
        var digits = ""
        for ch in maskedOrFull.reversed() {
            if ch.isNumber {
                digits.insert(ch, at: digits.startIndex)
            } else {
                break
            }
        }
        return digits
    }

    private static func prefixBeforeMask(_ masked: String) -> String {
        guard let starIdx = masked.firstIndex(of: "*") else { return "" }
        return String(masked[..<starIdx])
    }

    /// Extracts `(prefix, trailingDigits)` for masked (`BH85BIBB******3876`) OR middle-elided (`BH85BIBB3876`) IBANs.
    private static func partialIBANComponents(of tokenClean: String) -> (prefix: String, trailingDigits: String)? {
        if tokenClean.contains("*") {
            let pfx = prefixBeforeMask(tokenClean)
            let trl = trailingDigits(of: tokenClean)
            guard !trl.isEmpty else { return nil }
            return (pfx, trl)
        }
        // Elided IBAN without asterisks: starts with CC + 2 check digits + 4 bank letters + 3..10 trailing digits (total < complete IBAN length)
        if !isCompleteIBAN(tokenClean), bankCode(fromIBAN: tokenClean) != nil, tokenClean.count >= 11 {
            let pfx = String(tokenClean.prefix(8))
            let remainder = String(tokenClean.dropFirst(8))
            let trl = trailingDigits(of: remainder)
            if remainder == trl && trl.count >= 3 {
                return (pfx, trl)
            }
        }
        return nil
    }

    /// Returns a confidence score `0...100` for how accurately `token` identifies `account`:
    /// - `100` / `98`: Exact complete IBAN match
    /// - `95`: Masked or elided IBAN matching country + check digits + bank code + trailing digits (e.g. `BH85BIBB3876` vs `BH85BIBB00200001693876`)
    /// - `88`: Masked or elided IBAN matching 4-letter bank code + trailing digits against `account.iban`
    /// - `84`: Masked or elided IBAN matching 4-letter bank code + `account.smsMatch`
    /// - `65` / `55`: Suffix-only match (disambiguated and blocked if multiple accounts share the same last 4 digits)
    /// - `0`: Mismatch or bank conflict
    static func matchScore(account: Account, token: String?) -> Int {
        guard account.kind != .loan, let token else { return 0 }
        let tokenClean = cleanMasked(token)
        guard !tokenClean.isEmpty else { return 0 }

        let accMasked = cleanMasked(account.iban)
        let accIsComplete = isCompleteIBAN(accMasked)
        let accIBAN = accIsComplete ? cleanFull(accMasked) : ""
        let accPartial = partialIBANComponents(of: accMasked)
        let accTrailing = accPartial?.trailingDigits ?? trailingDigits(of: accMasked)
        let tokenIsComplete = isCompleteIBAN(token)
        let tokenFull = tokenIsComplete ? cleanFull(token) : ""
        let tokenSuffix4 = BankNotificationExtractor.suffixDigits(of: token)
        let partial = partialIBANComponents(of: tokenClean)
        let tokenTrailing = partial?.trailingDigits ?? trailingDigits(of: tokenClean)
        let tokenCode = bankCode(fromIBAN: tokenClean)
        let tokenBank = tokenCode.flatMap { ibanBankCodeMap[$0] }
        let accCode = bankCode(fromIBAN: accMasked)

        var bestScore = 0

        if !accMasked.isEmpty {
            // Hard reject if both have explicit IBAN bank codes and they belong to different banks
            // (except ILAB / ABCO which are both ila / Bank ABC)
            if let tCode = tokenCode, let aCode = accCode, tCode != aCode {
                let bothIlaABC = Set([tCode, aCode]).isSubset(of: Set(["ABCO", "ILAB"]))
                if !bothIlaABC {
                    return 0
                }
            }

            // 1. Exact complete IBAN match
            if tokenIsComplete && accIsComplete && accIBAN == tokenFull {
                return 100
            }

            // 2. Complete token vs complete stored IBAN that differ -> hard mismatch
            if tokenIsComplete && accIsComplete && accIBAN != tokenFull {
                return 0
            }

            // 3. Masked or elided IBAN match (symmetrically supports both full and masked stored IBANs)
            if let completeRef = accIsComplete ? accIBAN : (tokenIsComplete ? tokenFull : nil),
               let partialRef = accIsComplete ? partial : accPartial {
                let pfx = partialRef.prefix
                let trl = partialRef.trailingDigits
                if pfx.count >= 6, trl.count >= 3,
                   !pfx.contains("*"),
                   completeRef.hasPrefix(pfx), completeRef.hasSuffix(trl) {
                    bestScore = max(bestScore, 95)
                } else if let tCode = tokenCode, let aCode = accCode,
                          (tCode == aCode || Set([tCode, aCode]).isSubset(of: Set(["ABCO", "ILAB"]))),
                          trl.count >= 3, completeRef.hasSuffix(trl) {
                    bestScore = max(bestScore, 88)
                } else if (accIsComplete ? tokenCode != nil : true), trl.count >= 3, !completeRef.hasSuffix(trl) {
                    // Explicit IBAN at same bank whose trailing digits do NOT match this account's IBAN
                    let smsClean = account.smsMatch.trimmingCharacters(in: .whitespacesAndNewlines)
                    if smsClean.isEmpty || !SMSParser.digitsMatch(accountMatch: smsClean, query: trl) {
                        return 0
                    }
                } else if tokenCode == nil, trl.count >= 4, completeRef.hasSuffix(trl) {
                    bestScore = max(bestScore, 68)
                }
            } else if !accIsComplete && !tokenIsComplete, let accP = accPartial, let tokP = partial {
                let pfxMin = min(accP.prefix.count, tokP.prefix.count)
                let pfxMatch = pfxMin >= 6 && !accP.prefix.contains("*") && !tokP.prefix.contains("*")
                    && (accP.prefix.hasPrefix(tokP.prefix) || tokP.prefix.hasPrefix(accP.prefix))
                let trlMin = min(accP.trailingDigits.count, tokP.trailingDigits.count)
                let trlMatch = trlMin >= 3
                    && (accP.trailingDigits.hasSuffix(tokP.trailingDigits) || tokP.trailingDigits.hasSuffix(accP.trailingDigits))
                if pfxMatch && trlMatch {
                    bestScore = max(bestScore, 95)
                } else if let tCode = tokenCode, let aCode = accCode,
                          (tCode == aCode || Set([tCode, aCode]).isSubset(of: Set(["ABCO", "ILAB"]))),
                          trlMatch {
                    bestScore = max(bestScore, 88)
                } else if (tokenCode != nil || accCode != nil), !trlMatch {
                    let smsClean = account.smsMatch.trimmingCharacters(in: .whitespacesAndNewlines)
                    if smsClean.isEmpty || !SMSParser.digitsMatch(accountMatch: smsClean, query: tokP.trailingDigits) {
                        return 0
                    }
                } else if tokenCode == nil, trlMin >= 4, trlMatch {
                    bestScore = max(bestScore, 68)
                }
            } else if tokenClean.allSatisfy(\.isNumber), tokenClean.count >= 3, accTrailing.hasSuffix(tokenClean) {
                bestScore = max(bestScore, 65)
            } else if let d = tokenSuffix4, tokenCode == nil, accTrailing.hasSuffix(d) {
                bestScore = max(bestScore, 60)
            }
        }

        // 4. Fallback / reinforcement using configured `account.smsMatch`
        let smsMatchClean = account.smsMatch.trimmingCharacters(in: .whitespacesAndNewlines)
        if !smsMatchClean.isEmpty {
            let queryForSMSMatch: String? = (!tokenTrailing.isEmpty && tokenTrailing.count >= 3) ? tokenTrailing : tokenSuffix4
            let smsExactFull = tokenIsComplete && cleanFull(smsMatchClean) == tokenFull
            let smsMatchedDigits = queryForSMSMatch.map { SMSParser.digitsMatch(accountMatch: smsMatchClean, query: $0) } ?? false

            if smsExactFull {
                bestScore = max(bestScore, 98)
            } else if smsMatchedDigits {
                if tokenCode != nil || tokenBank != nil {
                    if accountMatchesIBANBank(account, ibanCode: tokenCode, ibanBank: tokenBank) {
                        bestScore = max(bestScore, 84)
                    } else if SMSParser.bankName(forAccount: account) != nil {
                        // Different bank owning an account with the same last digits — reject collision
                        return 0
                    } else {
                        bestScore = max(bestScore, 55)
                    }
                } else {
                    bestScore = max(bestScore, 55)
                }
            }
        }

        return bestScore
    }

    /// Resolves a single user-owned account confidently.
    /// Returns `nil` if multiple configured accounts match a bare last-digits suffix ambiguously without bank/IBAN disambiguation.
    static func bestMatchingAccount(
        forToken token: String?,
        in accounts: [Account],
        excluding excludedID: UUID? = nil,
        preferredBank: String? = nil,
        minimumScore: Int = 50
    ) -> Account? {
        guard let token, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var scored: [(account: Account, score: Int)] = accounts.compactMap { acc in
            if let excludedID, acc.id == excludedID { return nil }
            var score = matchScore(account: acc, token: token)
            guard score >= minimumScore else { return nil }
            if score < 80,
               let preferredBank, !preferredBank.isEmpty, !isPaymentRailBank(preferredBank),
               accountMatchesIBANBank(acc, ibanCode: nil, ibanBank: preferredBank) {
                score = 80
            }
            return (acc, score)
        }
        guard !scored.isEmpty else { return nil }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.account.kind.isLiquid != rhs.account.kind.isLiquid {
                return lhs.account.kind.isLiquid
            }
            return lhs.account.createdAt < rhs.account.createdAt
        }

        let topScore = scored[0].score
        let tiedAtTop = scored.filter { $0.score == topScore }

        // Do not match using last-4 digits alone if multiple configured accounts could match
        if topScore < 80 && scored.count > 1 {
            return nil
        }
        if tiedAtTop.count > 1 {
            // Only disambiguate high-confidence ties if an IBAN token clearly targets a liquid bank account over a credit card
            if bankCode(fromIBAN: token) != nil {
                let liquidOnly = tiedAtTop.filter { $0.account.kind.isLiquid }
                if liquidOnly.count == 1 {
                    return liquidOnly[0].account
                }
            }
            return nil
        }
        return scored[0].account
    }

    /// Keeps the more complete/informative account or IBAN representation, never overwriting full/bank-coded IBANs with masked/bare suffixes.
    static func moreInformativeToken(existing: String?, incoming: String?) -> String? {
        let e = existing?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let i = incoming?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if e.isEmpty { return i.isEmpty ? nil : i }
        if i.isEmpty { return e }

        func rank(_ s: String) -> Int {
            if isCompleteIBAN(s) { return 400 + cleanFull(s).count }
            if bankCode(fromIBAN: s) != nil {
                return 300 + cleanFull(s).count
            }
            if s.contains("*") || s.lowercased().contains("x") {
                return 200 + s.filter(\.isNumber).count
            }
            return 100 + s.filter(\.isNumber).count
        }
        return rank(i) > rank(e) ? i : e
    }
}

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
    var fastBackgroundMode: Bool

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
        autoCaptureLocation: Bool = false,
        fastBackgroundMode: Bool = false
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
        self.fastBackgroundMode = fastBackgroundMode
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
            (["ila", "ilab", "alab", "bank abc", "arab banking corporation"], "ila"),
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

// MARK: - Structured Entity Extraction & Account-Driven Notification Direction

enum ResolvedNotificationDirection: Hashable, Sendable {
    case internalTransfer(fromAccountID: UUID, toAccountID: UUID)
    case outgoing(fromAccountID: UUID?)
    case incoming(toAccountID: UUID?)
    case refund(accountID: UUID?)
    case unknown

    var isIncomeDirection: Bool? {
        switch self {
        case .internalTransfer, .outgoing: return false
        case .incoming, .refund: return true
        case .unknown: return nil
        }
    }
}

struct ExtractedTransactionDetails: Hashable, Sendable {
    var senderName: String?
    var recipientName: String?
    var merchantName: String?
    var counterpartyPhone: String?
    var senderAccountOrIBAN: String?
    var recipientAccountOrIBAN: String?
    var senderBankName: String?
    var recipientBankName: String?
    /// Bank explicitly reporting this alert (e.g. via bank helpline `Tel: 17515151` -> BisB, `Enquiry 17123456` -> ila),
    /// excluding payment rails like BenefitPay/Fawri+. Used to attribute reported balances to the right account.
    var reportingBankName: String?
    var ownAccountSuffix: String?
    var counterpartyAccountSuffix: String?
    var referenceNumber: String?
    var notificationDirection: ResolvedNotificationDirection = .unknown
}

/// Pure, non-destructive entity extractor that augments `SMSParser` without modifying `SMSParser`'s classification engine.
enum BankNotificationExtractor {

    static func extract(
        from input: TransactionCaptureInput,
        parsed: ParsedSMS,
        accounts: [Account] = [],
        preferredBank: String? = nil
    ) -> ExtractedTransactionDetails {
        let text = SMSParser.normalizeText(input.composedText)
        let titleClean = input.title.map { SMSParser.normalizeText($0) } ?? ""
        let bodyClean = SMSParser.normalizeText(input.body)
        var out = ExtractedTransactionDetails()

        // 1. Reference extraction (augments SMSParser.referenceNumber)
        out.referenceNumber = extractReference(in: text)
            ?? nonEmpty(parsed.referenceNumber)
            ?? SMSParser.referenceNumber(in: text)

        // 2. Extract raw explicit From / To / Generic account & IBAN tokens BEFORE assuming direction
        let rawTokens = extractRawAccountAndIBANTokens(in: text)
        let helplineBank: String? = {
            let lowerAll = text.lowercased()
            for (phone, bank) in SMSParser.knownBankPhones where !IBANMatcher.isPaymentRailBank(bank) {
                let p1 = phone.prefix(4)
                let p2 = phone.suffix(4)
                let pat = "(?:\\+?973\\s*|00973\\s*)?\(p1)\\s*\(p2)\\b"
                if lowerAll.range(of: pat, options: .regularExpression) != nil {
                    return bank
                }
            }
            return nil
        }()
        let nonRailPreferredBank: String? = {
            if let hb = helplineBank { return hb }
            if let pb = preferredBank, !pb.isEmpty, !IBANMatcher.isPaymentRailBank(pb) { return pb }
            if let db = parsed.detectedBank, !db.isEmpty, !IBANMatcher.isPaymentRailBank(db) { return db }
            return nil
        }()
        out.reportingBankName = helplineBank ?? (
            (preferredBank != nil && !IBANMatcher.isPaymentRailBank(preferredBank)) ? preferredBank : nil
        )

        let fromMatchedAccount = IBANMatcher.bestMatchingAccount(
            forToken: rawTokens.explicitSource,
            in: accounts,
            preferredBank: nonRailPreferredBank
        )
        let toMatchedAccount = IBANMatcher.bestMatchingAccount(
            forToken: rawTokens.explicitDest,
            in: accounts,
            excluding: fromMatchedAccount?.id,
            preferredBank: nonRailPreferredBank
        )
        let genericMatchedAccount = (fromMatchedAccount == nil && toMatchedAccount == nil)
            ? IBANMatcher.bestMatchingAccount(forToken: rawTokens.genericIBAN, in: accounts, preferredBank: nonRailPreferredBank)
            : nil

        // 3. Determine direction for notifications using user-owned accounts & sender/recipient roles,
        //    never letting "was credited" alone turn an outgoing user-account debit into income,
        //    and respecting bank helpline identity on single-IBAN bank alerts (e.g. BisB Tel 17515151 / ila Enquiry 17123456).
        let lowerBody = bodyClean.lowercased()
        let isRefundWording = parsed.transactionType == .refund
            || lowerBody.range(of: #"\b(?:refund|reversed|reversal)\b|استرداد|إرجاع"#, options: .regularExpression) != nil

        let resolvedDirection: ResolvedNotificationDirection = {
            guard input.source == .bankNotification else {
                return .unknown
            }
            if isRefundWording {
                return .refund(accountID: toMatchedAccount?.id ?? fromMatchedAccount?.id ?? genericMatchedAccount?.id)
            }
            if let f = fromMatchedAccount, let t = toMatchedAccount, f.id != t.id {
                return .internalTransfer(fromAccountID: f.id, toAccountID: t.id)
            }
            let hasExplicitFromAndTo = rawTokens.explicitSource != nil && rawTokens.explicitDest != nil
            if !hasExplicitFromAndTo, let hb = helplineBank {
                let helplineAcc = SMSParser.findMatchingAccount(forBank: hb, senderOrPhone: nil, digits: nil, in: accounts)
                if let f = fromMatchedAccount, toMatchedAccount == nil,
                   !IBANMatcher.accountMatchesIBANBank(f, ibanCode: nil, ibanBank: hb) {
                    // Single-IBAN incoming bank alert (e.g. ila Enquiry 17123456: "from IBAN ****3876 credited to BHD Ac")
                    return .incoming(toAccountID: helplineAcc?.id)
                }
                if let t = toMatchedAccount, fromMatchedAccount == nil,
                   !IBANMatcher.accountMatchesIBANBank(t, ibanCode: nil, ibanBank: hb) {
                    // Single-IBAN outgoing bank alert (e.g. BisB Tel 17515151: "was credited to IBAN ending 1101")
                    return .outgoing(fromAccountID: helplineAcc?.id)
                }
            }
            if let f = fromMatchedAccount {
                return .outgoing(fromAccountID: f.id)
            }
            if let t = toMatchedAccount {
                return .incoming(toAccountID: t.id)
            }
            // Neither From nor To IBAN matched a configured user account — use structural cues cautiously
            if lowerBody.range(of: #"\breceived\s+from\b|\bcredited\s+to\s+(?:your\s+)?(?:a/c|acct|account|card)\b"#, options: .regularExpression) != nil {
                return .incoming(toAccountID: genericMatchedAccount?.id)
            }
            if hasExplicitFromAndTo && lowerBody.range(of: #"\bwas\s+credited(?:\s+to\b|\s*:)"#, options: .regularExpression) != nil {
                // BenefitPay sender confirmation ("FAWRI+ Payment - BD X was credited:" / "was credited to:Merchant")
                return .outgoing(fromAccountID: nil)
            }
            if lowerBody.range(of: #"\b(?:debited|spent|purchase|paid\s+at|paid\s+to|sent\s+to|transferred\s+to)\b"#, options: .regularExpression) != nil {
                return .outgoing(fromAccountID: genericMatchedAccount?.id)
            }
            return .unknown
        }()
        out.notificationDirection = resolvedDirection

        let effectiveIsIncome: Bool = {
            if let dirIncome = resolvedDirection.isIncomeDirection {
                return dirIncome
            }
            return parsed.transactionType.isIncomeDirection || parsed.isIncome
        }()

        let isInternal = {
            if case .internalTransfer = resolvedDirection { return true }
            return parsed.transactionType == .internalTransfer
        }()
        let isCardOrPurchase = !isInternal && (
            parsed.transactionType == .expense
            || parsed.transactionType == .refund
            || parsed.transactionType == .fee
            || lowerBody.range(of: #"\b(?:spent|purchase|pos)\b"#, options: .regularExpression) != nil
        )

        // 4. Populate direction-aware accounts, IBANs, suffixes, and bank names
        let parties = assignDirectionalAccountsAndIBANs(
            rawTokens: rawTokens,
            parsed: parsed,
            isIncomeDirection: effectiveIsIncome,
            isInternalTransfer: isInternal
        )
        out.senderAccountOrIBAN = parties.senderAccountOrIBAN
        out.recipientAccountOrIBAN = parties.recipientAccountOrIBAN
        out.ownAccountSuffix = parties.ownSuffix
        out.counterpartyAccountSuffix = parties.counterpartySuffix

        out.senderBankName = IBANMatcher.bankName(fromIBAN: out.senderAccountOrIBAN)
            ?? fromMatchedAccount.flatMap { SMSParser.bankName(forAccount: $0) }
        out.recipientBankName = IBANMatcher.bankName(fromIBAN: out.recipientAccountOrIBAN)
            ?? toMatchedAccount.flatMap { SMSParser.bankName(forAccount: $0) }

        // 5. Merchant / Counterparty Phone Extraction (excludes known bank helplines like 17515151 / 17123456)
        out.counterpartyPhone = extractCounterpartyPhone(in: bodyClean)

        // 6. Party Name Extraction (Sender / Recipient / Merchant)
        if !isInternal {
            if effectiveIsIncome && !isRefundWording {
                out.senderName = extractNamedParty(
                    in: [bodyClean, titleClean],
                    patterns: [
                        #"(?i)\b(?:received\s+from|incoming\s+transfer\s+from|credited\s+from|sent\s+by|sender(?:\s+name)?|remitter)\s*[:\-]?\s*([^\n,;•|]+)"#,
                        #"(?i)\bfrom\s*[:\-]?\s*(?!iban\b|a/c\b|acct\b|account\b|card\b|your\b)([^\n,;•|]+)"#,
                        #"(?:من\s+الحساب|من|المرسل)\s*[:\-]?\s*([^\n,;•|]+)"#
                    ]
                )
            } else if !effectiveIsIncome {
                out.recipientName = extractNamedParty(
                    in: [bodyClean, titleClean],
                    patterns: [
                        #"(?i)\b(?:was\s+)?credited\s+to\s*:\s*([^\n,;•|]+)"#,
                        #"(?i)\b(?:transferred\s+to|transfer\s+to|sent\s+to|paid\s+to|beneficiary(?:\s+name)?|recipient(?:\s+name)?)\s*[:\-]?\s*([^\n,;•|]+)"#,
                        #"(?i)\bto\s*:\s*(?!iban\b|a/c\b|acct\b|account\b|card\b|your\b)([^\n,;•|]+)"#,
                        #"(?:إلى|الى|المستفيد)\s*[:\-]?\s*([^\n,;•|]+)"#
                    ]
                )
            }

            if isCardOrPurchase || (out.recipientName == nil && !effectiveIsIncome) || isRefundWording {
                out.merchantName = extractCleanMerchant(
                    in: [bodyClean, titleClean],
                    parsedMerchant: parsed.merchant
                )
            }

            if out.merchantName == nil {
                if let recip = out.recipientName, !TransactionEnrichmentEngine.isGenericMerchant(recip) {
                    out.merchantName = recip
                } else if let sender = out.senderName, effectiveIsIncome, !TransactionEnrichmentEngine.isGenericMerchant(sender) {
                    out.merchantName = sender
                }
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
            #"(?i)\b(?:ref(?:erence)?(?:\s*(?:no\.?|number|#|id))?|rrn|txn\s*id|trx\s*(?:ref|id|no)?)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9\-]{4,44})\b"#,
            #"(?:رقم\s+المرجع|المرجع)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9\-]{4,44})"#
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

    private static func extractCounterpartyPhone(in text: String) -> String? {
        let pattern = #"(?i)\b(?:tel|phone|mob(?:ile)?|contact)\s*[:\-]?\s*(\+?[0-9][0-9\s\-]{6,16}[0-9])\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let bankPhones = Set(SMSParser.knownBankPhones.map(\.phone))
        for m in matches {
            guard let r = Range(m.range(at: 1), in: text) else { continue }
            let rawPhone = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            let digitsOnly = rawPhone.filter(\.isNumber)
            guard digitsOnly.count >= 8 else { continue }
            let last8 = String(digitsOnly.suffix(8))
            if bankPhones.contains(last8) || bankPhones.contains(digitsOnly) {
                continue
            }
            let normalized = (rawPhone.hasPrefix("+") ? "+" : "") + digitsOnly
            return normalized
        }
        return nil
    }

    private static func extractCleanMerchant(in texts: [String], parsedMerchant: String) -> String? {
        let merchantPatterns = [
            #"(?i)\b(?:was\s+)?credited\s+to\s*:\s*([^\n,;•|]+)"#,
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

        let trailingSeparators = [
            #"(?i)\s+(?:using|via|through|from\s+(?:card|account|a/c|acct|iban)|to\s+iban|on\s+\d|at\s+\d|with\s+ref|ref\.?|reference|rrn|bal\.?|available\s+bal|avbl|date|time|tel\b)\b.*$"#,
            #"(?i)\s+(?:ending|ending\s+with|xx+|\*{2,})\s*\d+.*$"#,
            #"\s*\([^)]*(?:\*{2,}|xx+|\d{3,})[^)]*\)\s*$"#
        ]
        for pat in trailingSeparators {
            s = s.replacingOccurrences(of: pat, with: "", options: .regularExpression)
        }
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

    static func isValidNamedParty(_ candidate: String) -> Bool {
        let lower = candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if candidate.count < 2 || candidate.count > 70 { return false }
        if TransactionEnrichmentEngine.isGenericMerchant(candidate) { return false }

        // Reject account/IBAN/card literals masquerading as names
        if (lower.hasPrefix("bh") || lower.hasPrefix("sa") || lower.hasPrefix("ae") || lower.hasPrefix("kw"))
            && candidate.rangeOfCharacter(from: .decimalDigits) != nil {
            return false
        }
        if lower.contains("iban") || lower.contains("a/c") || lower.contains("acct") || lower.contains("xxxx") || lower.contains("***") {
            return false
        }
        if lower.hasPrefix("bhd ") || lower.hasPrefix("bd ") || lower == "bhd ac" || lower == "bhd account" {
            return false
        }
        if candidate.allSatisfy({ $0.isNumber || $0 == "*" || $0 == "X" || $0 == "x" || $0 == "-" || $0 == " " || $0 == "+" }) {
            return false
        }

        // Reject pure bank names & payment rails (e.g. "ila Bank", "Bisb", "BBK", "BenefitPay")
        let nonPartyTerms: Set<String> = [
            "bbk", "bbk bank", "bank of bahrain and kuwait",
            "bisb", "bisb bank", "bahrain islamic", "bahrain islamic bank",
            "nbb", "nbb bank", "national bank of bahrain",
            "ila", "ila bank", "ilabank", "bank abc", "arab banking corporation",
            "khaleeji", "khaleeji bank", "al salam", "al salam bank", "alsalam", "alsalam bank",
            "kfh", "kfh bank", "kuwait finance house",
            "aub", "ahli united", "ahli united bank",
            "ithmaar", "ithmaar bank",
            "benefit", "benefitpay", "benefit pay", "fawri", "fawri+", "apple pay",
            "stc pay", "stcpay", "beyon money", "credimax",
            "visa", "mastercard", "debit card", "credit card", "your account", "account", "card"
        ]
        if nonPartyTerms.contains(lower) { return false }
        return true
    }

    private struct RawAccountTokens {
        var explicitSource: String?
        var explicitDest: String?
        var genericIBAN: String?
    }

    private static func extractRawAccountAndIBANTokens(in text: String) -> RawAccountTokens {
        let explicitSource = firstToken(
            in: text,
            patterns: [
                #"(?i)\bfrom\s+iban\s*[:#\-]?\s*([A-Z]{2}[A-Z0-9\*\-•xX ]{6,34})"#,
                #"(?i)\b(?:from\s+(?:your\s+)?(?:account|acct|a/c|card|iban)|debited\s+from(?:\s+a/c|\s+account|\s+iban)?|charged\s+to(?:\s+card|\s+account)?|using\s+(?:card|account|a/c)|spent\s+on\s+card(?:\s+ending)?)\s*(?:ending(?:\s+in|\s+with)?)?\s*[:#\-]?\s*([A-Z0-9\*\-•xX]{4,34})"#,
                #"(?i)(?<!credited\s+to\s)(?<!to\s)\b(?:card|account|a/c)\s*(?:ending(?:\s+in|\s+with)?)?\s*[:#\-]?\s*([A-Z0-9\*\-•xX]{4,34})"#
            ]
        )

        let explicitDest = firstToken(
            in: text,
            patterns: [
                #"(?i)\bto\s+iban\s*[:#\-]?\s*([A-Z]{2}[A-Z0-9\*\-•xX ]{6,34})"#,
                #"(?i)\b(?:to\s+(?:beneficiary\s+|recipient\s+)?(?:account|acct|a/c|iban)|beneficiary\s+(?:account|iban)|recipient\s+(?:account|iban)|credited\s+to\s+(?:your\s+)?(?:account|acct|a/c|card|iban)|iban\s+ending(?:\s+in|\s+with)?)\s*[:#\-]?\s*([A-Z0-9\*\-•xX]{4,34})"#
            ]
        )

        let genericIBAN = firstToken(
            in: text,
            patterns: [
                #"(?i)\biban\s*[:#\-]?\s*([A-Z]{2}[A-Z0-9\*\-•xX]{6,34})"#
            ]
        )

        return RawAccountTokens(
            explicitSource: explicitSource.map(cleanExtractedToken),
            explicitDest: explicitDest.map(cleanExtractedToken),
            genericIBAN: genericIBAN.map(cleanExtractedToken)
        )
    }

    private static func cleanExtractedToken(_ raw: String) -> String {
        // Trim trailing non-IBAN words if spaces were captured inside spaced IBANs
        let parts = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count > 1 else { return raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        var kept: [String] = []
        for (idx, p) in parts.enumerated() {
            if idx == 0 {
                kept.append(p)
            } else if p.allSatisfy({ $0.isNumber || $0 == "*" || $0 == "X" || $0 == "x" }) || (kept.joined().count < 22 && p.count == 4 && p.allSatisfy({ $0.isLetter || $0.isNumber })) {
                kept.append(p)
            } else {
                break
            }
        }
        return kept.joined()
    }

    private struct AccountDirectionResult {
        var senderAccountOrIBAN: String?
        var recipientAccountOrIBAN: String?
        var ownSuffix: String?
        var counterpartySuffix: String?
    }

    private static func assignDirectionalAccountsAndIBANs(
        rawTokens: RawAccountTokens,
        parsed: ParsedSMS,
        isIncomeDirection: Bool,
        isInternalTransfer: Bool
    ) -> AccountDirectionResult {
        var result = AccountDirectionResult()
        let rawOwnSuffix = nonEmpty(parsed.accountSuffix)
        let rawCounterpartySuffix = nonEmpty(parsed.recipientSuffix)

        if isInternalTransfer {
            result.senderAccountOrIBAN = rawTokens.explicitSource ?? rawOwnSuffix
            result.recipientAccountOrIBAN = rawTokens.explicitDest ?? rawCounterpartySuffix
            result.ownSuffix = suffixDigits(of: result.senderAccountOrIBAN) ?? rawOwnSuffix
            result.counterpartySuffix = suffixDigits(of: result.recipientAccountOrIBAN) ?? rawCounterpartySuffix
            return result
        }

        if isIncomeDirection {
            let ownToken = nonEmpty(rawTokens.explicitDest) ?? rawOwnSuffix
            let computedOwnSuffix = suffixDigits(of: ownToken) ?? rawOwnSuffix
            let senderToken = nonEmpty(rawTokens.explicitSource)
                ?? nonEmpty(rawTokens.genericIBAN).flatMap { suffixDigits(of: $0) != computedOwnSuffix ? $0 : nil }
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)

            result.recipientAccountOrIBAN = ownToken
            result.senderAccountOrIBAN = senderToken
            result.ownSuffix = computedOwnSuffix
            let computedCpty = suffixDigits(of: senderToken)
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)
            result.counterpartySuffix = (computedCpty == computedOwnSuffix) ? nil : computedCpty
        } else {
            let ownToken = nonEmpty(rawTokens.explicitSource) ?? rawOwnSuffix
            let computedOwnSuffix = suffixDigits(of: ownToken) ?? rawOwnSuffix
            let candidateDest = nonEmpty(rawTokens.explicitDest)
                ?? nonEmpty(rawTokens.genericIBAN).flatMap { suffixDigits(of: $0) != computedOwnSuffix ? $0 : nil }
            let recipToken = candidateDest
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)

            result.senderAccountOrIBAN = ownToken
            result.recipientAccountOrIBAN = recipToken
            result.ownSuffix = computedOwnSuffix
            let computedCpty = suffixDigits(of: recipToken)
                ?? ((rawCounterpartySuffix != nil && rawCounterpartySuffix != computedOwnSuffix) ? rawCounterpartySuffix : nil)
            result.counterpartySuffix = (computedCpty == computedOwnSuffix) ? nil : computedCpty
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

    enum ReferenceRelation {
        case strongMatch
        case differentNamespaceNeutral
        case conflict
    }

    /// Normalizes monetary amounts to integer minor units (default 3 decimals for BHD/fils)
    /// so `BHD 20.000 == BD 20.0`, `BHD 0.100 == BD 0.1`, and `BHD 1.750 == BD 1.75` without float drift.
    static func normalizedMinorUnits(_ amount: Double, decimals: Int = 3) -> Int64 {
        let factor = pow(10.0, Double(decimals))
        return Int64((abs(amount) * factor).rounded())
    }

    static func isGenericMerchant(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        if lower.hasPrefix("iban ending") || lower.hasPrefix("account ending") || lower.hasPrefix("card ending")
            || lower.hasPrefix("own account ending") {
            return true
        }
        let generics: Set<String> = [
            "purchase", "card purchase", "pos purchase", "expense", "debit", "credit",
            "income", "incoming credit", "refund", "merchant refund", "payment", "transaction",
            "other transaction", "fawri", "fawri+", "fawri transfer", "fawri+ transfer",
            "fawri+ transfer in", "fawri+ transfer out", "fawri transfer in", "fawri transfer out",
            "benefitpay · fawri+", "benefitpay · fawri",
            "benefitpay · fawri+ transfer in", "benefitpay · fawri+ transfer out",
            "bank transfer", "transfer", "transfer out", "transfer in",
            "incoming transfer", "outgoing transfer", "internal transfer",
            "benefit", "benefitpay", "iban",
            "unknown", "atm", "atm withdrawal", "cash withdrawal", "other"
        ]
        return generics.contains(lower)
    }

    /// Extracts the shared BenefitPay transfer core ID (e.g. `BP1796532530BB3B` from both
    /// `6376621334-BP1796532530BB3B` and `6376621379-BP1796532530BB3B-R`).
    static func benefitPayCoreID(of reference: String) -> String? {
        let clean = reference.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|-)(BP[A-Z0-9]{6,28})(?:-R)?$"#),
              let match = regex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
              let range = Range(match.range(at: 1), in: clean) else {
            return nil
        }
        return String(clean[range])
    }

    /// Extracts the leading sequence number before `-BP...` (e.g. `6378898449` from `6378898449-BP1796572004A1MU`).
    private static func benefitPaySequencePrefix(of reference: String) -> String? {
        let clean = reference.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let regex = try? NSRegularExpression(pattern: #"^([0-9]{6,16})-BP[A-Z0-9]{6,28}(?:-R)?$"#),
              let match = regex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
              let range = Range(match.range(at: 1), in: clean) else {
            return nil
        }
        return String(clean[range])
    }

    /// Evaluates whether two transaction references strongly match, belong to separate non-conflicting namespaces
    /// (e.g. bank EFTS `BIB103...` vs BenefitPay `6374808110-BP...`), or conflict.
    static func singleReferenceRelation(_ refA: String, _ refB: String) -> ReferenceRelation {
        let a = refA.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let b = refB.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !a.isEmpty, !b.isEmpty else { return .differentNamespaceNeutral }
        if a == b { return .strongMatch }

        let bpA = benefitPayCoreID(of: a)
        let bpB = benefitPayCoreID(of: b)

        if let bpA, let bpB {
            return bpA == bpB ? .strongMatch : .conflict
        }
        if bpA != nil, let seqA = benefitPaySequencePrefix(of: a), (b == seqA || b == bpA) {
            return .strongMatch
        }
        if bpB != nil, let seqB = benefitPaySequencePrefix(of: b), (a == seqB || a == bpB) {
            return .strongMatch
        }
        if (bpA != nil) != (bpB != nil) {
            // One is a BenefitPay gateway reference (`...-BP...`), the other is a bank EFTS/internal reference (`BIB...` / `ALS...`)
            return .differentNamespaceNeutral
        }
        // Both are in the same standard/bank reference namespace and differ -> conflict
        return .conflict
    }

    static func allReferences(on tx: MoneyTransaction) -> [String] {
        var refs: [String] = []
        func appendUnique(_ raw: String?) {
            guard let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return }
            if !refs.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
                refs.append(clean)
            }
        }
        appendUnique(tx.smsReference)
        if let n = tx.notificationReference?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            for part in n.components(separatedBy: ",") {
                appendUnique(part)
            }
        }
        if let raw = tx.rawText, !raw.isEmpty {
            for chunk in raw.components(separatedBy: "\n\n---\n\n") {
                if let ref = SMSParser.referenceNumber(in: chunk) {
                    appendUnique(ref)
                }
            }
        }
        return refs
    }

    private static func evaluateReferences(existing: MoneyTransaction, incomingRef: String) -> ReferenceRelation {
        let cleanIncoming = incomingRef.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingRefs = allReferences(on: existing)
        guard !cleanIncoming.isEmpty, !existingRefs.isEmpty else {
            return .differentNamespaceNeutral
        }
        var hasConflictInSameNamespace = false
        for r in existingRefs {
            switch singleReferenceRelation(r, cleanIncoming) {
            case .strongMatch:
                return .strongMatch
            case .conflict:
                hasConflictInSameNamespace = true
            case .differentNamespaceNeutral:
                break
            }
        }
        return hasConflictInSameNamespace ? .conflict : .differentNamespaceNeutral
    }

    /// Finds an existing transaction corresponding to the same real-world bank event across SMS and Bank Notification sources.
    /// Never merges on amount + timestamp alone, and returns `nil` if multiple candidates tie ambiguously.
    static func findMatchingTransaction(
        incomingSource: TxSource = .bankNotification,
        parsed: ParsedSMS,
        extracted: ExtractedTransactionDetails,
        bank: String?,
        accountID: UUID?,
        toAccountID: UUID? = nil,
        date: Date,
        timeToleranceSeconds: TimeInterval = 10 * 60,
        in existing: [MoneyTransaction]
    ) -> MoneyTransaction? {
        let incomingRef = (extracted.referenceNumber ?? parsed.referenceNumber ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let incomingIsIncome: Bool = {
            if let dirIncome = extracted.notificationDirection.isIncomeDirection {
                return dirIncome
            }
            return parsed.transactionType.isIncomeDirection || parsed.isIncome
        }()
        let incomingIsInternal: Bool = {
            if case .internalTransfer = extracted.notificationDirection { return true }
            return parsed.transactionType == .internalTransfer || parsed.category == .internalTransfer || toAccountID != nil
        }()
        let incomingBank = bank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let incomingMinorAmount = normalizedMinorUnits(parsed.amount)
        let cal = Calendar.current
        let incomingHasExplicitTime = parsed.timeString != nil || hasNonMidnightTime(date, calendar: cal)

        var scoredCandidates: [(tx: MoneyTransaction, score: Int, timeDiff: TimeInterval)] = []

        for tx in existing {
            let txHasNotificationContext = tx.source == .bankNotification
                || tx.notificationBody != nil
                || !(tx.notificationReference?.isEmpty ?? true)

            // Pure SMS-to-SMS records are handled exclusively by SMSImporter's native SMS rules
            if incomingSource == .sms && tx.source == .sms && !txHasNotificationContext {
                continue
            }

            // 1. Exact normalized amount match (in minor units, e.g. fils)
            guard normalizedMinorUnits(tx.amount) == incomingMinorAmount else { continue }

            // 2. Reference check
            let refRelation = evaluateReferences(existing: tx, incomingRef: incomingRef)
            if refRelation == .conflict {
                continue
            }

            // 3. Direction & transfer-leg compatibility
            let existingIsInternal = tx.category == .internalTransfer || tx.smsTransactionType == .internalTransfer
            let isInternalContext = existingIsInternal || incomingIsInternal
            let bothTransfers = (tx.category.isTransferCategory || (tx.smsTransactionType?.isTransferType ?? false))
                && (parsed.category.isTransferCategory || parsed.transactionType.isTransferType || incomingIsInternal)
            let isOppositeTransferLegs = !isInternalContext && tx.isIncome != incomingIsIncome && bothTransfers

            if tx.smsTransactionType == .refund || parsed.transactionType == .refund {
                guard tx.smsTransactionType == parsed.transactionType || (tx.isIncome && incomingIsIncome) else { continue }
            } else if !isInternalContext && tx.isIncome != incomingIsIncome {
                // Only allow opposite-direction single legs when backed by strong reference or verified dual own accounts
                guard isOppositeTransferLegs && (refRelation == .strongMatch || (accountID != nil && tx.accountID != nil && accountID != tx.accountID)) else {
                    continue
                }
            }

            // 4. Date & time normalization and tolerance check
            let timeDiff = abs(tx.date.timeIntervalSince(date))
            let txHasExplicitTime = hasNonMidnightTime(tx.date, calendar: cal)
            if refRelation == .strongMatch {
                guard timeDiff <= 24 * 3600 else { continue }
            } else if incomingHasExplicitTime && txHasExplicitTime {
                guard timeDiff <= timeToleranceSeconds else { continue }
            } else {
                guard cal.isDate(tx.date, inSameDayAs: date) else { continue }
            }

            // 5. Conflict guards when references do not already prove identity
            if refRelation != .strongMatch {
                // Bank must not conflict
                if !isInternalContext && !isOppositeTransferLegs,
                   let b1 = incomingBank, !b1.isEmpty,
                   let b2 = tx.smsBank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !b2.isEmpty,
                   !banksAreCompatible(b1, b2) {
                    continue
                }

                // Account must not conflict
                if let a1 = accountID, let a2 = tx.accountID, a1 != a2 {
                    let matchesInternalEndpoint = isInternalContext && (tx.toAccountID == a1 || toAccountID == a2)
                    if !matchesInternalEndpoint && !isOppositeTransferLegs {
                        continue
                    }
                }

                // Own suffix must not conflict on same-direction non-internal transactions
                if !isInternalContext && !isOppositeTransferLegs,
                   let s1 = extracted.ownAccountSuffix, !s1.isEmpty,
                   let s2 = tx.smsAccountSuffix, !s2.isEmpty,
                   !SMSParser.digitsMatch(accountMatch: s1, query: s2) {
                    continue
                }

                // Counterparty IBAN/suffix must not conflict on same-direction non-internal transactions
                if !isInternalContext && !isOppositeTransferLegs,
                   let c1 = extracted.counterpartyAccountSuffix, !c1.isEmpty,
                   let c2 = tx.smsRecipientSuffix, !c2.isEmpty,
                   !SMSParser.digitsMatch(accountMatch: c1, query: c2) {
                    continue
                }

                // Two distinct non-generic merchants must not merge
                let incomingNamedMerchant = extracted.merchantName ?? parsed.merchant
                if !isInternalContext && !isOppositeTransferLegs,
                   !isGenericMerchant(tx.merchant), !isGenericMerchant(incomingNamedMerchant),
                   !tx.merchant.localizedCaseInsensitiveContains(incomingNamedMerchant),
                   !incomingNamedMerchant.localizedCaseInsensitiveContains(tx.merchant) {
                    continue
                }
            }

            // 6. Multi-criteria confidence score (amount + timestamp alone = 0 -> rejected)
            var score = 0
            if refRelation == .strongMatch {
                score += 100
            }

            // Account & IBAN corroboration
            if isInternalContext {
                let exEndpoints = Set([tx.accountID, tx.toAccountID].compactMap { $0 })
                let inEndpoints = Set([accountID, toAccountID].compactMap { $0 })
                let overlap = exEndpoints.intersection(inEndpoints).count
                if overlap >= 2 {
                    score += 70
                } else if overlap == 1 {
                    score += 40
                }
            } else if let a1 = accountID, let a2 = tx.accountID, a1 == a2 {
                score += 35
            }

            let ownSuffixMatched: Bool = {
                guard let s1 = extracted.ownAccountSuffix, !s1.isEmpty,
                      let s2 = tx.smsAccountSuffix, !s2.isEmpty else { return false }
                return SMSParser.digitsMatch(accountMatch: s1, query: s2)
            }()
            let cptySuffixMatched: Bool = {
                guard let c1 = extracted.counterpartyAccountSuffix, !c1.isEmpty,
                      let c2 = tx.smsRecipientSuffix, !c2.isEmpty else { return false }
                return SMSParser.digitsMatch(accountMatch: c1, query: c2)
            }()

            if ownSuffixMatched && cptySuffixMatched {
                score += 55
            } else if ownSuffixMatched {
                score += 25
            } else if cptySuffixMatched {
                score += 25
            } else if hasSharedIBANOrEndpoint(existing: tx, extracted: extracted, accountID: accountID, toAccountID: toAccountID) {
                score += 25
            }

            let incomingCandMerchant = extracted.merchantName ?? parsed.merchant
            if !isGenericMerchant(tx.merchant) && !isGenericMerchant(incomingCandMerchant) &&
                (tx.merchant.localizedCaseInsensitiveContains(incomingCandMerchant) || incomingCandMerchant.localizedCaseInsensitiveContains(tx.merchant)) {
                score += 30
            }

            if let b1 = incomingBank, !b1.isEmpty, !IBANMatcher.isPaymentRailBank(b1),
               let b2 = tx.smsBank?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !b2.isEmpty, !IBANMatcher.isPaymentRailBank(b2),
               banksAreCompatible(b1, b2) {
                score += 15
            }

            // Require meaningful corroborating evidence beyond amount + timestamp
            guard score >= 30 else { continue }
            scoredCandidates.append((tx, score, timeDiff))
        }

        guard !scoredCandidates.isEmpty else { return nil }
        scoredCandidates.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.timeDiff < rhs.timeDiff
        }

        let topScore = scoredCandidates[0].score
        let tiedAtTop = scoredCandidates.filter { $0.score == topScore }

        // Do not select arbitrarily if multiple candidate transactions tie without a strong reference match
        if tiedAtTop.count > 1 && topScore < 100 {
            return nil
        }

        return scoredCandidates[0].tx
    }

    /// Combines new source information into `existing` while preserving SMS-derived classification, amount, date, and direction.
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
        let isInternal = existing.category == .internalTransfer || existing.smsTransactionType == .internalTransfer

        // 1. Upgrade generic merchant placeholder (e.g. "IBAN ending 0000" -> "tood one mart", "Fawri+ Transfer In" -> "Najeeb")
        //    Never overwrite an internal transfer title or a user/SMS non-generic merchant with an unrelated string.
        let betterName = extracted.merchantName
            ?? extracted.recipientName
            ?? extracted.senderName
            ?? (!isGenericMerchant(parsed.merchant) ? parsed.merchant : nil)

        if !isInternal, let betterName, !betterName.isEmpty, !isGenericMerchant(betterName),
           BankNotificationExtractor.isValidNamedParty(betterName) {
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

        if !isInternal, let senderName = extracted.senderName, (existing.counterpartySenderName?.isEmpty ?? true) {
            existing.counterpartySenderName = senderName
            provenance["counterpartySenderName"] = srcLabel
            changed = true
        }
        if !isInternal, let recipName = extracted.recipientName, (existing.counterpartyRecipientName?.isEmpty ?? true) {
            existing.counterpartyRecipientName = recipName
            provenance["counterpartyRecipientName"] = srcLabel
            changed = true
        }
        if let phone = extracted.counterpartyPhone, (existing.counterpartyPhone?.isEmpty ?? true) {
            existing.counterpartyPhone = phone
            provenance["counterpartyPhone"] = srcLabel
            changed = true
        }

        // 2. IBAN, Account & Bank Name enrichment (never overwrite fuller IBANs with masked/shorter values)
        if let bestSenderIBAN = IBANMatcher.moreInformativeToken(existing: existing.senderAccountOrIBAN, incoming: extracted.senderAccountOrIBAN),
           bestSenderIBAN != existing.senderAccountOrIBAN {
            existing.senderAccountOrIBAN = bestSenderIBAN
            provenance["senderAccountOrIBAN"] = srcLabel
            changed = true
        }
        if let bestRecipIBAN = IBANMatcher.moreInformativeToken(existing: existing.recipientAccountOrIBAN, incoming: extracted.recipientAccountOrIBAN),
           bestRecipIBAN != existing.recipientAccountOrIBAN {
            existing.recipientAccountOrIBAN = bestRecipIBAN
            provenance["recipientAccountOrIBAN"] = srcLabel
            changed = true
        }
        if let sBank = extracted.senderBankName, (existing.senderBankName?.isEmpty ?? true) {
            existing.senderBankName = sBank
            provenance["senderBankName"] = srcLabel
            changed = true
        }
        if let rBank = extracted.recipientBankName, (existing.recipientBankName?.isEmpty ?? true) {
            existing.recipientBankName = rBank
            provenance["recipientBankName"] = srcLabel
            changed = true
        }

        if !isInternal, let ownSuffix = extracted.ownAccountSuffix, (existing.smsAccountSuffix?.isEmpty ?? true) {
            existing.smsAccountSuffix = ownSuffix
            provenance["smsAccountSuffix"] = srcLabel
            changed = true
        }
        if !isInternal, let cptySuffix = extracted.counterpartyAccountSuffix, (existing.smsRecipientSuffix?.isEmpty ?? true) {
            existing.smsRecipientSuffix = cptySuffix
            provenance["smsRecipientSuffix"] = srcLabel
            changed = true
        }
        if existing.accountID == nil, let resolvedAccountID {
            existing.accountID = resolvedAccountID
            provenance["accountID"] = srcLabel
            changed = true
        }
        if !isInternal, let resolvedBank, !resolvedBank.isEmpty, !IBANMatcher.isPaymentRailBank(resolvedBank) {
            let curBank = existing.smsBank ?? ""
            if curBank.isEmpty || IBANMatcher.isPaymentRailBank(curBank) {
                existing.smsBank = resolvedBank
                provenance["smsBank"] = srcLabel
                changed = true
            }
        }
        if isInternal, let resolvedBank, !resolvedBank.isEmpty, !IBANMatcher.isPaymentRailBank(resolvedBank) {
            let curBank = existing.smsBank ?? ""
            if curBank.isEmpty || IBANMatcher.isPaymentRailBank(curBank) {
                existing.smsBank = resolvedBank
                changed = true
            }
        }

        // 3. Preserve ALL source references without overwriting SMS reference with notification reference
        let incomingRef = (extracted.referenceNumber ?? parsed.referenceNumber)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let incomingRef, !incomingRef.isEmpty {
            if input.source == .sms {
                // If existing `smsReference` held a notification BP reference, move it to `notificationReference` first
                if let curSMSRef = existing.smsReference, !curSMSRef.isEmpty,
                   curSMSRef.caseInsensitiveCompare(incomingRef) != .orderedSame,
                   benefitPayCoreID(of: curSMSRef) != nil {
                    appendNotificationReference(curSMSRef, onto: existing)
                    existing.smsReference = incomingRef
                    provenance["smsReference"] = srcLabel
                    changed = true
                } else if existing.smsReference?.isEmpty ?? true {
                    existing.smsReference = incomingRef
                    provenance["smsReference"] = srcLabel
                    changed = true
                }
            } else {
                appendNotificationReference(incomingRef, onto: existing)
                provenance["notificationReference"] = srcLabel
                if existing.smsReference?.isEmpty ?? true {
                    existing.smsReference = incomingRef
                    provenance["smsReference"] = srcLabel
                }
                changed = true
            }
        }

        if !isInternal, existing.smsBalance == nil, let bal = parsed.balance {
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
            if !b.isEmpty {
                if let curBody = existing.notificationBody, !curBody.isEmpty {
                    if !curBody.localizedCaseInsensitiveContains(b) {
                        existing.notificationBody = curBody + "\n---\n" + b
                        changed = true
                    }
                } else {
                    existing.notificationBody = b
                    changed = true
                }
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
        let incomingIsAppNotif = isAppNotificationChunk(incomingText)
            || (input.source == .bankNotification && !hasBankSMSSignature(incomingText))

        let existingSMSChunks: [String] = (existing.rawText ?? "")
            .components(separatedBy: "\n\n---\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !isAppNotificationChunk($0) }

        if incomingIsAppNotif {
            // Keep `existing.rawText` strictly for actual SMS messages (strip any legacy notification chunks).
            let cleaned = existingSMSChunks.joined(separator: "\n\n---\n\n")
            if (existing.rawText ?? "") != cleaned {
                existing.rawText = cleaned.isEmpty ? nil : cleaned
                changed = true
            }
        } else if !incomingText.isEmpty {
            var updatedSMS = existingSMSChunks
            if !updatedSMS.contains(where: { $0.localizedCaseInsensitiveContains(incomingText) || incomingText.localizedCaseInsensitiveContains($0) }) {
                updatedSMS.append(incomingText)
            }
            let maxSMSCount = isInternal ? 2 : 1
            if updatedSMS.count > maxSMSCount {
                updatedSMS = Array(updatedSMS.prefix(maxSMSCount))
            }
            let joined = updatedSMS.joined(separator: "\n\n---\n\n")
            if existing.rawText != joined {
                existing.rawText = joined.isEmpty ? nil : joined
                changed = true
            }
        }

        existing.fieldProvenanceRaw = encodeProvenance(provenance)
        return changed
    }

    static func hasBankSMSSignature(_ text: String) -> Bool {
        let clean = SMSParser.normalizeText(text)
        let lower = clean.lowercased()
        let hasHelpline = SMSParser.knownBankPhones.contains { phone, bank in
            guard !IBANMatcher.isPaymentRailBank(bank) else { return false }
            let p1 = phone.prefix(4), p2 = phone.suffix(4)
            return lower.range(of: "(?:\\+?973\\s*|00973\\s*)?\(p1)\\s*\(p2)\\b", options: .regularExpression) != nil
        }
        return hasHelpline || SMSParser.balance(in: clean) != nil
    }

    static func isAppNotificationChunk(_ text: String) -> Bool {
        let clean = SMSParser.normalizeText(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if hasBankSMSSignature(clean) {
            return false
        }
        if let ref = BankNotificationExtractor.suffixDigits(of: clean).flatMap({ _ in SMSParser.referenceNumber(in: clean) })
            ?? extractBPReference(in: clean),
           benefitPayCoreID(of: ref) != nil {
            return true
        }
        let lower = clean.lowercased()
        if lower.contains("fawri+ payment - bd") && lower.contains("from iban") {
            return true
        }
        if lower.contains("from iban:") && lower.contains("to iban:") {
            return true
        }
        return false
    }

    private static func extractBPReference(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\b([0-9]{6,16}-BP[A-Z0-9]{6,28}(?:-R)?)\b"#),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }

    static func appendNotificationReference(_ ref: String, onto tx: MoneyTransaction) {
        let clean = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        guard let current = tx.notificationReference?.trimmingCharacters(in: .whitespacesAndNewlines), !current.isEmpty else {
            tx.notificationReference = clean
            return
        }
        let parts = current.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !parts.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
            tx.notificationReference = (parts + [clean]).joined(separator: ", ")
        }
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
        if extracted.counterpartyPhone != nil { map["counterpartyPhone"] = src }
        if extracted.senderAccountOrIBAN != nil { map["senderAccountOrIBAN"] = src }
        if extracted.recipientAccountOrIBAN != nil { map["recipientAccountOrIBAN"] = src }
        if extracted.senderBankName != nil { map["senderBankName"] = src }
        if extracted.recipientBankName != nil { map["recipientBankName"] = src }
        if extracted.ownAccountSuffix != nil { map["smsAccountSuffix"] = src }
        if extracted.counterpartyAccountSuffix != nil { map["smsRecipientSuffix"] = src }
        if (extracted.referenceNumber ?? parsed.referenceNumber) != nil {
            map[source == .bankNotification ? "notificationReference" : "smsReference"] = src
        }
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

    /// Resolves whether an incoming SMS or bank alert's reported balance belongs to the destination account (`toAccount`)
    /// rather than the source account (`fromAccount`) of an internal transfer, prioritizing reporting bank helpline/identity.
    static func isDestinationAccountLeg(
        rawText: String,
        reportingBank: String?,
        resolvedTargetID: UUID?,
        fromAccount: Account,
        toAccount: Account,
        fallbackIsIncome: Bool
    ) -> Bool {
        if let rb = reportingBank?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rb.isEmpty,
           !IBANMatcher.isPaymentRailBank(rb),
           !rb.contains(" · ") {
            let matchesFrom = SMSParser.accountMatchesBank(fromAccount, bank: rb)
            let matchesTo = SMSParser.accountMatchesBank(toAccount, bank: rb)
            if matchesTo && !matchesFrom { return true }
            if matchesFrom && !matchesTo { return false }
        }
        if let t = resolvedTargetID, t == toAccount.id { return true }
        if let t = resolvedTargetID, t == fromAccount.id { return false }
        let legDir = SMSParser.analyzeTransferLegDirection(in: rawText, fallbackIsIncome: fallbackIsIncome)
        if legDir == .credit { return true }
        if legDir == .debit { return false }
        return fallbackIsIncome
    }

    private static func hasSharedIBANOrEndpoint(
        existing: MoneyTransaction,
        extracted: ExtractedTransactionDetails,
        accountID: UUID?,
        toAccountID: UUID?
    ) -> Bool {
        if let accountID, existing.accountID == accountID || existing.toAccountID == accountID {
            return true
        }
        if let toAccountID, existing.accountID == toAccountID || existing.toAccountID == toAccountID {
            return true
        }
        let exTokens = [existing.senderAccountOrIBAN, existing.recipientAccountOrIBAN, existing.smsAccountSuffix, existing.smsRecipientSuffix]
            .compactMap { BankNotificationExtractor.suffixDigits(of: $0) }
        let inTokens = [extracted.senderAccountOrIBAN, extracted.recipientAccountOrIBAN, extracted.ownAccountSuffix, extracted.counterpartyAccountSuffix]
            .compactMap { BankNotificationExtractor.suffixDigits(of: $0) }
        return !exTokens.isEmpty && !Set(exTokens).isDisjoint(with: Set(inTokens))
    }

    private static func banksAreCompatible(_ a: String, _ b: String) -> Bool {
        let n1 = a.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let n2 = b.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if n1 == n2 { return true }
        let pair = Set([n1, n2])
        if pair == Set(["ila", "bank abc"]) { return true }
        if IBANMatcher.isPaymentRailBank(n1) || IBANMatcher.isPaymentRailBank(n2) { return true }
        if n1.contains(" · ") && (n1.contains(n2) || (n2 == "bank abc" && n1.contains("ila")) || (n2 == "ila" && n1.contains("bank abc"))) {
            return true
        }
        if n2.contains(" · ") && (n2.contains(n1) || (n1 == "bank abc" && n2.contains("ila")) || (n1 == "ila" && n2.contains("bank abc"))) {
            return true
        }
        return false
    }

    private static func hasNonMidnightTime(_ date: Date, calendar cal: Calendar) -> Bool {
        let comps = cal.dateComponents([.hour, .minute, .second], from: date)
        return (comps.hour ?? 0) != 0 || (comps.minute ?? 0) != 0 || (comps.second ?? 0) != 0
    }
}
