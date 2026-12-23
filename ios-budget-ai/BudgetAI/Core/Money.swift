import Foundation

enum Keys {
    static let currency = "currencyCode"
    static let userName = "userName"
    static let faceID = "faceIDEnabled"
    static let onboarded = "hasOnboarded"
    static let billReminders = "billReminders"
    static let budgetAlerts = "budgetAlerts"
    static let paymentDueAlerts = "paymentDueAlerts"
    static let wishlistAlerts = "wishlistAlerts"
    static let insightsAlerts = "insightsAlerts"
    static let geminiModel = "geminiModel"
    static let cycleStartDay = "cycleStartDay"
    static let smsAutoApprove = "smsAutoApprove"
    static let smsAccountID = "smsAccountID"
    static let smsSyncBalance = "smsSyncBalance"
    static let iCloudAutoBackupEnabled = "iCloudAutoBackupEnabled"
    static let iCloudBackupSchedule = "iCloudBackupSchedule"
    static let iCloudLastBackupDate = "iCloudLastBackupDate"
    static let iCloudLastBackupStatus = "iCloudLastBackupStatus"
    static let homeAccountOrder = "homeAccountOrder"
    static let homeHiddenAccounts = "homeHiddenAccounts"
    static let netWorthChartExcludedAccounts = "netWorthChartExcludedAccounts"
    static let appearanceMode = "appearanceMode"
    static let sharedExpenseIntelligenceEnabled = "sharedExpenseIntelligenceEnabled"
    static let transactionReviewEnabled = "transactionReviewEnabled"
    static let timeMachineMainAccountID = "timeMachineMainAccountID"
    static let timeMachineAccountIDs = "timeMachineAccountIDs"
    static let timeMachineExcludedAccounts = "timeMachineExcludedAccounts"
}

enum AppSettings {
    static var currency: String { UserDefaults.standard.string(forKey: Keys.currency) ?? "BHD" }
    static var billReminders: Bool { UserDefaults.standard.object(forKey: Keys.billReminders) as? Bool ?? true }
    static var budgetAlerts: Bool { UserDefaults.standard.object(forKey: Keys.budgetAlerts) as? Bool ?? true }
    static var paymentDueAlerts: Bool { UserDefaults.standard.object(forKey: Keys.paymentDueAlerts) as? Bool ?? true }
    static var wishlistAlerts: Bool { UserDefaults.standard.object(forKey: Keys.wishlistAlerts) as? Bool ?? true }
    static var insightsAlerts: Bool { UserDefaults.standard.object(forKey: Keys.insightsAlerts) as? Bool ?? true }
    static var smsAutoApprove: Bool { UserDefaults.standard.object(forKey: Keys.smsAutoApprove) as? Bool ?? true }
    static var smsSyncBalance: Bool { UserDefaults.standard.object(forKey: Keys.smsSyncBalance) as? Bool ?? true }
    static var sharedExpenseIntelligenceEnabled: Bool { UserDefaults.standard.object(forKey: Keys.sharedExpenseIntelligenceEnabled) as? Bool ?? true }
    static var transactionReviewEnabled: Bool { UserDefaults.standard.object(forKey: Keys.transactionReviewEnabled) as? Bool ?? true }
    /// Empty string means "detect automatically".
    static var smsAccountID: UUID? { UUID(uuidString: UserDefaults.standard.string(forKey: Keys.smsAccountID) ?? "") }
    /// Legacy single main account key kept in sync with `timeMachineAccountIDs.first`.
    static var timeMachineMainAccountID: UUID? { UUID(uuidString: UserDefaults.standard.string(forKey: Keys.timeMachineMainAccountID) ?? "") }
    /// Asset accounts explicitly selected for FALAK Time Machine forecasting (supports multiple assets).
    static var timeMachineAccountIDs: [UUID] {
        let raw = UserDefaults.standard.string(forKey: Keys.timeMachineAccountIDs) ?? ""
        let parsed = parseTimeMachineAccountIDs(raw)
        if !parsed.isEmpty { return parsed }
        if let legacy = timeMachineMainAccountID { return [legacy] }
        return []
    }

    static func parseTimeMachineAccountIDs(_ raw: String) -> [UUID] {
        var seen: Set<UUID> = []
        var result: [UUID] = []
        for token in raw.split(separator: ",") {
            if let id = UUID(uuidString: String(token).trimmingCharacters(in: .whitespacesAndNewlines)),
               seen.insert(id).inserted {
                result.append(id)
            }
        }
        return result
    }

    static func encodeTimeMachineAccountIDs(_ ids: [UUID]) -> String {
        var seen: Set<UUID> = []
        let unique = ids.filter { seen.insert($0).inserted }
        return unique.map(\.uuidString).joined(separator: ",")
    }

    static func setTimeMachineAccountIDs(_ ids: [UUID]) {
        var seen: Set<UUID> = []
        let unique = ids.filter { seen.insert($0).inserted }
        UserDefaults.standard.set(unique.map(\.uuidString).joined(separator: ","), forKey: Keys.timeMachineAccountIDs)
        UserDefaults.standard.set(unique.first?.uuidString ?? "", forKey: Keys.timeMachineMainAccountID)
        UserDefaults.standard.removeObject(forKey: Keys.timeMachineExcludedAccounts)
    }

    static func timeMachineExcludedIDs(from raw: String) -> Set<UUID> {
        Set(raw.split(separator: ",").compactMap { UUID(uuidString: String($0).trimmingCharacters(in: .whitespacesAndNewlines)) })
    }

    static func toggleTimeMachineAccount(_ id: UUID, in raw: String) -> String {
        var set = timeMachineExcludedIDs(from: raw)
        if set.contains(id) {
            set.remove(id)
        } else {
            set.insert(id)
        }
        return set.map(\.uuidString).sorted().joined(separator: ",")
    }

    /// Toggles an account inside the Time Machine filter while enforcing single-select for `.bank` accounts
    /// and multi-select for all other assets and liabilities.
    static func toggleTimeMachineAccount(_ id: UUID, in raw: String, accounts: [Account]) -> String {
        var set = timeMachineExcludedIDs(from: raw)
        if let target = accounts.first(where: { $0.id == id }), target.kind == .bank {
            if set.contains(id) {
                set.remove(id)
                for acc in accounts where acc.kind == .bank && acc.id != id {
                    set.insert(acc.id)
                }
            } else {
                // If other banks were somehow not yet excluded, switch cleanly; otherwise toggle off.
                let otherIncludedBanks = accounts.filter { $0.kind == .bank && $0.id != id && !set.contains($0.id) }
                if !otherIncludedBanks.isEmpty {
                    for acc in otherIncludedBanks {
                        set.insert(acc.id)
                    }
                } else {
                    set.insert(id)
                }
            }
            return set.map(\.uuidString).sorted().joined(separator: ",")
        }
        if set.contains(id) {
            set.remove(id)
        } else {
            set.insert(id)
        }
        return set.map(\.uuidString).sorted().joined(separator: ",")
    }

    /// Selects one bank account (preserving `preferredBankID` if valid) plus all other assets and liabilities.
    static func selectDefaultTimeMachineExcluded(_ accounts: [Account], preferredBankID: UUID? = nil) -> String {
        let banks = accounts.filter { $0.kind == .bank }
        guard banks.count > 1 else { return "" }
        let kept = banks.first(where: { $0.id == preferredBankID }) ?? banks.first
        return banks.filter { $0.id != kept?.id }.map(\.id.uuidString).sorted().joined(separator: ",")
    }

    /// Normalizes a raw exclusion string so at most one `.bank` account remains unexcluded.
    static func normalizedTimeMachineExcluded(_ raw: String, accounts: [Account], preferredBankID: UUID? = nil) -> String {
        var set = timeMachineExcludedIDs(from: raw)
        let includedBanks = accounts.filter { $0.kind == .bank && !set.contains($0.id) }
        guard includedBanks.count > 1 else { return raw }
        let keep = includedBanks.first(where: { $0.id == preferredBankID }) ?? includedBanks.first
        for bank in includedBanks where bank.id != keep?.id {
            set.insert(bank.id)
        }
        return set.map(\.uuidString).sorted().joined(separator: ",")
    }

    static func setAllTimeMachineExcluded(_ accounts: [Account]) -> String {
        accounts.map(\.id.uuidString).sorted().joined(separator: ",")
    }
}

enum Money {
    private static let threeDecimal: Set<String> = ["BHD", "KWD", "OMR", "JOD", "TND", "LYD", "IQD"]
    private static let zeroDecimal: Set<String> = ["JPY", "KRW", "VND", "CLP", "ISK", "UGX", "PYG", "XAF", "XOF", "IDR"]
    private static let locale = Locale(identifier: "en_US")

    private static func cachedNumberFormatter(decimals: Int) -> NumberFormatter {
        let key = "BudgetAI.NumberFormatter.\(decimals)"
        let dict = Thread.current.threadDictionary
        if let cached = dict[key] as? NumberFormatter {
            return cached
        }
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        dict[key] = f
        return f
    }

    static func symbol(_ code: String) -> String {
        switch code {
        case "BHD": "BD"
        case "KWD": "KD"
        case "QAR": "QR"
        case "USD": "$"
        case "EUR": "€"
        case "GBP": "£"
        case "INR": "₹"
        case "JPY": "¥"
        case "PKR": "Rs"
        default: code
        }
    }

    static func digits(_ code: String) -> Int {
        if threeDecimal.contains(code) { return 3 }
        if zeroDecimal.contains(code) { return 0 }
        return 2
    }

    static func number(_ value: Double, decimals: Int) -> String {
        let f = cachedNumberFormatter(decimals: decimals)
        return f.string(from: NSNumber(value: abs(value))) ?? "0"
    }

    /// "BD 4,286.750", "−BD 6.750", "+$12.00"
    static func format(_ value: Double, _ code: String, signed: Bool = false, decimals: Int? = nil) -> String {
        let d = decimals ?? digits(code)
        let rounded = (abs(value) * pow(10, Double(d))).rounded() / pow(10, Double(d))
        let num = number(rounded, decimals: d)
        let sign: String
        if value < 0 && rounded > 0 { sign = "−" } else if signed && rounded > 0 { sign = "+" } else { sign = "" }
        let sym = symbol(code)
        let gap = sym.count == 1 ? "" : " "
        return "\(sign)\(sym)\(gap)\(num)"
    }

    /// Short number for chart axes and dense rows: "1,148" / "4.2k"
    static func short(_ value: Double) -> String {
        let v = abs(value)
        if v >= 10_000 { return number(v / 1000, decimals: 1) + "k" }
        return number(v, decimals: 0)
    }

    /// Short signed number for chart axes and readouts: "−12" / "1,148" / "4.2k"
    static func shortSigned(_ value: Double) -> String {
        let rounded = abs(value).rounded()
        if value < 0 && rounded > 0 { return "−" + short(value) }
        return short(value)
    }

    static func parse(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        return Double(cleaned)
    }

    static let popularCurrencies = ["BHD", "SAR", "AED", "KWD", "QAR", "OMR", "USD", "EUR", "GBP", "INR", "PKR", "EGP"]
}

enum DateFormatCache {
    static func shortTime(_ date: Date) -> String {
        let key = "BudgetAI.DateFormatter.shortTime"
        let dict = Thread.current.threadDictionary
        let f: DateFormatter
        if let cached = dict[key] as? DateFormatter {
            f = cached
        } else {
            f = DateFormatter()
            f.dateStyle = .none
            f.timeStyle = .short
            dict[key] = f
        }
        return f.string(from: date)
    }

    static func dayHeader(_ date: Date) -> String {
        let key = "BudgetAI.DateFormatter.dayHeader"
        let dict = Thread.current.threadDictionary
        let f: DateFormatter
        if let cached = dict[key] as? DateFormatter {
            f = cached
        } else {
            f = DateFormatter()
            f.setLocalizedDateFormatFromTemplate("EEEEMMMd")
            dict[key] = f
        }
        return f.string(from: date)
    }
}

struct HomeAccountPreferences {
    static func parseIDs(_ raw: String) -> [UUID] {
        raw.split(separator: ",")
            .compactMap { UUID(uuidString: String($0).trimmingCharacters(in: .whitespaces)) }
    }

    static func encodeIDs(_ ids: [UUID]) -> String {
        ids.map(\.uuidString).joined(separator: ",")
    }

    static func hiddenSet(_ hiddenRaw: String) -> Set<UUID> {
        Set(parseIDs(hiddenRaw))
    }

    static func orderedAccounts(
        from accounts: [Account],
        orderRaw: String,
        hiddenRaw: String,
        includeHidden: Bool = false
    ) -> [Account] {
        let orderIDs = parseIDs(orderRaw)
        let hidden = hiddenSet(hiddenRaw)
        let byID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

        var result: [Account] = []
        var seen: Set<UUID> = []

        for id in orderIDs {
            if let acc = byID[id], !seen.contains(id) {
                seen.insert(id)
                if includeHidden || !hidden.contains(id) {
                    result.append(acc)
                }
            }
        }

        for acc in accounts where !seen.contains(acc.id) {
            seen.insert(acc.id)
            if includeHidden || !hidden.contains(acc.id) {
                result.append(acc)
            }
        }

        return result
    }

    static func toggleVisibility(for id: UUID, hiddenRaw: String) -> String {
        var current = parseIDs(hiddenRaw)
        if let idx = current.firstIndex(of: id) {
            current.remove(at: idx)
        } else {
            current.append(id)
        }
        return encodeIDs(current)
    }

    static func move(
        from source: IndexSet,
        to destination: Int,
        in accounts: [Account],
        orderRaw: String
    ) -> String {
        var ordered = orderedAccounts(from: accounts, orderRaw: orderRaw, hiddenRaw: "", includeHidden: true).map(\.id)
        let moving = source.sorted().map { ordered[$0] }
        for idx in source.sorted(by: >) {
            ordered.remove(at: idx)
        }
        let adjustedDestination = destination - source.filter { $0 < destination }.count
        let insertIndex = min(max(0, adjustedDestination), ordered.count)
        ordered.insert(contentsOf: moving, at: insertIndex)
        return encodeIDs(ordered)
    }
}
