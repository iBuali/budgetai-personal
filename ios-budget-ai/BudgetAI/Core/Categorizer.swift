import Foundation
import SwiftData

// MARK: - Bahrain Bank Catalog

enum BahrainBankCatalog {
    /// Known Bahrain institutions and wallets for manual picker and deterministic identification.
    static let bahrainBanks: [String] = [
        "NBB",
        "BBK",
        "BisB",
        "ila",
        "KFH",
        "Al Salam",
        "AUB",
        "Bank ABC",
        "Khaleeji",
        "Ithmaar",
        "BenefitPay",
        "Beyon Money",
        "BFC Pay"
    ]

    private static let customBanksKey = "budgetai_custom_sender_banks"

    static var customBanks: [String] {
        UserDefaults.standard.stringArray(forKey: customBanksKey) ?? []
    }

    static var allBanks: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for bank in bahrainBanks + customBanks {
            let trimmed = bank.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    @discardableResult
    static func addCustomBank(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = allBanks.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        var current = customBanks
        current.append(trimmed)
        UserDefaults.standard.set(current, forKey: customBanksKey)
        return trimmed
    }

    static func removeCustomBank(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var current = customBanks
        current.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        UserDefaults.standard.set(current, forKey: customBanksKey)
    }
}

// MARK: - Categorizer

/// Fast on-device categorization with merchant memory from past transactions + Bilingual (EN/AR) Bahrain/GCC rules.
enum Categorizer {
    static let rules: [(SpendCategory, [String])] = [
        (.subscriptions, [
            "netflix", "spotify", "shahid", "osn", "disney", "youtube", "icloud", "apple.com/bill", "itunes",
            "chatgpt", "openai", "claude", "anthropic", "anghami", "prime video", "starzplay", "tod", "bein",
            "adobe", "microsoft 365", "google one", "dropbox", "canva", "playstation network", "xbox game pass",
            "نتفلكس", "سبوتيفاي", "شاهد", "أبل", "ايكلاود", "يوتيوب", "أنغامي", "أو إس إن"
        ]),
        (.groceries, [
            "lulu", "carrefour", "jazira", "al jazira", "megamart", "alosra", "al osra", "geant", "spinneys",
            "supermarket", "hypermarket", "grocery", "tamimi", "panda", "waitrose", "danube", "monoprix",
            "midway", "ramiz", "ramez", "nesto", "al maya", "choithrams", "union coop", "sultan center",
            "city centre hyper", "cold store", "baqala", "minimart", "coca-cola", "almarai",
            "لولو", "كارفور", "الجزيرة", "ميغامارت", "الأسرة", "الاسرة", "جيان", "سبينيس", "سوبرماركت",
            "هايبرماركت", "بقالة", "برادة", "التميمي", "تميمي", "بنده", "الدانوب", "نستو", "رامز", "مونوبري"
        ]),
        (.dining, [
            "talabat", "costa", "starbucks", "mcdonald", "kfc", "cafe", "coffee", "restaurant", "jahez",
            "deliveroo", "burger", "pizza", "shake shack", "tim hortons", "dunkin", "subway", "bakery",
            "keeta", "hungerstation", "mrsool", "toyou", "ninja", "cari", "cinnabon", "krispy kreme",
            "baskin", "hardee", "wendy", "papa john", "domino", "nando", "chilis", "pf chang", "paul",
            "caribou", "dose cafe", " % arabica", "arabica", "shawarma", "grill", "bistro",
            "diner", "kitchen", "sweets", "patisserie", "chocolat", "ice cream", "gelato", "sushi", "albaik", "al baik",
            "طلبات", "كوستا", "ستاربكس", "ماكدونالدز", "كنتاكي", "كافيه", "مقهى", "قهوة", "مطعم", "جاهز",
            "هنقرستيشن", "مرسول", "كيتا", "تويو", "البيك", "شاورما", "برجر", "بيتزا", "مخبز", "حلويات",
            "دانكن", "تيم هورتنز", "باسكن", "هارديز", "صب واي", "دومينوز", "بابا جونز", "كاريبو"
        ]),
        (.transport, [
            "careem", "uber", "bapco", "tazweed", "fuel", "petrol", "gas station", "parking", "taxi",
            "enoc", "adnoc", "epco", "salik", "darb", "bolt", "jeeny", "saptco", "haramain", "metro",
            "bus", "car wash", "auto service", "tyre", "tire", "garage", "aldrees", "sasco", "petromin",
            "naft", "woqod", "al maha", "shell", "totalenergies",
            "كريم", "أوبر", "اوبر", "بابكو", "تزويد", "وقود", "بنزين", "محطة", "مواقف", "تاكسي", "أجرة",
            "سالك", "درب", "إينوك", "أدنوك", "الدريس", "ساسكو", "بترومين", "نفط", "جيني", "بولت", "غسيل سيارات"
        ]),
        (.bills, [
            "batelco", "beyon", "zain", "stc", "ewab", "ewa", "electricity", "water", "viva", "etisalat", "e&",
            "du ", "internet", "fiber", "fibre", "ooredoo", "omantel", "vodafone", "mobily", "salam telecom",
            "sadad", "efawateer", "kahramaa", "dewa", "sewa", "fewa", "addc", "nwc", "sec ", "saudi electric",
            "insurance", "takaful", "gig ", "solidarity", "snic", "medgulf", "bupa", "tawuniya", "traffic", "municipality",
            "بتلكو", "بيون", "زين", "اس تي سي", "إيوا", "ايوا", "الكهرباء", "الماء", "المياه", "اتصالات",
            "أوريدو", "اوريدو", "موبايلي", "فودافون", "عمانتل", "سداد", "فاتورة", "فواتير", "تأمين", "تكافل",
            "كهرماء", "ديوا", "المرور", "بلدية"
        ]),
        (.housing, [
            "rent", "landlord", "maintenance", "property", "real estate", "eskant", "eskan", "mortgage",
            "hoa", "plumber", "electrician", "ac repair", "cleaning service",
            "إيجار", "ايجار", "عقار", "صيانة", "إسكان", "اسكان", "تمويل عقاري"
        ]),
        (.health, [
            "pharmacy", "hospital", "clinic", "dental", "dentist", "boots", "aster", "doctor", "medical",
            "gym", "fitness", "nahdi", "al dawaa", "aldawaa", "asser", "american mission", "amh", "kims",
            "royal bahrain hospital", "rbh", "al salam specialist", "ibn al nafees", "bahrain specialist",
            "nasser pharmacy", "ruiyan", "al ruiyan", "habitec", "optical", "eyecare", "lab", "diagnostics",
            "صيدلية", "مستشفى", "عيادة", "أسنان", "اسنان", "طبيب", "طبي", "مختبر", "نادي", "فتنس", "جيم",
            "النهدي", "الدواء", "رويان", "ناصر", "ابن النفيس", "الكندي", "السلام التخصصي", "بوتس", "أستر", "بصريات"
        ]),
        (.entertainment, [
            "vox", "cinema", "cineco", "epix", "mukta", "steam", "playstation", "xbox", "nintendo",
            "concert", "ticket", "bowling", "arcade", "magic island", "magic planet", "gravity", "karting",
            "stadium", "museum", "theme park", "boulevard",
            "سينما", "فوكس", "سينكو", "تذاكر", "بولينج", "ألعاب", "ترفيه", "ملاهي"
        ]),
        (.shopping, [
            "amazon", "amzn", "zara", "h&m", "noon", "ikea", "shein", "apple store", "mall", "centrepoint",
            "centerpoint", "max fashion", "namshi", "sharaf", "sharaf dg", "virgin", "sephora", "jarir",
            "extra", "xcite", "bath & body", "victoria's secret", "pull&bear", "bershka", "stradivarius",
            "massimo dutti", "mango", "nike", "adidas", "puma", "foot locker", "decathlon", "sun & sand",
            "home centre", "home box", "pottery barn", "pan emirates", "abyat", "ace hardware", "daiso",
            "miniso", "mumuso", "ali express", "aliexpress", "temu", "iherb", "ounass", "faces", "mac cosmetics",
            "gold", "jewellery", "jewelry", "perfume", "arabian oud", "abdul samad al qurashi", "jashanmal",
            "أمازون", "امازون", "زارا", "اتش اند ام", "نون", "إيكيا", "ايكيا", "شي ان", "شي إن", "سنتربوينت",
            "ماكس", "نمشي", "شرف دي جي", "فيرجن", "سيفورا", "جرير", "اكسترا", "إكسترا", "الغزاوي", "سايت",
            "نايك", "أديداس", "ديكاتلون", "هوم سنتر", "هوم بوكس", "أبيات", "دايسو", "ميني سو", "علي اكسبرس",
            "تيمو", "اي هيرب", "أناس", "العربية للعود", "القرشي", "عطور", "مجوهرات", "ذهب"
        ]),
        (.education, [
            "school", "university", "college", "academy", "institute", "course", "udemy", "tuition",
            "bookstore", "coursera", "edx", "kindergarten", "nursery", "polytechnic", "uob", "asu", "aubh", "rcsi",
            "مدرسة", "جامعة", "كلية", "معهد", "أكاديمية", "حضانة", "روضة", "رسوم دراسية", "مكتبة"
        ]),
        (.travel, [
            "gulf air", "emirates", "qatar airways", "flydubai", "etihad", "saudia", "flynas", "flyadeal",
            "jazeera airways", "kuwait airways", "oman air", "salamair", "air arabia", "wizz", "british airways",
            "lufthansa", "turkish airlines", "booking.com", "airbnb", "hotel", "resort", "airline", "airways",
            "expedia", "agoda", "almosafer", "wego", "trip.com", "skyscanner", "duty free", "airport", "visa fee",
            "طيران الخليج", "الإماراتية", "القطرية", "الاتحاد", "السعودية", "طيران ناس", "أديل", "فلاي دبي",
            "العربية للطيران", "فندق", "منتجع", "بوكينج", "المسافر", "ويجو", "مطار", "سفر", "تأشيرة"
        ]),
        (.income, [
            "salary", "payroll", "wages", "stipend", "bonus", "allowance", "dividend",
            "interest", "sio ", "social insurance", "tamkeen", "ministry of", "government support", "hesabi", "citizen account",
            "راتب", "رواتب", "أجر", "مكافأة", "علاوة", "بدل", "أرباح", "تمكين",
            "التأمينات", "حساب المواطن", "دعم"
        ]),
        (.transfers, [
            "transfer", "atm ", "cash withdrawal", "fawri", "benefitpay", "sarie", "iban", "remittance",
            "western union", "bfc ", "lulu exchange", "al ansari", "zenj", "nec ", "nonoo", "stcpay", "urpay",
            "تحويل", "حوالة", "سحب نقدي", "صراف آلي", "صراف", "فوري", "بنفت", "سريع", "صرافة", "الأنصاري"
        ]),
    ]

    /// Fast keyword guess against built-in and custom categories.
    static func guess(_ text: String) -> SpendCategory? {
        let t = SMSParser.normalizeText(text).lowercased()
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }

        // Check custom categories by name first so user-created categories match automatically.
        for custom in CategoryRegistry.shared.topLevel {
            let name = custom.title.lowercased()
            if name.count >= 3 && t.contains(name) {
                return custom
            }
        }

        for (category, words) in rules where words.contains(where: { t.contains($0) }) {
            return category
        }
        return nil
    }

    /// Generic placeholder labels that describe a payment rail rather than a specific merchant.
    /// These must never be used for history-based learned category matching.
    static func isGenericPlaceholderMerchant(_ merchant: String) -> Bool {
        let lower = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let generics: Set<String> = [
            "fawri+ transfer", "fawri transfer", "benefitpay · fawri+ transfer", "benefitpay · fawri transfer",
            "bank transfer", "transfer", "outgoing transfer", "incoming transfer", "internal transfer",
            "incoming credit", "card purchase", "pos purchase", "online purchase", "expense", "income",
            "other transaction", "debit", "credit", "atm withdrawal", "cash withdrawal",
            "bank fee", "outgoing charges", "transfer out", "transfer in"
        ]
        return lower.isEmpty
            || generics.contains(lower)
            || lower.hasSuffix(" transfer out")
            || lower.hasSuffix(" transfer in")
            || lower.hasSuffix(" (needs review)")
    }

    /// True when the merchant string identifies a recipient by an IBAN, account, card, or number
    /// (e.g. "IBAN ending 7878", "Account ending 1234"). Stripping digits via `Finance.merchantKey`
    /// would collapse completely different recipients into the same key ("iban ending"), so these
    /// must only match on exact string equality.
    static func isIdentifierBasedMerchant(_ merchant: String) -> Bool {
        let lower = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        let prefixes = [
            "iban ", "iban:", "account ", "acct ", "a/c ", "card ",
            "beneficiary ", "recipient ", "transfer to ", "transfer from ",
            "to iban", "from iban", "mobile ", "phone "
        ]
        if prefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        if lower.contains("ending ") || lower.contains("****") || lower.contains("••") { return true }
        let hasDigits = lower.rangeOfCharacter(from: .decimalDigits) != nil
        if hasDigits {
            let key = Finance.merchantKey(lower)
            let genericKeys: Set<String> = [
                "iban", "iban ending", "account", "account ending", "acct", "card", "card ending",
                "transfer", "transfer to", "transfer from", "beneficiary", "recipient",
                "fawri", "fawri transfer", "payment", "mobile", "phone"
            ]
            if key.isEmpty || genericKeys.contains(key) { return true }
        }
        return false
    }

    /// True when an extracted IBAN/account suffix is a masked placeholder (e.g. "0000", "000", "000000")
    /// that banks reuse across unrelated recipients. Never learn automatic categories from masked zeros.
    static func isMaskedPlaceholderIBAN(_ raw: String?) -> Bool {
        guard let raw else { return true }
        let digits = raw.filter(\.isNumber)
        guard digits.count >= 3 else { return true }
        return digits.allSatisfy { $0 == "0" }
    }

    /// True when a merchant label is an identifier-based string whose only digits are masked zeros (e.g. "IBAN ending 0000").
    static func isMaskedPlaceholderMerchant(_ merchant: String) -> Bool {
        guard isIdentifierBasedMerchant(merchant) else { return false }
        let digits = merchant.filter(\.isNumber)
        return !digits.isEmpty && digits.allSatisfy { $0 == "0" }
    }

    /// Persistent store for explicit user category choices by recipient IBAN or merchant.
    final class UserCategoryLearningStore: @unchecked Sendable {
        static let shared = UserCategoryLearningStore()

        struct Entry: Codable, Equatable, Sendable {
            let categoryRaw: String
            let subcategoryRaw: String?
            let isIncome: Bool
            let updatedAt: Date
        }

        private let storageKey = "falak_user_category_learning_v1"
        private let lock = NSLock()
        private let defaults: UserDefaults

        init(defaults: UserDefaults = .standard) {
            self.defaults = defaults
        }

        func record(merchant: String, recipientIBAN: String?, category: SpendCategory, subcategory: SpendCategory? = nil, isIncome: Bool) {
            // Never learn own-account internal/visa transfers or `.other` as automatic merchant categories
            guard category != .internalTransfer, category != .visaTransfer, category != .other else { return }

            let entry = Entry(
                categoryRaw: category.rawValue,
                subcategoryRaw: subcategory?.rawValue,
                isIncome: isIncome,
                updatedAt: Date()
            )

            lock.lock()
            defer { lock.unlock() }
            var map = loadLocked()

            if let cleanIBAN = Self.cleanDigits(recipientIBAN), !Categorizer.isMaskedPlaceholderIBAN(cleanIBAN) {
                map["iban:\(cleanIBAN)"] = entry
            }

            let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 2 && !Categorizer.isGenericPlaceholderMerchant(trimmed) && !Categorizer.isMaskedPlaceholderMerchant(trimmed) {
                let lower = trimmed.lowercased()
                map["merchant:\(lower)"] = entry
                if !Categorizer.isIdentifierBasedMerchant(trimmed) {
                    let key = Finance.merchantKey(trimmed)
                    if key.count >= 2 {
                        map["key:\(key)"] = entry
                    }
                }
            }

            saveLocked(map)
        }

        func match(merchant: String, recipientIBAN: String?, isIncome: Bool? = nil) -> (category: SpendCategory, subcategory: SpendCategory?)? {
            lock.lock()
            let map = loadLocked()
            lock.unlock()
            guard !map.isEmpty else { return nil }

            func resolve(_ entry: Entry?) -> (category: SpendCategory, subcategory: SpendCategory?)? {
                guard let entry, let cat = SpendCategory(rawValue: entry.categoryRaw), cat != .other else { return nil }
                if let isIncome, cat != .internalTransfer, cat != .visaTransfer, entry.isIncome != isIncome { return nil }
                let sub = entry.subcategoryRaw.flatMap(SpendCategory.init(rawValue:))
                return (cat, sub)
            }

            // 1. Highest priority: exact recipient IBAN / account suffix (never for masked placeholder like 0000)
            if let cleanIBAN = Self.cleanDigits(recipientIBAN), !Categorizer.isMaskedPlaceholderIBAN(cleanIBAN),
               let hit = resolve(map["iban:\(cleanIBAN)"]) {
                return hit
            }

            // 2. Exact merchant match (skip generic and masked-zero placeholders like "IBAN ending 0000")
            let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2, !Categorizer.isGenericPlaceholderMerchant(trimmed), !Categorizer.isMaskedPlaceholderMerchant(trimmed) else { return nil }
            let lower = trimmed.lowercased()
            if let hit = resolve(map["merchant:\(lower)"]) {
                return hit
            }

            // 3. Normalized merchant key (only for real merchant names, never IBAN/account/generic strings)
            if !Categorizer.isIdentifierBasedMerchant(trimmed) {
                let key = Finance.merchantKey(trimmed)
                if key.count >= 2, let hit = resolve(map["key:\(key)"]) {
                    return hit
                }
            }

            return nil
        }

        func clearAll() {
            lock.lock()
            defer { lock.unlock() }
            defaults.removeObject(forKey: storageKey)
        }

        private static func cleanDigits(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let digits = raw.filter(\.isNumber)
            return digits.isEmpty ? nil : digits
        }

        private func loadLocked() -> [String: Entry] {
            guard let data = defaults.data(forKey: storageKey),
                  let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else {
                return [:]
            }
            return decoded
        }

        private func saveLocked(_ map: [String: Entry]) {
            if let data = try? JSONEncoder().encode(map) {
                defaults.set(data, forKey: storageKey)
            }
        }
    }

    /// Saves an explicit user category choice so future transactions with the same merchant or recipient IBAN inherit it.
    static func recordUserCategoryChoice(for tx: MoneyTransaction, category: SpendCategory, subcategory: SpendCategory? = nil) {
        let inferredIncome = category.isIncomeCategory || category == .transferIn || tx.isIncome
        UserCategoryLearningStore.shared.record(
            merchant: tx.merchant,
            recipientIBAN: tx.smsRecipientSuffix,
            category: category,
            subcategory: subcategory,
            isIncome: inferredIncome
        )
    }

    /// Learns from the user's explicit category choices and past transactions in SwiftData:
    /// if this merchant or recipient IBAN was categorized before, reuse that exact category and subcategory.
    static func learnedMatch(
        for merchant: String,
        recipientIBAN: String? = nil,
        in context: ModelContext,
        isIncome: Bool? = nil
    ) -> (category: SpendCategory, subcategory: SpendCategory?)? {
        // 1. Check explicit user category choices first (covers both merchant and recipient IBAN, including custom transfer categories)
        if let direct = UserCategoryLearningStore.shared.match(merchant: merchant, recipientIBAN: recipientIBAN, isIncome: isIncome) {
            return direct
        }

        let cleanIBAN = recipientIBAN?.filter(\.isNumber)
        let hasIBAN = !isMaskedPlaceholderIBAN(cleanIBAN)
        let cleaned = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let canUseMerchant = cleaned.count >= 2 && !isGenericPlaceholderMerchant(cleaned) && !isMaskedPlaceholderMerchant(cleaned)
        guard hasIBAN || canUseMerchant else { return nil }

        let targetKey = canUseMerchant ? Finance.merchantKey(cleaned) : ""
        let lower = cleaned.lowercased()
        let exactOnly = isIdentifierBasedMerchant(cleaned)

        let descriptor = FetchDescriptor<MoneyTransaction>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        guard let history = try? context.fetch(descriptor) else { return nil }

        // 2. Match by exact recipient IBAN in history (including non-internal transfers)
        if let cleanIBAN, hasIBAN {
            for tx in history where !tx.isPending {
                guard tx.category != .other, tx.category != .internalTransfer, tx.category != .visaTransfer else { continue }
                if TransactionRuleStore.shared.wasClassifiedByDisabledRule(tx) { continue }
                if let txIBAN = tx.smsRecipientSuffix?.filter(\.isNumber), !txIBAN.isEmpty, txIBAN == cleanIBAN {
                    if let isIncome, tx.isIncome != isIncome { continue }
                    // Ignore default unedited .transfers/.transferIn unless the user explicitly changed it
                    if tx.category == .transfers || tx.category == .transferIn { continue }
                    return (tx.category, tx.subcategory)
                }
            }
        }

        guard canUseMerchant else { return nil }

        // 3. Match by merchant name in history
        for tx in history where !tx.isPending && !tx.isTransfer {
            if let isIncome, tx.isIncome != isIncome { continue }
            guard tx.category != .other else { continue }
            if TransactionRuleStore.shared.wasClassifiedByDisabledRule(tx) { continue }
            let txMerchantLower = tx.merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if isGenericPlaceholderMerchant(txMerchantLower) { continue }
            if txMerchantLower == lower {
                return (tx.category, tx.subcategory)
            }
            if exactOnly || isIdentifierBasedMerchant(txMerchantLower) {
                continue
            }
            let txKey = Finance.merchantKey(tx.merchant)
            if !targetKey.isEmpty && txKey == targetKey {
                return (tx.category, tx.subcategory)
            }
        }
        return nil
    }

    /// Returns a compact map of merchant -> category from the user's history to guide AI parsing.
    static func learnedExamples(in context: ModelContext, limit: Int = 35) -> [String: String] {
        let descriptor = FetchDescriptor<MoneyTransaction>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        guard let history = try? context.fetch(descriptor) else { return [:] }
        var map: [String: String] = [:]
        for tx in history where !tx.isPending && !tx.isTransfer && tx.category != .other {
            let m = tx.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard m.count >= 2, !isGenericPlaceholderMerchant(m), !isIdentifierBasedMerchant(m), map[m] == nil else { continue }
            if TransactionRuleStore.shared.wasClassifiedByDisabledRule(tx) { continue }
            if let sub = tx.subcategory {
                map[m] = "\(tx.category.rawValue) (sub: \(sub.rawValue))"
            } else {
                map[m] = tx.category.rawValue
            }
            if map.count >= limit { break }
        }
        return map
    }
}

// MARK: - Parsed SMS Result

struct ParsedSMS {
    var amount: Double
    var currency: String?
    var isIncome: Bool
    var merchant: String
    var category: SpendCategory
    var subcategory: SpendCategory? = nil
    var date: Date?
    /// Legacy alias for `detectedBank`; nil when bank identification confidence is low.
    var accountHint: String?
    /// Legacy alias for source `accountSuffix` (or recipient suffix only when no source suffix exists on non-transfers).
    var cardDigits: String?
    /// Available balance stated in the SMS, if any.
    var balance: Double?
    /// Payment rail or helpful note (e.g. "Fawri+", "BenefitPay · Fawri+", "Apple Pay", "ATM").
    var note: String? = nil

    // Enhanced SMS classification & Bahrain bank fields
    var transactionType: SMSTransactionType = .expense
    var detectedBank: String? = nil
    var bankConfidence: SMSConfidence = .low
    var confidence: SMSConfidence = .high
    var classificationReason: String = ""
    var referenceNumber: String? = nil
    var accountSuffix: String? = nil
    var recipientSuffix: String? = nil
    var timeString: String? = nil
    var sender: String? = nil
    var accountID: UUID? = nil
    var toAccountID: UUID? = nil
    var goalID: UUID? = nil
    var matchedUserRule: Bool = false
    /// ID of the TransactionRule that matched during initial parsing (used to prevent partial overlap if a more specific rule wins once account/location are attached).
    var matchedUserRuleID: UUID? = nil
    /// Category before initial rule application, so a less-specific rule's category never leaks if a more specific rule or conflict replaces it.
    var preRuleCategory: SpendCategory? = nil
    /// True when `balance` is a credit card's available limit (e.g. "Available Bal" in a Visa payment SMS), not a bank balance.
    var balanceIsCardLimit: Bool = false
    /// ID of the published knowledge pattern (SMS Testing Lab) that shaped this result, if any.
    var knowledgeRuleID: String? = nil

    var requiresReview: Bool {
        detectedBank == nil && transactionType == .unknown
    }

    var isOrdinaryExpense: Bool {
        transactionType.countsAsExpense
    }
}

/// Classification for informational or non-transaction bank alerts that must not create transactions or modify balances.
enum SMSAlertClassification: String, CaseIterable, Codable, Sendable {
    case otp = "OTP"
    case declined = "DECLINED"
    case creditCardStatement = "CREDIT_CARD_STATEMENT"
    case informational = "INFORMATIONAL"
    case foreignCurrency = "FOREIGN_CURRENCY"
    case promotional = "PROMOTIONAL"
}

// MARK: - Deterministic SMS Parser

/// Deterministic Bahrain & GCC bank SMS parser with bank-specific rules, Fawri+ direction analysis,
/// reference/IBAN extraction, confidence scoring, and user correction learning.
enum SMSParser {
    private static let englishCodes = "BHD|BD|SAR|SR|AED|DHS|DH|KWD|KD|QAR|QR|OMR|RO|USD|EUR|GBP|INR|EGP|JOD|PKR|CHF|CAD|AUD|NZD|JPY|CNY|RMB|SGD|MYR|THB|HKD|SEK|NOK|DKK"
    private static let arabicCodes = "د\\.ب\\.?|دينار بحريني|ر\\.س\\.?|ريال سعودي|ريال|د\\.إ\\.?|درهم|د\\.ك\\.?|دينار كويتي|ر\\.ق\\.?|ريال قطري|ر\\.ع\\.?|ريال عماني|دولار(?:\\s+أمريكي|\\s+امريكي)?|يورو|جنيه\\s*(?:إسترليني|استرليني|مصري)?"
    private static let currencySymbolPattern = "(?:US\\$|CA\\$|AU\\$|NZ\\$|HK\\$|S\\$|\\$|€|£|¥|₹)"
    private static var allCurrencyPattern: String { "(?:\(englishCodes)|\(arabicCodes))" }

    /// Normalizes Eastern Arabic / Persian digits (٠-٩ / ۰-۹) and punctuation to standard ASCII.
    static func normalizeText(_ raw: String) -> String {
        var out = String.UnicodeScalarView()
        out.reserveCapacity(raw.unicodeScalars.count)
        for s in raw.unicodeScalars {
            switch s.value {
            case 0x0660...0x0669: // Arabic-Indic ٠-٩
                if let ascii = UnicodeScalar(0x0030 + (s.value - 0x0660)) { out.append(ascii) }
            case 0x06F0...0x06F9: // Extended Arabic-Indic ۰-۹
                if let ascii = UnicodeScalar(0x0030 + (s.value - 0x06F0)) { out.append(ascii) }
            case 0x066B: // Arabic decimal separator ٫
                out.append(UnicodeScalar(0x002E)!) // '.'
            case 0x066C: // Arabic thousands separator ٬
                out.append(UnicodeScalar(0x002C)!) // ','
            case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069:
                continue
            default:
                out.append(s)
            }
        }
        return String(out)
    }

    /// Classifies informational or non-transaction bank alerts (OTPs, declined alerts, credit card statements, etc.).
    static func classifyNonTransaction(_ raw: String, primaryCurrency: String = AppSettings.currency) -> SMSAlertClassification? {
        let text = normalizeText(raw).lowercased()

        let otpKeywords = [
            "otp", "one time password", "one-time password", "verification code", "security code",
            "auth code", "authentication code", "do not share this code", "never share this code",
            "secret code", "passcode", "pin code", "3d secure",
            "رمز التحقق", "كود التحقق", "كلمة المرور لمرة واحدة", "الرقم السري المؤقت", "رمز التفعيل",
            "لا تشارك الرمز", "لا تشارك هذا الرمز", "رمز الأمان", "كود التفعيل"
        ]
        if otpKeywords.contains(where: { text.contains($0) }) {
            return .otp
        }

        let declinedKeywords = [
            "declined", "was declined", "transaction failed", "payment failed", "unsuccessful",
            "insufficient funds", "insufficient balance", "expired card", "incorrect pin", "blocked card",
            "تم رفض", "عملية مرفوضة", "مرفوضة", "فشلت العملية", "رصيد غير كاف", "غير كافي", "بطاقة موقوفة"
        ]
        if declinedKeywords.contains(where: { text.contains($0) }) {
            return .declined
        }

        if isCreditCardStatement(raw) {
            return .creditCardStatement
        }

        let infoOnlyKeywords = [
            "logged in", "login alert", "new device login", "statement is ready", "e-statement",
            "beneficiary added", "beneficiary activated",
            "تم تسجيل الدخول", "إضافة مستفيد", "تفعيل مستفيد", "كشف الحساب"
        ]
        if infoOnlyKeywords.contains(where: { text.contains($0) }) {
            return .informational
        }

        if isPromotionalOrAdSMS(raw) {
            return .promotional
        }

        if foreignTransactionReason(raw, primaryCurrency: primaryCurrency) != nil {
            return .foreignCurrency
        }

        return nil
    }

    /// Detects telecom, retail, and bank advertisement/offer SMS (Arabic & English)
    /// while preserving all genuine executed financial transactions.
    static func isPromotionalOrAdSMS(_ raw: String) -> Bool {
        let text = normalizeText(raw).replacingOccurrences(of: "\n", with: " ").lowercased()
        guard !text.isEmpty else { return false }

        // Never drop real executed bank transactions.
        let realTransactionSignals = [
            "has been debited", "has been credited", "was debited", "was credited",
            "was used at", "was used for", "pos purchase", "online purchase",
            "atm withdrawal", "cash withdrawal", "salary has been credited",
            "fawri+ payment", "fawri+ transfer", "transfer of bhd",
            "avail. bal", "avail bal", "available balance",
            "تم خصم", "تم إيداع", "تم ايداع", "تم السحب", "تم تحويل", "عملية شراء", "الرصيد المتاح"
        ]
        if realTransactionSignals.contains(where: { text.contains($0) }) {
            return false
        }
        if text.range(of: #"\bbalance\s+(?:bhd|bd|usd|eur|gbp|sar|aed|kwd|qar|omr)\s*[0-9]"#, options: .regularExpression) != nil {
            return false
        }
        if text.range(of: #"\bref(?:erence)?\s*[:#.]?\s*[a-z]{3,5}[0-9]{6,}"#, options: .regularExpression) != nil {
            return false
        }

        // 1. Strong standalone unsubscribe / SMS opt-out footer (exclusive to marketing/ads).
        let unsubscribeSignals = [
            "block sender id", "to unsubscribe", "reply stop", "send stop to",
            "opt out", "opt-out", "stop receiving sms", "unsubscribe by",
            "لحظر استلام رسائل", "لإلغاء الاشتراك", "لالغاء الاشتراك", "لإيقاف الرسائل", "لايقاف الرسائل",
            "ارسل block", "أرسل 'block", "ارسل 'block"
        ]
        if unsubscribeSignals.contains(where: { text.contains($0) }) {
            return true
        }

        // 2. Terms & Conditions footer + any promo cue or link.
        let hasTerms = text.contains("terms and conditions apply")
            || text.contains("t&c apply")
            || text.contains("t&cs apply")
            || text.contains("تطبق الشروط والأحكام")
            || text.contains("تطبق الشروط والاحكام")
            || text.contains("الشروط والأحكام تطبق")
        let hasURL = text.contains("http://") || text.contains("https://") || text.contains("www.")

        let promoPhrases = [
            "enjoy unlimited", "special offer", "exclusive offer", "limited time",
            "subscribe now", "activate now", "get up to", "shop now", "order now",
            "win up to", "upgrade your plan", "add-on", "social media add-on",
            "download our app", "pre-approved", "apply now", "per month",
            "استمتع ب", "استمتع بتصفح", "عرض حصري", "عرض خاص", "عروضنا",
            "خصم يصل", "تخفيضات", "بلا حدود", "فعّل الإضافة", "فعل الإضافة",
            "حصرياً عبر تطبيق", "حصريا عبر تطبيق", "اشترك الآن", "اشترك الان",
            "إضافة وسائل التواصل", "اضافة وسائل التواصل", "باقة جديدة",
            "لفترة محدودة", "سارع", "فرصتك"
        ]
        let promoHitCount = promoPhrases.reduce(0) { $0 + (text.contains($1) ? 1 : 0) }
        let hasMonthlyPriceOffer = text.range(of: #"(?:مقابل|فقط|only)\s*[0-9]+(?:\.[0-9]+)?\s*(?:د\.?ب|bhd|bd)\s*(?:/|per\s+)?(?:شهر|month|mo)"#, options: .regularExpression) != nil

        if hasTerms && (promoHitCount >= 1 || hasURL || hasMonthlyPriceOffer) {
            return true
        }
        if promoHitCount >= 2 {
            return true
        }
        if (promoHitCount >= 1 || hasMonthlyPriceOffer) && hasURL {
            return true
        }
        return false
    }

    /// Returns true for informational credit card statement notifications (e.g. statement issued,
    /// outstanding balance, and minimum payment due) without misclassifying actual card purchases, payments, or refunds.
    static func isCreditCardStatement(_ raw: String) -> Bool {
        let text = normalizeText(raw).replacingOccurrences(of: "\n", with: " ").lowercased()
        guard !text.isEmpty else { return false }

        // Preserve actual credit card payments, purchases, cash advances, and refunds
        let hasActualPaidConfirmation = text.contains("thank you for paying")
            || text.contains("thank you for your payment")
            || text.range(of: "\\bpayment\\b.{0,40}\\b(?:received|credited|processed|confirmed|towards|successful|completed)\\b", options: .regularExpression) != nil
            || text.range(of: "\\b(?:received|credited|processed|confirmed)\\b.{0,30}\\bpayment\\b", options: .regularExpression) != nil
            || text.contains("شكراً لسدادك") || text.contains("شكرا لسدادك") || text.contains("تم سداد") || text.contains("تم استلام الدفعة")

        let hasPurchaseOrRefund = text.range(
            of: "\\b(?:purchase\\s+(?:at|of)|pos\\s+purchase|online\\s+purchase|was\\s+used\\s+(?:at|for)|cash\\s+advance|atm\\s+withdrawal|refund|reversal|reversed)\\b|تم شراء|عملية شراء|استرداد",
            options: .regularExpression
        ) != nil

        if hasActualPaidConfirmation || hasPurchaseOrRefund {
            return false
        }

        let hasCardContext = text.range(
            of: "\\b(?:visa|mastercard|master\\s*card|amex|american\\s+express|diners|credimax|credit\\s*card|platinum|signature|infinite|gold\\s+card|titanium|world\\s+elite|rewards\\s+card|card\\s*(?:ending|no\\.?|\\*+))\\b|البطاقة\\s*الائتمانية|بطاقة\\s*(?:فيزا|ماستركارد|ائتمان)|بطاقتك",
            options: .regularExpression
        ) != nil

        let hasStatementPhrase = text.range(
            of: "\\b(?:e-?statement|estatement|billing\\s+statement|monthly\\s+statement|card\\s+statement)\\b|\\bstatement\\b.{0,40}\\b(?:has\\s+been\\s+issued|was\\s+issued|is\\s+issued|issued|is\\s+ready|ready|has\\s+been\\s+generated|generated|is\\s+available|available|balance|due|summary|period|cycle)\\b|كشف\\s*(?:الحساب|حساب\\s*(?:البطاقة|بطاقتك))",
            options: .regularExpression
        ) != nil

        let hasOutstandingPhrase = text.range(
            of: "\\b(?:outstanding\\s+balance|total\\s+(?:amount\\s+)?due|total\\s+outstanding|statement\\s+balance|new\\s+statement\\s+balance)\\b|الرصيد\\s*المستحق|المبلغ\\s*المستحق",
            options: .regularExpression
        ) != nil

        let hasMinimumDuePhrase = text.range(
            of: "\\b(?:minimum\\s+(?:amount\\s+|payment\\s+)?due|min\\.?\\s*(?:payment|amt|amount)?\\s*due|minimum\\s+payment\\b.{0,20}\\bdue|payment\\s+due\\s+date)\\b|الحد\\s*الأدنى\\s*(?:للدفع|للسداد)",
            options: .regularExpression
        ) != nil

        let hasStatementAmountsPhrase = hasOutstandingPhrase || hasMinimumDuePhrase

        if hasCardContext && (hasStatementPhrase || hasStatementAmountsPhrase) {
            return true
        }
        if hasStatementPhrase && hasStatementAmountsPhrase {
            return true
        }
        if hasOutstandingPhrase && hasMinimumDuePhrase {
            return true
        }

        return false
    }

    /// Returns a human-readable reason if the SMS is an OTP, declined transaction, credit card statement, foreign-currency transaction, or non-transaction alert.
    static func nonTransactionReason(_ raw: String, primaryCurrency: String = AppSettings.currency) -> String? {
        guard let kind = classifyNonTransaction(raw, primaryCurrency: primaryCurrency) else {
            return nil
        }
        switch kind {
        case .otp:
            return "Skipped: OTP / verification code message."
        case .declined:
            return "Skipped: Declined or failed transaction alert."
        case .creditCardStatement:
            return "Skipped [\(SMSAlertClassification.creditCardStatement.rawValue)]: Credit card statement notification (informational only, no transaction created)."
        case .informational:
            return "Skipped: Informational bank alert (not a transaction)."
        case .foreignCurrency:
            return foreignTransactionReason(raw, primaryCurrency: primaryCurrency)
                ?? "Skipped: Foreign currency transaction."
        case .promotional:
            return "Skipped [\(SMSAlertClassification.promotional.rawValue)]: Advertisement / promotional offer SMS (ignored automatically)."
        }
    }

    /// Returns a skip reason when an SMS or bank notification represents a foreign-currency account/transaction
    /// (for example `debited from USD Ac Balance USD 6.25` or `for USD 7.25` without a local-currency equivalent).
    static func foreignTransactionReason(_ raw: String, primaryCurrency: String = AppSettings.currency) -> String? {
        let normalized = normalizeText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        let singleLine = normalized.replacingOccurrences(of: "\n", with: " ")
        let localCurrency = normaliseCurrency(primaryCurrency)

        // 1. Explicit foreign-currency account wording (e.g. "debited from USD Ac", "credited to EUR Account")
        let foreignAcctPattern = "(?i)\\b(?:debited\\s+from|credited\\s+to|from|to)\\s+(?:your\\s+)?(\(allCurrencyPattern))\\s+(?:ac|acc|account|a/c|wallet)\\b"
        if let regex = try? NSRegularExpression(pattern: foreignAcctPattern) {
            let matches = regex.matches(in: singleLine, range: NSRange(singleLine.startIndex..., in: singleLine))
            for m in matches {
                if let r = Range(m.range(at: 1), in: singleLine) {
                    let acctCurrency = normaliseCurrency(String(singleLine[r]))
                    if !acctCurrency.isEmpty && acctCurrency != localCurrency {
                        return "Skipped: Foreign currency account transaction (\(acctCurrency) is not \(localCurrency))."
                    }
                }
            }
        }

        // 2. Balance clause reported in a foreign currency (e.g. "Balance USD 6.25")
        if let bal = balanceWithCurrency(in: singleLine),
           let balCur = bal.currency,
           balCur != localCurrency {
            return "Skipped: Foreign currency balance (\(balCur) is not \(localCurrency))."
        }

        // 3. Transaction amount currency check outside the balance clause
        let withoutBal = strippingBalanceClause(from: singleLine)
        let explicitAmounts = explicitCurrencyAmounts(in: withoutBal)
        if !explicitAmounts.isEmpty {
            let hasLocalAmount = explicitAmounts.contains { $0.1 == localCurrency }
            if !hasLocalAmount, let firstForeign = explicitAmounts.first?.1 {
                return "Skipped: Foreign currency transaction (\(firstForeign) is not \(localCurrency))."
            }
        }

        return nil
    }

    /// Splits a pasted block of text into individual SMS messages if multiple messages were pasted together.
    /// Handles both blank-line separated paragraphs and consecutive single-newline separated SMS messages.
    static func splitBatch(_ raw: String) -> [String] {
        let normalized = normalizeText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        let paragraphs = normalized
            .components(separatedBy: CharacterSet.newlines)
            .reduce(into: [[String]]()) { acc, line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed == "---" || trimmed == "===" {
                    if acc.last?.isEmpty == false { acc.append([]) }
                } else {
                    if acc.isEmpty { acc.append([]) }
                    acc[acc.count - 1].append(trimmed)
                }
            }
            .compactMap { lines -> [String]? in
                let nonEmpty = lines.filter { !$0.isEmpty }
                guard !nonEmpty.isEmpty else { return nil }
                // If a paragraph has multiple lines where 2+ lines independently contain a transaction amount
                // (ignoring continuation metadata lines like "Balance BHD..." or "Ref: ..."),
                // split those lines into separate SMS chunks even when there was no blank line between them.
                let isContinuationMeta: (String) -> Bool = { line in
                    let lower = line.trimmingCharacters(in: .whitespaces).lowercased()
                    return lower.range(of: #"^(?:balance|avail\.?\s*bal|available\s+balance|ref(?:erence)?\.?\s*[:#]?|enquiry|tel\b|date\b|time\b|vat\b|رصيد|الرصيد|المرجع|للاستفسار|هاتف)"#, options: .regularExpression) != nil
                }
                let linesWithAmounts = nonEmpty.filter { !isContinuationMeta($0) && amount(in: $0) != nil }
                if nonEmpty.count > 1 && linesWithAmounts.count > 1 {
                    var subChunks: [String] = []
                    for line in nonEmpty {
                        if (!isContinuationMeta(line) && amount(in: line) != nil) || subChunks.isEmpty {
                            subChunks.append(line)
                        } else {
                            subChunks[subChunks.count - 1] += "\n" + line
                        }
                    }
                    return subChunks
                }
                let joined = nonEmpty.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                return joined.isEmpty ? nil : [joined]
            }
            .flatMap { $0 }

        if paragraphs.count > 1 {
            let withAmounts = paragraphs.filter { amount(in: $0) != nil }
            if withAmounts.count > 1 {
                return paragraphs
            }
        }
        return [normalized]
    }

    // MARK: - Bank Identification & Sender / Phone / Reference Extraction

    static func normalizeSender(_ sender: String) -> String {
        normalizeText(sender)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// Extracts core phone digits from a sender string or phone number (stripping +973 / 00973 prefix and punctuation).
    static func normalizePhoneDigits(_ text: String) -> String {
        let normalized = normalizeText(text)
        var digits = String(normalized.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) })
        if digits.hasPrefix("00973") && digits.count > 8 {
            digits.removeFirst(5)
        } else if digits.hasPrefix("973") && digits.count > 8 {
            digits.removeFirst(3)
        }
        return digits
    }

    /// Known Bahrain bank helpline phone numbers for deterministic multi-account identification.
    /// For example: 17515151 -> BisB account, 17123456 -> ila Bank account.
    static let knownBankPhones: [(phone: String, bank: String)] = [
        ("17515151", "BisB"),
        ("17123456", "ila"),
        ("17205555", "BBK"),
        ("17228800", "NBB"),
        ("17565656", "Al Salam"),
        ("17005500", "Al Salam"),
        ("17777777", "KFH"),
        ("17229999", "AUB"),
        ("17543210", "Khaleeji"),
        ("17508508", "Ithmaar"),
        ("13300300", "BenefitPay"),
        ("17543000", "Bank ABC"),
        ("17717717", "Beyon Money"),
        ("17228888", "BFC Pay")
    ]

    /// Known bank reference code prefixes in Bahrain & GCC SMS messages (e.g. BIB103... -> BisB, ALS103... -> Al Salam, ABCO26... -> Bank ABC).
    static let referenceBankPrefixes: [(prefix: String, bank: String)] = [
        ("BIBB", "BisB"),
        ("BISB", "BisB"),
        ("BIB",  "BisB"),
        ("ALSA", "Al Salam"),
        ("ALS",  "Al Salam"),
        ("ILAB", "ila"),
        ("ILA",  "ila"),
        ("ABCO", "Bank ABC"),
        ("ABC",  "Bank ABC"),
        ("NBOB", "NBB"),
        ("NBB",  "NBB"),
        ("BBKU", "BBK"),
        ("BBK",  "BBK"),
        ("KFHB", "KFH"),
        ("KFH",  "KFH"),
        ("AUBB", "AUB"),
        ("AUB",  "AUB"),
        ("KHCB", "Khaleeji"),
        ("KHC",  "Khaleeji"),
        ("FIBB", "Ithmaar"),
        ("ITH",  "Ithmaar"),
        ("BEN",  "BenefitPay"),
        ("BNP",  "BenefitPay"),
        ("BYN",  "Beyon Money"),
        ("BFC",  "BFC Pay")
    ]

    /// Identifies a bank from an SMS reference code prefix (e.g. "BIB103KAK000KZUM" -> "BisB", "ALS103KAU005SVOW" -> "Al Salam").
    static func identifyBankFromReference(_ ref: String?) -> (bank: String, prefix: String)? {
        guard let ref else { return nil }
        let upper = ref.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard upper.count >= 4 else { return nil }
        for item in referenceBankPrefixes {
            if upper.hasPrefix(item.prefix) {
                return (item.bank, item.prefix)
            }
        }
        return nil
    }

    /// Standard 4-letter IBAN bank codes for Bahrain & GCC banks (positions 5..8 of IBAN, e.g. BH69ALSA... -> ALSA -> Al Salam).
    static let ibanBankCodeMap: [String: String] = [
        "ALSA": "Al Salam",
        "BIBB": "BisB",
        "ILAB": "ila",
        "ABCO": "Bank ABC",
        "NBOB": "NBB",
        "BBKU": "BBK",
        "KFHB": "KFH",
        "AUBB": "AUB",
        "KHCB": "Khaleeji",
        "FIBB": "Ithmaar",
        "RJHI": "Al Rajhi",
        "NCBK": "SNB",
        "RIBL": "Riyad Bank",
        "INMA": "Alinma",
        "SABB": "SAB",
        "ALBI": "Bank Albilad",
        "BJAZ": "AlJazira",
        "EBIL": "ENBD",
        "ADCB": "ADCB",
        "NBAD": "FAB",
        "NBOK": "NBK",
        "QNBA": "QNB",
        "BMUS": "Bank Muscat"
    ]

    /// Extracts the bank from the user's source IBAN (full or masked, e.g. BH69ALSA00219XXXXX0020 -> "Al Salam"),
    /// ignoring any recipient/beneficiary IBAN clause.
    static func extractSourceIBANBank(in raw: String) -> (bank: String, code: String)? {
        let singleLine = normalizeText(raw).replacingOccurrences(of: "\n", with: " ")
        let withoutRecipient = singleLine.replacingOccurrences(
            of: "(?i)(?:credited\\s+to|transferred\\s+to|sent\\s+to|beneficiary|recipient|\\bto)\\s+(?!your\\b)(?:iban|a/c|acct|account)?\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number)?\\s*[:\\-]?\\s*(?:(?:BH|SA|AE|KW|QA|OM)[0-9A-Z*xX•#\\-]*?)?[0-9]{3,6}\\b",
            with: " ",
            options: .regularExpression
        )
        let pattern = "(?i)\\b(?:BH|SA|AE|KW|QA|OM)[0-9*xX•#]{2}([A-Z]{4})[0-9A-Z*xX•#]{4,26}\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: withoutRecipient, range: NSRange(withoutRecipient.startIndex..., in: withoutRecipient)),
              let codeRange = Range(match.range(at: 1), in: withoutRecipient) else {
            return nil
        }
        let code = String(withoutRecipient[codeRange]).uppercased()
        if let bank = ibanBankCodeMap[code] {
            return (bank, code)
        }
        return nil
    }

    /// Extracts the SMS sender ID or bank helpline phone number from the explicit Shortcut `sender` parameter,
    /// or directly from the SMS text when the Shortcut automation did not pass the sender ID.
    static func extractSenderOrPhone(in raw: String, explicitSender: String? = nil) -> String? {
        if let explicitSender {
            let trimmed = explicitSender.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        let text = normalizeText(raw)
        let lower = text.lowercased()

        // 1. Check known bank phone numbers in the SMS text (e.g. 17515151 -> BisB, 17123456 -> ila)
        for (phone, _) in knownBankPhones {
            let p1 = phone.prefix(4)
            let p2 = phone.suffix(4)
            let pattern = "(?:\\+?973\\s*|00973\\s*)?\(p1)\\s*\(p2)\\b"
            if lower.range(of: pattern, options: .regularExpression) != nil {
                return phone
            }
        }

        // 2. Check explicit Tel / Call / Phone / Enquiry / From / Sender header or footer in the SMS
        let telPattern = "(?i)\\b(?:tel|call|phone|contact|helpline|enquiry|inquiry|from|sender)\\s*[:\\-]?\\s*(?:\\+?973\\s*|00973\\s*)?([0-9]{4}\\s*[0-9]{4})\\b"
        if let regex = try? NSRegularExpression(pattern: telPattern),
           let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(m.range(at: 1), in: text) {
            return String(text[r]).replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
        }

        return nil
    }

    /// Identifies the SMS sender bank from:
    /// 1. Clearly stating in the SMS sender bank or relevant word (source IBAN bank code or bank name/keyword in SMS text, or Sender ID).
    /// 2. Bank Telephone number (in SMS body or sender).
    /// 3. Reference code prefix (e.g. BIB -> BisB, ALS -> Al Salam, ILA -> ila, ABCO -> Bank ABC, NBB -> NBB, BBK -> BBK, KFH -> KFH).
    static func identifyBank(in raw: String, sender: String? = nil) -> (bank: String?, confidence: SMSConfidence, reason: String?) {
        let text = normalizeText(raw)
        let lower = text.lowercased()
        let effectiveSender = extractSenderOrPhone(in: text, explicitSender: sender)

        // 1. Source IBAN 4-letter bank code in SMS body (e.g. BH69ALSA00219XXXXX0020 -> ALSA -> Al Salam)
        if let ibanInfo = extractSourceIBANBank(in: text) {
            return (ibanInfo.bank, .high, "Identified \(ibanInfo.bank) from source IBAN code '\(ibanInfo.code)'")
        }

        // 2. Clearly saying in SMS sender bank or relevant word (e.g. "Thank you, Al Salam Bank", "BisB", "ila Bank")
        // Note: Do NOT infer "BenefitPay" merely from "Fawri+" or "Fawri" because all Bahrain banks send Fawri+ alerts.
        if let bodyBank = matchExplicitBankName(in: lower, allowBenefitPay: true) {
            return (bodyBank, .high, "Identified \(bodyBank) from bank name in SMS")
        }

        // 3. Bank Telephone number in SMS body (e.g. 17515151 -> BisB, 17123456 -> ila)
        let ref = referenceNumber(in: text)
        let hasBIBRef = ref?.uppercased().hasPrefix("BIB") == true

        for (phone, bank) in knownBankPhones {
            let p1 = phone.prefix(4)
            let p2 = phone.suffix(4)
            let pattern = "(?:tel|call|phone|contact|enquiry|inquiry|helpline)?\\s*[:\\-]?\\s*(?:\\+?973\\s*|00973\\s*)?\(p1)\\s*\(p2)\\b"
            if lower.range(of: pattern, options: .regularExpression) != nil {
                if bank == "BisB" && hasBIBRef {
                    return ("BisB", .high, "Identified BisB via helpline 17515151 and BIB reference prefix")
                }
                return (bank, .high, "Identified \(bank) via bank telephone number \(phone)")
            }
        }

        // 4. Sender ID or Bank Telephone number in sender field
        if let effectiveSender, !effectiveSender.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normSender = normalizeSender(effectiveSender)
            let senderDigits = normalizePhoneDigits(normSender)
            for (phone, bank) in knownBankPhones {
                if senderDigits == phone || normSender.contains(phone) {
                    return (bank, .high, "Identified \(bank) from bank telephone '\(phone)'")
                }
            }
            if normSender == "bisb" || normSender.contains("bahrain islamic") {
                return ("BisB", .high, "Identified BisB from sender ID '\(effectiveSender)'")
            }
            if normSender == "ilabank" || normSender == "ila" || normSender.contains("ila bank") {
                return ("ila", .high, "Identified ila from sender ID '\(effectiveSender)'")
            }
            if let senderBank = matchExplicitBankName(in: normSender, allowBenefitPay: true) {
                return (senderBank, .high, "Identified \(senderBank) from SMS sender ID '\(effectiveSender)'")
            }
        }

        // 5. Reference code prefix (e.g. BIB103KAK000KZUM -> BisB, ALS103KAU005SVOW -> Al Salam, ABCO261107054458 -> Bank ABC)
        if let refBank = identifyBankFromReference(ref) {
            return (refBank.bank, .high, "Identified \(refBank.bank) from reference code prefix '\(refBank.prefix)'")
        }

        // Confidence is low — never guess a bank.
        return (nil, .low, nil)
    }

    private static func matchExplicitBankName(in lower: String, allowBenefitPay: Bool) -> String? {
        let bankMappings: [(bank: String, patterns: [String])] = [
            ("Al Salam", ["al salam bank", "al salam", "alsalam", "بنك السلام", "مصرف السلام"]),
            ("NBB", ["\\bnbb\\b", "national bank of bahrain", "البنك الوطني", "بنك البحرين الوطني"]),
            ("BBK", ["\\bbbk\\b", "bank of bahrain and kuwait", "بنك البحرين والكويت"]),
            ("BisB", ["\\bbisb\\b", "bahrain islamic", "البحرين الإسلامي", "البحرين الاسلامي"]),
            ("KFH", ["\\bkfh\\b", "kuwait finance house", "بيت التمويل الكويتي", "بيتك"]),
            ("ila", ["\\bila bank\\b", "\\bila\\b", "بنك إلى", "بنك الى"]),
            ("AUB", ["\\baub\\b", "ahli united", "الأهلي المتحد"]),
            ("Bank ABC", ["bank abc", "المؤسسة العربية المصرفية"]),
            ("Khaleeji", ["khaleeji", "خليجي بنك", "المصرف الخليجي"]),
            ("Ithmaar", ["ithmaar", "بنك إثمار", "بنك اثمار"]),
            ("Beyon Money", ["beyon money", "بيون موني"]),
            ("BFC Pay", ["bfc pay", "bfc exchange"]),
            ("stc pay", ["stc pay", "stcpay", "stc bank", "اس تي سي باي"]),
            ("Al Rajhi", ["alrajhi", "al rajhi", "مصرف الراجحي", "الراجحي"]),
            ("SNB", ["\\bsnb\\b", "saudi national bank", "البنك الأهلي", "الأهلي السعودي"]),
            ("Riyad Bank", ["riyad bank", "بنك الرياض"]),
            ("Alinma", ["alinma", "مصرف الإنماء", "الإنماء", "الانماء"]),
            ("SAB", ["\\bsab\\b", "saudi awwal", "البنك الأول", "ساب"]),
            ("Bank Albilad", ["albilad", "بنك البلاد", "البلاد"]),
            ("AlJazira", ["bank aljazira", "بنك الجزيرة"]),
            ("urpay", ["urpay", "يورباي"]),
            ("ENBD", ["emirates nbd", "\\benbd\\b", "الإمارات دبي الوطني"]),
            ("ADCB", ["\\badcb\\b", "أبوظبي التجاري"]),
            ("FAB", ["first abu dhabi", "\\bfab\\b", "أبوظبي الأول"]),
            ("NBK", ["\\bnbk\\b", "national bank of kuwait", "الوطني الكويتي"]),
            ("QNB", ["\\bqnb\\b", "قطر الوطني"]),
            ("Bank Muscat", ["bank muscat", "بنك مسقط"]),
        ]
        for (bank, patterns) in bankMappings {
            for pattern in patterns {
                if pattern.hasPrefix("\\b") {
                    if lower.range(of: pattern, options: .regularExpression) != nil { return bank }
                } else if lower.contains(pattern) {
                    return bank
                }
            }
        }
        for custom in BahrainBankCatalog.customBanks {
            let clean = custom.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let target = clean.lowercased()
            if target.count <= 4, target.range(of: "^[a-z0-9]+$", options: .regularExpression) != nil {
                let escaped = NSRegularExpression.escapedPattern(for: target)
                if lower.range(of: "\\b\(escaped)\\b", options: .regularExpression) != nil { return clean }
            } else if lower.contains(target) {
                return clean
            }
        }
        if allowBenefitPay {
            let benefitPatterns = ["benefitpay", "benefit pay", "بنفت باي", "تطبيق بنفت"]
            if benefitPatterns.contains(where: { lower.contains($0) }) || lower.trimmingCharacters(in: .whitespaces) == "benefit" {
                return "BenefitPay"
            }
        }
        return nil
    }

    static func accountHint(in text: String, sender: String? = nil) -> String? {
        let id = identifyBank(in: text, sender: sender)
        return id.confidence == .low ? nil : id.bank
    }

    // MARK: - Main Parse Entrypoint

    static func parse(_ raw: String, sender: String? = nil, context: ModelContext? = nil) -> ParsedSMS? {
        let normalized = normalizeText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        guard nonTransactionReason(normalized) == nil else { return nil }

        let effectiveSender = extractSenderOrPhone(in: normalized, explicitSender: sender)
        var bankInfo = identifyBank(in: normalized, sender: effectiveSender)

        guard let (amt, currency) = amount(in: normalized), amt > 0 else { return nil }
        let singleLine = normalized.replacingOccurrences(of: "\n", with: " ")
        let lower = singleLine.lowercased()

        let ref = referenceNumber(in: singleLine)
        let bal = balance(in: normalized)
        let (parsedDate, parsedTime) = extractDateAndTime(in: singleLine)
        let rail = detectRail(in: singleLine)
        let suffixes = extractSuffixes(in: singleLine)

        // If bank was identified via ABCO reference prefix ("Bank ABC") and the matched account by digits is an "ila" account
        // (since ila is Bank ABC's digital bank and uses ABCO Fawri+ reference codes), refine detected bank to "ila".
        if bankInfo.bank == "Bank ABC",
           bankInfo.reason?.contains("reference code") == true,
           let context,
           let d = suffixes.accountSuffix,
           let accByDigits = findMatchingAccount(suffix: d, in: context),
           accountMatchesBank(accByDigits, bank: "ila") {
            bankInfo = ("ila", .high, "Identified ila from account digits '\(d)' and ABCO reference code")
        }

        let defaultMatchedAccountID: UUID? = context.flatMap {
            findMatchingAccount(forBank: bankInfo.bank, senderOrPhone: effectiveSender, digits: suffixes.accountSuffix, in: $0)?.id
        }

        // Helper to apply highest-priority user TransactionRule (if any matches) to a ParsedSMS result
        func applyUserTransactionRuleIfMatching(_ parsed: inout ParsedSMS) {
            let inferredLoc = LocationService.inferLocation(from: singleLine, merchant: parsed.merchant)
            let evalContext = RuleEvaluationContext(
                merchant: parsed.merchant,
                recipientIBAN: parsed.recipientSuffix,
                accountDigits: parsed.accountSuffix,
                bank: parsed.detectedBank,
                smsSender: parsed.sender,
                accountID: parsed.accountID,
                locationName: inferredLoc?.name,
                amount: parsed.amount,
                isIncome: parsed.isIncome,
                reference: parsed.referenceNumber,
                note: parsed.note ?? "",
                rawText: normalized
            )
            let resolution = TransactionRuleStore.shared.evaluateRules(for: evalContext)
            switch resolution {
            case .noMatch:
                return
            case .conflict(_, _, let reason):
                parsed.classificationReason = reason
                return
            case .matched(let match, let reason):
                let rule = match.rule
                let act = rule.actions
                parsed.preRuleCategory = parsed.category
                parsed.matchedUserRuleID = rule.id

                if let setInc = act.setIsIncome {
                    parsed.isIncome = setInc
                }
                if let tk = act.effectiveTransferKind {
                    switch tk {
                    case .internalTransfer:
                        parsed.transactionType = .internalTransfer
                        parsed.category = .internalTransfer
                        parsed.isIncome = false
                        if let fromID = act.fromAccountID {
                            parsed.accountID = fromID
                        }
                        if let toID = act.toAccountID, toID != parsed.accountID {
                            parsed.toAccountID = toID
                        }
                    case .externalTransfer:
                        parsed.transactionType = parsed.isIncome ? .transferIn : .transferOut
                        parsed.category = .transfers
                        parsed.toAccountID = nil
                        parsed.goalID = nil
                        if let fromID = act.fromAccountID {
                            parsed.accountID = fromID
                        }
                    }
                } else if let cat = act.category {
                    parsed.category = cat
                    if cat == .transferIn {
                        parsed.isIncome = true
                        parsed.transactionType = .transferIn
                        parsed.toAccountID = nil
                    } else if cat.isTransferCategory {
                        parsed.isIncome = false
                        parsed.transactionType = .transferOut
                        parsed.toAccountID = nil
                    } else if cat.isIncomeCategory {
                        parsed.isIncome = true
                        parsed.transactionType = .income
                        parsed.toAccountID = nil
                    } else {
                        parsed.transactionType = parsed.isIncome ? .income : .expense
                        parsed.toAccountID = nil
                    }
                    if let fromID = act.overrideAccountID ?? act.fromAccountID {
                        parsed.accountID = fromID
                    }
                } else if let fromID = act.overrideAccountID ?? act.fromAccountID {
                    parsed.accountID = fromID
                }
                if let m = act.setMerchant?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty {
                    parsed.merchant = m
                }
                if let b = act.setBank?.trimmingCharacters(in: .whitespacesAndNewlines), !b.isEmpty {
                    parsed.detectedBank = b
                    parsed.accountHint = b
                    parsed.bankConfidence = .high
                }
                if let n = act.setNote?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                    parsed.note = n
                }
                if let g = act.setGoalID {
                    parsed.goalID = g
                }
                parsed.confidence = .high
                parsed.classificationReason = reason
                parsed.matchedUserRule = true
            }
        }

        // 1. Check Verified Rule: BisB / Bahrain Outgoing Fawri+ Payment credited to recipient IBAN
        // Confirmed format:
        // "Fawri+ payment BHD3.000, ref: BIB103KAK000KZUM was credited to IBAN ending 0846 on 2026/10/27 15:26. Balance BHD263.195. Tel: 17515151"
        if var bisbResult = parseVerifiedFawriPlusCreditedToIBAN(
            singleLine: singleLine,
            amount: amt,
            currency: currency,
            reference: ref,
            balance: bal,
            date: parsedDate,
            timeString: parsedTime,
            bankInfo: bankInfo,
            sender: effectiveSender,
            context: context
        ) {
            if bisbResult.accountID == nil { bisbResult.accountID = defaultMatchedAccountID }
            applyUserTransactionRuleIfMatching(&bisbResult)
            return bisbResult
        }

        // 2. Credit card (Visa) payment confirmation, e.g.
        // "Dear ISA, Thank you for paying BHD 457.558 on 24/10 for your VISA INFINITE card. Available Bal BHD 5000. Tel 17515151"
        // The money left the user's bank account and paid down the card; "Available Bal" is the card's available limit.
        if var cardPayment = parseCreditCardPayment(
            singleLine: singleLine,
            lower: lower,
            amount: amt,
            currency: currency,
            reference: ref,
            balance: bal,
            date: parsedDate,
            timeString: parsedTime,
            bankInfo: bankInfo,
            sender: effectiveSender,
            context: context
        ) {
            if cardPayment.accountID == nil { cardPayment.accountID = defaultMatchedAccountID }
            applyUserTransactionRuleIfMatching(&cardPayment)
            return cardPayment
        }

        // 3. Classify the transaction using complete message structure and account context
        let classification = classifyTransaction(
            normalized: normalized,
            singleLine: singleLine,
            lower: lower,
            rail: rail,
            suffixes: suffixes,
            bank: bankInfo.bank,
            context: context
        )

        let matchedSourceAccount = context.flatMap { ctx in
            if let d = suffixes.accountSuffix, let acc = findMatchingAccount(suffix: d, in: ctx) {
                return acc
            }
            if let acc = findAccountInSMSText(singleLine, detectedBank: bankInfo.bank, in: ctx) {
                return acc
            }
            return findMatchingAccount(forBank: bankInfo.bank, senderOrPhone: effectiveSender, digits: suffixes.accountSuffix, in: ctx)
        }
        let resolvedSourceAccountID = matchedSourceAccount?.id ?? defaultMatchedAccountID

        let txType = classification.type
        let resolvedToAccountID = classification.toAccountID
        let resolvedGoalID = classification.goalID
        let customCounterparty = classification.counterparty
        let customReason = classification.reason

        let isIncome = txType.isIncomeDirection
        let extractedMerchant = customCounterparty
            ?? merchant(in: normalized, isIncome: isIncome, rail: rail, recipientSuffix: suffixes.recipientSuffix)
            ?? defaultMerchant(for: txType, rail: rail, recipientSuffix: suffixes.recipientSuffix)

        var category: SpendCategory
        var subcategory: SpendCategory? = nil

        switch txType {
        case .internalTransfer:
            category = .internalTransfer
        case .transferIn:
            category = .transferIn
        case .transferOut:
            category = .transfers
        case .income:
            if let context, let learned = Categorizer.learnedMatch(for: extractedMerchant, in: context, isIncome: true) {
                category = learned.category
                subcategory = learned.subcategory
            } else {
                category = .income
            }
        case .fee:
            category = .bills
        case .refund:
            if let context, let learned = Categorizer.learnedMatch(for: extractedMerchant, in: context, isIncome: false) {
                category = learned.category
                subcategory = learned.subcategory
            } else if let guessed = Categorizer.guess(extractedMerchant), guessed != .income, guessed != .transfers {
                category = guessed
            } else {
                category = .other
            }
        case .expense:
            if let context, let learned = Categorizer.learnedMatch(for: extractedMerchant, in: context, isIncome: false) {
                category = learned.category
                subcategory = learned.subcategory
            } else {
                let guessed = Categorizer.guess(extractedMerchant) ?? Categorizer.guess(singleLine)
                if let guessed, guessed != .income, guessed != .transfers {
                    category = guessed
                } else {
                    category = .other
                }
            }
        case .unknown:
            category = .other
        }

        var result = ParsedSMS(
            amount: amt,
            currency: currency,
            isIncome: isIncome,
            merchant: extractedMerchant,
            category: category,
            subcategory: subcategory,
            date: parsedDate,
            accountHint: bankInfo.bank,
            cardDigits: suffixes.accountSuffix,
            balance: bal,
            note: buildNote(rail: rail, reference: ref),
            transactionType: txType,
            detectedBank: bankInfo.bank,
            bankConfidence: bankInfo.confidence,
            confidence: txType == .internalTransfer ? .high : classification.confidence,
            classificationReason: customReason,
            referenceNumber: ref,
            accountSuffix: suffixes.accountSuffix,
            recipientSuffix: suffixes.recipientSuffix,
            timeString: parsedTime,
            sender: effectiveSender,
            accountID: resolvedSourceAccountID,
            toAccountID: resolvedToAccountID,
            goalID: resolvedGoalID
        )
        applyUserTransactionRuleIfMatching(&result)
        return result
    }

    // MARK: - Verified BisB Outgoing Fawri+ Rule

    private static func parseVerifiedFawriPlusCreditedToIBAN(
        singleLine: String,
        amount: Double,
        currency: String?,
        reference: String?,
        balance: Double?,
        date: Date?,
        timeString: String?,
        bankInfo: (bank: String?, confidence: SMSConfidence, reason: String?),
        sender: String?,
        context: ModelContext?
    ) -> ParsedSMS? {
        // Matches: "Fawri+ payment BHD3.000, ref: BIB103KAK000KZUM was credited to IBAN ending 0846 on 2026/10/27 15:26. Balance BHD263.195. Tel: 17515151"
        let pattern = "(?i)\\b(fawri\\+?|فوري\\+?)\\s+(?:payment|transfer)\\s+(?:\(allCurrencyPattern))?\\s*[0-9][0-9,]*(?:\\.[0-9]+)?\\s*(?:,\\s*ref(?:erence)?\\s*:\\s*([A-Z0-9\\-]+))?\\s+was\\s+credited\\s+to\\s+iban\\s+ending\\s+(?:with\\s+|in\\s+)?[x*#]*([0-9]{3,6})\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: singleLine, range: NSRange(singleLine.startIndex..., in: singleLine)) else {
            return nil
        }

        let serviceName: String = {
            if let r = Range(match.range(at: 1), in: singleLine) {
                return singleLine[r].contains("+") ? "Fawri+" : "Fawri"
            }
            return "Fawri+"
        }()

        let matchedRef: String? = {
            if let r = Range(match.range(at: 2), in: singleLine) {
                return String(singleLine[r])
            }
            return reference
        }()

        guard let recipRange = Range(match.range(at: 3), in: singleLine) else { return nil }
        let recipientIBANSuffix = String(singleLine[recipRange])

        let matchedSourceAcc = context.flatMap {
            findMatchingAccount(forBank: bankInfo.bank, senderOrPhone: sender, in: $0)
        }

        // Single SMS rule: A single SMS is never marked as internalTransfer on its own
        // (Internal Transfer between accounts applies only when matched with another SMS at the same date & time).
        // Savings goal linking only works automatically if marked as internal transfer or added manually.
        let txType: SMSTransactionType = .transferOut
        let toAccID: UUID? = nil
        let matchedGoalID: UUID? = nil
        let merch = "IBAN ending \(recipientIBANSuffix)"
        let reason = "Verified \(bankInfo.bank ?? "Bahrain bank") \(serviceName) outgoing payment format (payment credited to recipient IBAN ending \(recipientIBANSuffix); reported balance is sender's balance after transfer)"

        return ParsedSMS(
            amount: amount,
            currency: currency ?? "BHD",
            isIncome: false,
            merchant: merch,
            category: txType == .internalTransfer ? .internalTransfer : .transfers,
            subcategory: nil,
            date: date,
            accountHint: bankInfo.bank,
            cardDigits: nil,
            balance: balance,
            note: buildNote(rail: serviceName, reference: matchedRef),
            transactionType: txType,
            detectedBank: bankInfo.bank,
            bankConfidence: bankInfo.confidence,
            confidence: .high,
            classificationReason: reason,
            referenceNumber: matchedRef,
            accountSuffix: nil,
            recipientSuffix: recipientIBANSuffix,
            timeString: timeString,
            sender: sender,
            accountID: matchedSourceAcc?.id,
            toAccountID: toAccID,
            goalID: matchedGoalID
        )
    }

    // MARK: - Credit Card (Visa) Payment Rule

    private static func parseCreditCardPayment(
        singleLine: String,
        lower: String,
        amount: Double,
        currency: String?,
        reference: String?,
        balance: Double?,
        date: Date?,
        timeString: String?,
        bankInfo: (bank: String?, confidence: SMSConfidence, reason: String?),
        sender: String?,
        context: ModelContext?
    ) -> ParsedSMS? {
        let patterns = [
            // "Thank you for paying BHD 457.558 on 24/10 for your VISA INFINITE card"
            "(?i)\\bthank\\s+you\\s+for\\s+(?:paying|your\\s+payment\\s+of)\\b.*?\\bfor\\s+your\\s+(.+?)\\s+(?:credit\\s+)?card\\b",
            // "Payment of BHD 100.000 received towards your VISA PLATINUM card"
            "(?i)\\bpayment\\s+(?:of\\s+)?.*?\\b(?:received|credited)\\s+(?:towards|to|for)\\s+your\\s+(.+?)\\s+(?:credit\\s+)?card\\b",
            // Arabic: "شكراً لسدادك ... لبطاقة فيزا"
            "(?:شكرا|شكراً)\\s+(?:لسدادك|لسداد|لدفعك).*?(?:بطاقة|لبطاقة|بطاقتك)\\s*([^\\.،,]{0,30})"
        ]
        var matched = false
        var cardName: String?
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let m = regex.firstMatch(in: singleLine, range: NSRange(singleLine.startIndex..., in: singleLine)) else { continue }
            matched = true
            if m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: singleLine) {
                let raw = String(singleLine[r]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                if !raw.isEmpty && raw.count <= 30 { cardName = raw }
            }
            break
        }
        guard matched else { return nil }

        // Payment date such as "on 24/10" (day/month without a year)
        var resolvedDate = date
        if resolvedDate == nil,
           let regex = try? NSRegularExpression(pattern: "\\b([0-3]?[0-9])/([01]?[0-9])\\b(?!/)"),
           let m = regex.firstMatch(in: singleLine, range: NSRange(singleLine.startIndex..., in: singleLine)),
           let dr = Range(m.range(at: 1), in: singleLine), let mr = Range(m.range(at: 2), in: singleLine),
           let day = Int(singleLine[dr]), let month = Int(singleLine[mr]), (1...31).contains(day), (1...12).contains(month) {
            let cal = Calendar.current
            var comps = DateComponents()
            comps.year = cal.component(.year, from: .now)
            comps.month = month
            comps.day = day
            comps.hour = 12
            if var d = cal.date(from: comps) {
                if d > Date.now.addingTimeInterval(86_400), let prev = cal.date(byAdding: .year, value: -1, to: d) { d = prev }
                resolvedDate = applyTimeString(timeString, to: d) ?? d
            }
        }

        let suffixes = extractSuffixes(in: singleLine)
        let card = context.flatMap { ctx -> Account? in
            if let d = suffixes.accountSuffix,
               let byDigits = findMatchingAccount(suffix: d, in: ctx),
               byDigits.kind == .creditCard {
                return byDigits
            }
            if let byText = findAccountInSMSText(singleLine, detectedBank: bankInfo.bank, in: ctx),
               byText.kind == .creditCard {
                return byText
            }
            return findCreditCardAccount(cardName: cardName, in: ctx)
        }
        let displayCard = card?.name ?? cardName.map { $0.capitalized } ?? "Visa card"
        let reason = card != nil
            ? "Credit card payment confirmation: paid \(displayCard) from your bank account. 'Available Bal' is the card's available limit, not the bank balance."
            : "Credit card payment confirmation. Add your Visa card as a Credit card account so its balance is paid down automatically. 'Available Bal' is the card's available limit."

        return ParsedSMS(
            amount: amount,
            currency: currency ?? "BHD",
            isIncome: false,
            merchant: "Payment to \(displayCard)",
            category: .visaTransfer,
            subcategory: nil,
            date: resolvedDate,
            accountHint: bankInfo.bank,
            cardDigits: suffixes.accountSuffix,
            balance: balance,
            note: buildNote(rail: "Card payment", reference: reference),
            transactionType: .internalTransfer,
            detectedBank: bankInfo.bank,
            bankConfidence: bankInfo.confidence,
            confidence: .high,
            classificationReason: reason,
            referenceNumber: reference,
            accountSuffix: suffixes.accountSuffix,
            recipientSuffix: suffixes.recipientSuffix,
            timeString: timeString,
            sender: sender,
            toAccountID: card?.id,
            goalID: nil,
            balanceIsCardLimit: true
        )
    }

    /// Finds the user's credit card account that best matches a card name from an SMS (e.g. "VISA INFINITE").
    static func findCreditCardAccount(cardName: String?, in context: ModelContext) -> Account? {
        let cards = ((try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? [])
            .filter { $0.kind == .creditCard }
        guard !cards.isEmpty else { return nil }
        if let cardName {
            let tokens = cardName.lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .map(String.init)
                .filter { $0.count >= 3 && $0 != "card" && $0 != "your" }
            if !tokens.isEmpty {
                let scored = cards.map { acc -> (Account, Int) in
                    let hay = "\(acc.name) \(acc.institution)".lowercased()
                    return (acc, tokens.filter { hay.contains($0) }.count)
                }
                if let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 { return best.0 }
            }
        }
        if cards.count == 1 { return cards[0] }
        return cards.first(where: { $0.name.lowercased().contains("visa") }) ?? cards.first
    }

    // MARK: - Complete Message Classification

    private struct ClassificationOutcome {
        var type: SMSTransactionType
        var confidence: SMSConfidence
        var reason: String
        var counterparty: String? = nil
        var toAccountID: UUID? = nil
        var goalID: UUID? = nil
    }

    private static func classifyTransaction(
        normalized: String,
        singleLine: String,
        lower: String,
        rail: String?,
        suffixes: (accountSuffix: String?, recipientSuffix: String?),
        bank: String?,
        context: ModelContext?
    ) -> ClassificationOutcome {

        // 1. Explicit Refund / Reversal check (must come before generic credit/purchase keywords)
        let refundPatterns = [
            "\\brefund(?:ed)?\\b", "\\breversal\\b", "\\breversed\\b", "\\bcredited back\\b", "\\bchargeback\\b",
            "استرداد", "مرتجع", "عكس عملية", "إلغاء عملية شراء"
        ]
        if refundPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) {
            return ClassificationOutcome(
                type: .refund,
                confidence: .high,
                reason: "Matched explicit refund/reversal wording in SMS"
            )
        }

        // 2. Explicit Bank Fee / Service Charge check
        let feePatterns = [
            "\\bservice fee\\b", "\\btransfer fee\\b", "\\bbank fee\\b", "\\bcard fee\\b", "\\bannual fee\\b",
            "\\bmaintenance fee\\b", "\\blate fee\\b", "\\batm fee\\b", "\\bvat on fee\\b", "\\bbank charge(?:s)?\\b",
            "\\bservice charge(?:s)?\\b", "\\bfee of\\b", "\\bcharge of\\b.*\\bfee\\b",
            "رسوم خدمة", "رسوم تحويل", "رسوم سنوية", "رسوم البطاقة", "رسوم الصراف", "عمولة بنكية", "خصم رسوم"
        ]
        if feePatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) {
            return ClassificationOutcome(
                type: .fee,
                confidence: .high,
                reason: "Matched explicit bank fee or service charge wording",
                counterparty: bank.map { "\($0) Fee" } ?? "Bank Fee"
            )
        }

        // 3. Note: Rule 6 (Explicit Internal Transfer Wording or Matching Own Accounts)
        // applies ONLY when two SMS messages match in date & time during import deduplication/merging.
        // A single SMS by itself is classified as a transfer (transferOut / transferIn) rather than internalTransfer.
        let internalPatterns = [
            "\\binternal transfer\\b", "\\btransfer between your accounts\\b", "\\btransferred between your accounts\\b",
            "\\bto your own account\\b", "تحويل بين حساباتك", "تحويل داخلي بين حساباتك"
        ]
        if internalPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) {
            let legDir = analyzeTransferLegDirection(in: normalized)
            return ClassificationOutcome(
                type: legDir == .credit ? .transferIn : .transferOut,
                confidence: .high,
                reason: "Matched transfer wording (will convert to Internal Transfer only if matched with a second SMS at the same date & time)"
            )
        }

        // 4. Explicit Salary / Payroll / Allowance Income check
        let salaryPatterns = [
            "\\bsalary\\b", "\\bpayroll\\b", "\\bwages\\b", "\\bstipend\\b", "\\bdividend\\b",
            "\\bsocial insurance\\b", "\\btamkeen\\b", "\\bministry of\\b",
            "راتب", "إيداع راتب", "ايداع راتب", "رواتب", "أرباح", "تمكين", "التأمينات", "حساب المواطن"
        ]
        let hasSalaryKeyword = salaryPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })
        let hasDebitKeyword = lower.range(of: "\\b(?:debited|withdrawn|sent to|paid to|transfer to|used for)\\b|تم خصم|حوالة صادرة|تحويل صادر", options: .regularExpression) != nil

        if hasSalaryKeyword && !hasDebitKeyword {
            return ClassificationOutcome(
                type: .income,
                confidence: .high,
                reason: "Matched verified salary/income credit pattern",
                counterparty: lower.contains("salary") || lower.contains("راتب") ? "Salary" : nil
            )
        }

        // 5. Card Purchases / POS / Online Purchases / Bill Payments / ATM Withdrawals
        // Detect explicit card-use alerts BEFORE generic transfer keyword checks so merchants like
        // "BFC Remittance" paid via "using your Debit card 7854" or "using your VISA card 1843 at LUMEE"
        // are always classified as card expenses, never transfers or unknown.
        let isExplicitCardPurchase =
            lower.range(of: "\\busing\\s+your\\s+(?:[a-z]+\\s+){0,3}card\\b", options: .regularExpression) != nil
            || lower.range(of: "\\bcard\\b.*\\b(?:used for|purchase|charged|debited)\\b", options: .regularExpression) != nil
            || lower.range(of: "\\b(?:visa|mastercard|debit|credit|prepaid|mada)\\s+card\\s*(?:ending\\s+|no\\.?\\s*)?[0-9*x•]{3,6}\\s+(?:for|at|was\\s+used)\\b", options: .regularExpression) != nil
            || lower.contains("تم استخدام بطاقتك") || lower.contains("استخدام بطاقة")

        if isExplicitCardPurchase {
            return ClassificationOutcome(
                type: .expense,
                confidence: .high,
                reason: "Matched verified card purchase SMS pattern"
            )
        }

        // 6. Fawri+ / Fawri / Bank Transfer / IBAN Transfer analysis
        let isTransferContext = (rail?.contains("Fawri") == true)
            || lower.range(of: "\\b(?:fawri\\+?|iban|bank transfer|wire transfer|remittance|inward transfer|outward transfer|incoming transfer|outgoing transfer|transfer|sarie)\\b|فوري\\+?|حوالة|تحويل بنكي|تحويل فوري|آيبان", options: .regularExpression) != nil

        if isTransferContext {
            return classifyTransferMessage(
                normalized: normalized,
                singleLine: singleLine,
                lower: lower,
                rail: rail,
                suffixes: suffixes,
                bank: bank,
                context: context
            )
        }

        // 7. Other POS / Online Purchases / Bill Payments / ATM Withdrawals / Debits
        let verifiedExpensePatterns = [
            "\\bcard\\b.*\\b(?:used for|purchase|charged|debited|transaction|txn|payment)\\b",
            "\\b(?:pos|apple pay|samsung pay|benefitpay)\\s*(?:purchase|payment|txn|transaction)\\b",
            "\\b(?:debited|has been debited|deducted|withdrawn|cash withdrawal|atm withdrawal|spent)\\b",
            "\\b(?:bill payment|sadad payment|paid to)\\b",
            "\\bpurchase\\s+(?:of|at|for|amount)\\b",
            "تم خصم", "خصم مبلغ", "شراء عبر", "عملية شراء", "نقاط البيع", "سحب صراف", "سحب نقدي", "سداد فاتورة", "دفع فاتورة"
        ]
        let isVerifiedExpense = verifiedExpensePatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })

        // Check for conflicting credit signals on non-transfer messages
        let creditSignals = [
            "\\b(?:was|is|has\\s+been)?\\s*credited\\b",
            "\\bcredited\\s+(?:to\\s+your|with)?\\b",
            "\\bcredit\\s+(?:transaction|txn|alert|advice|amount|of|to)\\b",
            "\\breceived\\s+in\\s+your\\b",
            "\\bdeposit(?:ed)?\\b",
            "تم إيداع", "تم ايداع", "تمت إضافة", "وارد لحسابك", "تم قيد"
        ]
        let hasCreditSignal = creditSignals.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })

        if isVerifiedExpense && !hasCreditSignal {
            return ClassificationOutcome(
                type: .expense,
                confidence: .high,
                reason: "Matched verified purchase/debit/bill payment SMS pattern"
            )
        }

        // 7. Verified non-transfer Deposit / Credit to user's account
        if hasCreditSignal && !isVerifiedExpense && !lower.contains("credited to iban ending") {
            return ClassificationOutcome(
                type: .income,
                confidence: .medium,
                reason: "Matched account deposit/credit pattern"
            )
        }

        // 8. Uncertain / Ambiguous message — keep categorized as Other without forcing user review
        return ClassificationOutcome(
            type: .unknown,
            confidence: .low,
            reason: "Uncertain SMS format or ambiguous transaction direction; categorized as Other"
        )
    }

    private static func classifyTransferMessage(
        normalized: String,
        singleLine: String,
        lower: String,
        rail: String?,
        suffixes: (accountSuffix: String?, recipientSuffix: String?),
        bank: String?,
        context: ModelContext?
    ) -> ClassificationOutcome {
        // Verified Outgoing Transfer patterns:
        // - "Fawri+ transfer of BHD ... to ... from ..."
        // - "Fawri+ payment ... was credited to IBAN ending ..."
        // - "Transfer of BHD ... from your account ... to ..."
        // - "Your account ... has been debited ... Fawri+ / transfer to ..."
        // - "Outward transfer / Outgoing Fawri+ / sent via Fawri+"
        // - Arabic: "حوالة صادرة" / "تحويل صادر" / "تم خصم ... تحويل إلى" / "تم تحويل مبلغ ... من حسابك إلى"
        let outgoingPatterns = [
            "\\bfawri\\+?\\s+transfer\\s+of\\b(?!.*\\bfrom\\s+(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b).*\\b(?<!credited\\s)to\\b",
            "\\btransfer\\s+of\\b.*\\bto\\b.*\\bfrom\\b",
            "\\btransfer\\s+of\\b.*\\bfrom\\s+(?:your\\s+)?(?:a/c|acct|account|iban)\\b.*\\b(?<!credited\\s)to\\b",
            "\\b(?:debited|deducted)\\b.*\\b(?:fawri|transfer|iban|to)\\b",
            "\\b(?:fawri\\+?|transfer)\\b.*\\b(?:debited|deducted)\\s+from\\b",
            "\\b(?:outward|outgoing)\\s+(?:fawri\\+?|transfer|remittance)\\b",
            "\\bsent\\s+(?:via\\s+fawri\\+?|to\\s+iban)\\b",
            "\\bpayment\\b.*\\bwas\\s+credited\\s+to\\s+iban\\s+ending\\b",
            "حوالة صادرة", "تحويل صادر", "حوالة فوري\\+? صادرة", "تم خصم.*(?:فوري|تحويل|حوالة)", "تم تحويل مبلغ.*إلى"
        ]

        // Verified Incoming Transfer patterns:
        // - "You have received a Fawri+ transfer of BHD ... from ..."
        // - "Your account ending ... has been credited with BHD ... via Fawri+ from ..."
        // - "Incoming / Inward Fawri+ transfer ... to your account"
        // - "Fawri+ transfer of BHD ... from ... credited to your account / BHD Ac"
        // - Arabic: "حوالة واردة" / "تحويل وارد" / "حوالة فوري+ واردة" / "تم إيداع حوالة" / "تم استلام تحويل"
        let incomingPatterns = [
            "\\breceived\\s+(?:a\\s+)?(?:fawri\\+?|transfer|payment|amount)\\b",
            "\\b(?:fawri\\+?|transfer|payment|amount)\\b.*\\breceived\\s+(?:from|in|into|to)\\b",
            "\\breceived\\s+from\\s+(?:iban|a/c|acct|acc|account)\\b",
            "\\bfrom\\s+(?!your\\b)(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b",
            "\\byour\\s+(?:a/c|acct|acc|ac|account|iban)\\b.*\\b(?:has\\s+been\\s+)?credited\\b",
            "\\bcredited\\s+to\\s+(?:your\\s+)?(?:[a-z]{3}\\s+)?(?:a/c|acct|acc|ac|account|iban)\\b(?!\\s+ending)",
            "\\b(?:inward|incoming)\\s+(?:fawri\\+?|transfer|remittance|payment)\\b",
            "حوالة واردة", "تحويل وارد", "حوالة فوري\\+? واردة", "تم إيداع حوالة", "تم ايداع حوالة", "تم استلام حوالة", "تم استلام تحويل"
        ]

        let isOutgoing = outgoingPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })
        let isIncoming = incomingPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })

        if isOutgoing && !isIncoming {
            return ClassificationOutcome(
                type: .transferOut,
                confidence: .high,
                reason: "Matched verified outgoing \(rail ?? "bank") transfer pattern"
            )
        }

        if isIncoming && !isOutgoing {
            return ClassificationOutcome(
                type: .transferIn,
                confidence: .high,
                reason: "Matched verified incoming \(rail ?? "bank") transfer pattern"
            )
        }

        // Direction cannot be determined reliably — keep categorized as Other without forcing user review
        return ClassificationOutcome(
            type: .unknown,
            confidence: .low,
            reason: "Uncertain SMS format or ambiguous transaction direction; categorized as Other"
        )
    }

    static let bankAliasTable: [String: [String]] = [
        "bisb": ["bisb", "bahrain islamic", "البحرين الإسلامي", "البحرين الاسلامي", "17515151"],
        "ila": ["ila", "ilabank", "ila bank", "بنك إلى", "بنك الى", "17123456"],
        "nbb": ["nbb", "national bank of bahrain", "البنك الوطني", "17228800"],
        "bbk": ["bbk", "bank of bahrain and kuwait", "البحرين والكويت", "17205555"],
        "al salam": ["al salam", "alsalam", "al salam bank", "salam", "بنك السلام", "السلام", "17565656"],
        "kfh": ["kfh", "kuwait finance", "بيت التمويل", "بيتك", "17777777"],
        "aub": ["aub", "ahli united", "الأهلي المتحد", "17229999"],
        "khaleeji": ["khaleeji", "khaleeji bank", "خليجي", "17543210"],
        "ithmaar": ["ithmaar", "ithmaar bank", "إثمار", "اثمار", "17508508"],
        "benefitpay": ["benefitpay", "benefit pay", "benefit", "بنفت", "13300300"],
        "bank abc": ["bank abc", "abc", "العربية المصرفية"],
        "beyon money": ["beyon money", "beyon", "بيون"],
        "bfc pay": ["bfc pay", "bfc"],
        "stcpay": ["stc pay", "stcpay"]
    ]

    static func cleanAccountDigits(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.replacingOccurrences(of: "[\\s\\-•*#xX·]", with: "", options: .regularExpression)
        let trailingDigits = stripped.replacingOccurrences(of: "^.*?(?=\\d+$)", with: "", options: .regularExpression)
        if !trailingDigits.isEmpty && trailingDigits.allSatisfy(\.isNumber) {
            return trailingDigits
        }
        return stripped.lowercased()
    }

    /// Extracts all distinct candidate digit strings configured in an account's `smsMatch`
    /// (supports single 3-19 digit numbers, full 16-digit card numbers, masked IBANs, or comma/space-separated multiple suffixes like "3876, 4821").
    static func accountMatchCandidates(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var results: [String] = []

        let whole = cleanAccountDigits(trimmed)
        if !whole.isEmpty {
            results.append(whole)
        }

        // Also support comma/slash/semicolon separated entries (e.g. "3876, 4821")
        let explicitParts = trimmed.components(separatedBy: CharacterSet(charactersIn: ",;|/"))
        if explicitParts.count > 1 {
            for part in explicitParts {
                let c = cleanAccountDigits(part)
                if c.count >= 3 && !results.contains(c) {
                    results.append(c)
                }
            }
        } else {
            // If user separated 2 or 3 distinct 3-6 digit suffixes by space (e.g. "3876 4821", not a 4x4 16-digit card number)
            let spaceParts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
            if (2...3).contains(spaceParts.count), spaceParts.allSatisfy({ (3...6).contains($0.filter(\.isNumber).count) }) {
                for part in spaceParts {
                    let c = cleanAccountDigits(part)
                    if c.count >= 3 && !results.contains(c) {
                        results.append(c)
                    }
                }
            }
        }
        return results
    }

    /// Determines if an account's configured `smsMatch` matches the query digits or card number from an SMS.
    /// Handles exact matches, trailing suffix matches (e.g. user entered 16-digit card number and SMS has last 4 digits,
    /// or user entered last 4 digits and SMS has card ending in those digits), masked card prefixes/suffixes,
    /// and multiple comma/space-separated suffixes.
    static func digitsMatch(accountMatch: String, query: String) -> Bool {
        let qClean = cleanAccountDigits(query)
        guard !qClean.isEmpty else { return false }
        let candidates = accountMatchCandidates(accountMatch)
        guard !candidates.isEmpty else { return false }

        for accClean in candidates {
            guard !accClean.isEmpty else { continue }
            if accClean == qClean { return true }
            if min(accClean.count, qClean.count) >= 3 && (accClean.hasSuffix(qClean) || qClean.hasSuffix(accClean)) {
                return true
            }
            if accClean.count >= 4 && qClean.count >= 4 {
                let accLast4 = String(accClean.suffix(4))
                let qLast4 = String(qClean.suffix(4))
                if accLast4 == qLast4 { return true }
            }
        }
        return false
    }

    static func findMatchingAccount(suffix: String, excludingAccountID: UUID? = nil, in context: ModelContext) -> Account? {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return findMatchingAccount(suffix: suffix, excludingAccountID: excludingAccountID, in: accounts)
    }

    static func findMatchingAccount(suffix: String, excludingAccountID: UUID? = nil, in accounts: [Account]) -> Account? {
        let trimmedSuffix = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSuffix.isEmpty else { return nil }

        // If `suffix` is a full or masked IBAN (or any token scoring higher via IBANMatcher), prefer tiered IBAN matching first
        let ibanScored = accounts.compactMap { acc -> (Account, Int)? in
            if let excludingAccountID, acc.id == excludingAccountID { return nil }
            let score = IBANMatcher.matchScore(account: acc, token: trimmedSuffix)
            return score > 0 ? (acc, score) : nil
        }
        if let bestIBAN = ibanScored.max(by: { $0.1 < $1.1 }), bestIBAN.1 >= 80 {
            return bestIBAN.0
        }

        let clean = cleanAccountDigits(trimmedSuffix)
        guard !clean.isEmpty else { return ibanScored.first?.0 }
        let candidates = accounts.filter { acc in
            if let excludingAccountID, acc.id == excludingAccountID { return false }
            return digitsMatch(accountMatch: acc.smsMatch, query: clean)
                || IBANMatcher.matchScore(account: acc, token: trimmedSuffix) > 0
        }
        guard !candidates.isEmpty else { return nil }

        // 1. Exact digit or high IBAN match
        if let best = candidates.max(by: {
            IBANMatcher.matchScore(account: $0, token: trimmedSuffix) < IBANMatcher.matchScore(account: $1, token: trimmedSuffix)
        }), IBANMatcher.matchScore(account: best, token: trimmedSuffix) >= 65 {
            return best
        }
        if let exact = candidates.first(where: { cleanAccountDigits($0.smsMatch) == clean }) {
            return exact
        }
        // 2. Prefer Credit Card accounts when matching card digits
        if let cardAcc = candidates.first(where: { $0.kind == .creditCard }) {
            return cardAcc
        }
        return candidates.first
    }

    enum TransferLegDirection {
        case debit
        case credit
        case unknown
    }

    /// Analyzes an SMS message to determine whether it represents the Debit leg (money leaving the account)
    /// or the Credit leg (money entering the account) of an inter-account transfer.
    static func analyzeTransferLegDirection(in rawText: String, fallbackIsIncome: Bool? = nil) -> TransferLegDirection {
        let lower = normalizeText(rawText).replacingOccurrences(of: "\n", with: " ").lowercased()

        // Explicit outgoing Fawri+ format ("payment ... was credited to IBAN ending ...") is always a DEBIT on the sender's account
        if lower.range(of: "\\bpayment\\b.*\\bwas\\s+credited\\s+to\\s+iban\\s+ending\\b", options: .regularExpression) != nil {
            return .debit
        }

        let debitPatterns = [
            "\\bfawri\\+?\\s+transfer\\s+of\\b(?!.*\\bfrom\\s+(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b).*\\b(?<!credited\\s)to\\b",
            "\\btransfer\\s+of\\b.*\\bto\\b.*\\bfrom\\b",
            "\\btransfer\\s+of\\b.*\\bfrom\\s+(?:your\\s+)?(?:a/c|acct|account|iban)\\b.*\\b(?<!credited\\s)to\\b",
            "\\b(?:debited|has\\s+been\\s+debited|deducted|withdrawn)\\b",
            "\\b(?:outward|outgoing)\\s+(?:fawri\\+?|transfer|remittance|payment)\\b",
            "\\bsent\\s+(?:via\\s+fawri\\+?|to\\s+iban|to\\s+account)\\b",
            "\\btransferred\\s+to\\b",
            "حوالة صادرة", "تحويل صادر", "حوالة فوري\\+? صادرة", "تم خصم", "خصم مبلغ", "تم تحويل مبلغ"
        ]

        let creditPatterns = [
            "\\breceived\\s+(?:a\\s+)?(?:fawri\\+?|transfer|payment|amount)\\b",
            "\\b(?:fawri\\+?|transfer|payment|amount)\\b.*\\breceived\\s+(?:from|in|into|to)\\b",
            "\\breceived\\s+from\\s+(?:iban|a/c|acct|acc|account)\\b",
            "\\bfrom\\s+(?!your\\b)(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b",
            "\\byour\\s+(?:a/c|acct|acc|ac|account|iban)\\b.*\\b(?:has\\s+been\\s+|was\\s+)?credited\\b",
            "\\b(?:a/c|acct|acc|ac|account|iban)\\s*(?:ending\\s*)?[0-9*x•#]+\\s*(?:has\\s+been\\s+|was\\s+)?credited\\b",
            "\\bcredited\\s+(?:to\\s+(?:your\\s+)?(?:[a-z]{3}\\s+)?(?:a/c|acct|acc|ac|account|iban)(?!\\s+ending)|with)\\b",
            "\\bcredit\\s+(?:transaction|txn|alert|advice|amount|of|to)\\b",
            "\\b(?:inward|incoming)\\s+(?:fawri\\+?|transfer|remittance|payment)\\b",
            "\\breceived\\s+in\\s+your\\b",
            "\\bdeposit(?:ed)?\\b",
            "حوالة واردة", "تحويل وارد", "حوالة فوري\\+? واردة", "تم إيداع", "تم ايداع", "تم استلام", "وارد لحسابك", "تمت إضافة"
        ]

        let isDebit = debitPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })
        let isCredit = creditPatterns.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })

        if isDebit && !isCredit { return .debit }
        if isCredit && !isDebit { return .credit }
        if let fallbackIsIncome {
            return fallbackIsIncome ? .credit : .debit
        }
        return .unknown
    }

    /// True when the SMS/text unmistakably describes an outgoing debit, withdrawal, fee, or outgoing Fawri+ transfer
    /// (and does NOT describe receiving money into the user's account).
    static func isExplicitOutgoingDebitSMS(_ rawText: String) -> Bool {
        let lower = normalizeText(rawText).replacingOccurrences(of: "\n", with: " ").lowercased()
        guard !lower.isEmpty else { return false }
        let hasIncomingReceipt = lower.range(of: #"\breceived\s+(?:a\s+|from\b|in\b|into\b)|has\s+been\s+credited\s+to\s+your|\bcredited\s+to\s+(?:your\s+)?(?:[a-z]{3}\s+)?(?:a/c|acct|acc|ac|account|iban)(?!\s+ending)|تم إيداع|تم ايداع|تم استلام|وارد لحسابك"#, options: .regularExpression) != nil
        if hasIncomingReceipt { return false }
        return lower.range(of: #"\b(?:debited\s+from|has\s+been\s+debited|outgoing\s+charges|inc\s+vat|was\s+credited\s+to\s+iban\s+ending|fawri\+?\s+transfer\s+of\b.*\bto\b)\b|تم خصم|خصم مبلغ"#, options: .regularExpression) != nil
    }

    /// True when two SMS messages from the same reference/time represent an outgoing Fawri+/bank transfer
    /// paired with its bank debit/fee alert (e.g. `Outgoing Charges on Fawri+ ... inc VAT` + `Fawri+ transfer ... is completed`),
    /// so they must be merged into ONE withdrawal transaction and never turned into an internal transfer.
    static func isOutgoingFeeOrDebitPair(raw1: String, raw2: String) -> Bool {
        let l1 = normalizeText(raw1).replacingOccurrences(of: "\n", with: " ").lowercased()
        let l2 = normalizeText(raw2).replacingOccurrences(of: "\n", with: " ").lowercased()
        guard !l1.isEmpty, !l2.isEmpty else { return false }
        let feeCue = #"\b(?:outgoing\s+charges|inc\.?\s*vat|bank\s+charges?|transfer\s+fee|service\s+charge|commission)\b|رسوم|عمولة"#
        let hasFeeCue = l1.range(of: feeCue, options: .regularExpression) != nil
            || l2.range(of: feeCue, options: .regularExpression) != nil
        guard hasFeeCue else { return false }
        let bothNotIncoming = analyzeTransferLegDirection(in: raw1) != .credit
            && analyzeTransferLegDirection(in: raw2) != .credit
        return bothNotIncoming && (isExplicitOutgoingDebitSMS(raw1) || isExplicitOutgoingDebitSMS(raw2))
    }

    /// Formats the combined "SMS sender bank" string including both banks from two merged SMS messages (e.g. "BisB · ila").
    static func formatCombinedBanks(debitBank: String?, creditBank: String?) -> String? {
        let b1 = primaryBankName(from: debitBank)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let b2 = primaryBankName(from: creditBank)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean1 = (b1?.isEmpty == false) ? b1 : nil
        let clean2 = (b2?.isEmpty == false) ? b2 : nil
        if let clean1, let clean2 {
            if clean1.caseInsensitiveCompare(clean2) == .orderedSame {
                return clean1
            }
            return "\(clean1) · \(clean2)"
        }
        return clean1 ?? clean2
    }

    /// Extracts the primary (debit/first) bank name when `smsBank` contains both merged banks (e.g. "BisB · ila" -> "BisB").
    static func primaryBankName(from bank: String?) -> String? {
        guard let bank else { return nil }
        let parts = bank.components(separatedBy: " · ")
        let first = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? bank.trimmingCharacters(in: .whitespacesAndNewlines)
        return first.isEmpty ? nil : first
    }

    /// Checks whether a user `Account` matches a given bank name (e.g. "BisB", "ila", "NBB", "BBK", or "BisB · ila").
    static func accountMatchesBank(_ acc: Account, bank: String?) -> Bool {
        guard let primary = primaryBankName(from: bank) else { return false }
        let bLower = primary.lowercased()
        guard !bLower.isEmpty else { return false }
        let aliases: [String] = {
            if let direct = bankAliasTable[bLower] { return direct }
            for (_, list) in bankAliasTable where list.contains(where: { bLower.contains($0) || $0.contains(bLower) }) {
                return list
            }
            return [bLower]
        }()
        let nameLower = acc.name.lowercased()
        let instLower = acc.institution.lowercased()
        let matchLower = acc.smsMatch.lowercased()
        let ibanBank = IBANMatcher.bankName(fromIBAN: acc.iban)?.lowercased() ?? ""
        let combined = "\(nameLower) \(instLower) \(matchLower) \(ibanBank)"
        for alias in aliases {
            if alias.count <= 4 {
                let escaped = NSRegularExpression.escapedPattern(for: alias)
                if combined.range(of: "\\b\(escaped)\\b", options: .regularExpression) != nil || nameLower == alias || instLower == alias {
                    return true
                }
            } else if combined.contains(alias) {
                return true
            }
        }
        return false
    }

    /// Infers the canonical bank name (from `BahrainBankCatalog`) for a given `Account`, if recognizable.
    static func bankName(forAccount acc: Account) -> String? {
        for bank in BahrainBankCatalog.bahrainBanks {
            if accountMatchesBank(acc, bank: bank) {
                return bank
            }
        }
        let inst = acc.institution.trimmingCharacters(in: .whitespacesAndNewlines)
        return inst.isEmpty ? nil : inst
    }

    /// Resolves a user `Account` based on card/account digits, SMS sender bank (`bank`),
    /// saved sender rule, or phone number.
    /// When card/account digits are present, MATCHING DIGITS HAS HIGHEST PRIORITY so credit cards
    /// and specific accounts are correctly identified even if bank name differs or is omitted.
    static func findMatchingAccount(forBank bank: String?, senderOrPhone: String? = nil, digits: String? = nil, rawText: String? = nil, in context: ModelContext) -> Account? {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return findMatchingAccount(forBank: bank, senderOrPhone: senderOrPhone, digits: digits, rawText: rawText, in: accounts)
    }

    static func findMatchingAccount(forBank bank: String?, senderOrPhone: String? = nil, digits: String? = nil, rawText: String? = nil, in accounts: [Account]) -> Account? {
        guard !accounts.isEmpty else { return nil }
        let trimmedBankInput = bank?.trimmingCharacters(in: .whitespacesAndNewlines)
        let senderBank: String? = {
            guard let s = senderOrPhone?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return identifyBank(in: s, sender: s).bank
        }()
        let trimmedBank = (trimmedBankInput?.isEmpty == false) ? trimmedBankInput : senderBank
        let hasBank = (trimmedBank?.isEmpty == false)

        let lowerRaw = (rawText ?? "").lowercased()
        let isDebitCardSMS = lowerRaw.contains("debit card") || lowerRaw.contains("atm ") || lowerRaw.contains("بطاقة الصراف") || lowerRaw.contains("بطاقة الخصم")
        let isCreditCardSMS = !isDebitCardSMS && (
            lowerRaw.contains("credit card") || lowerRaw.contains("visa infinite") || lowerRaw.contains("visa platinum")
            || lowerRaw.contains("visa signature") || lowerRaw.contains("mastercard credit") || lowerRaw.contains("البطاقة الائتمانية")
        )

        // 1. Primary rule: When digits are provided (card number or account suffix from SMS),
        // MATCHING DIGITS (including Full/Masked IBAN) HAS HIGHEST PRIORITY!
        if let digits, !digits.isEmpty {
            let matchingDigitsAccounts = accounts.filter { acc in
                acc.kind != .loan && (digitsMatch(accountMatch: acc.smsMatch, query: digits) || IBANMatcher.matchScore(account: acc, token: digits) > 0)
            }
            if !matchingDigitsAccounts.isEmpty {
                // a. If an account matches BOTH digits and the bank name/institution, that's top priority
                if hasBank, let b = trimmedBank {
                    let both = matchingDigitsAccounts.filter { accountMatchesBank($0, bank: b) }
                    if isDebitCardSMS, let liquid = both.first(where: { $0.kind.isLiquid }) { return liquid }
                    if isCreditCardSMS, let card = both.first(where: { $0.kind == .creditCard }) { return card }
                    if let first = both.first { return first }
                }
                // b. Respect debit vs credit card hint when disambiguating
                if isDebitCardSMS, let liquid = matchingDigitsAccounts.first(where: { $0.kind.isLiquid }) {
                    return liquid
                }
                if let cardMatch = matchingDigitsAccounts.first(where: { $0.kind == .creditCard }) {
                    return cardMatch
                }
                // c. Highest IBAN score or exact digit match
                if let bestIBAN = matchingDigitsAccounts.max(by: {
                    IBANMatcher.matchScore(account: $0, token: digits) < IBANMatcher.matchScore(account: $1, token: digits)
                }), IBANMatcher.matchScore(account: bestIBAN, token: digits) >= 65 {
                    return bestIBAN
                }
                let cleanD = cleanAccountDigits(digits)
                if let exact = matchingDigitsAccounts.first(where: { accountMatchCandidates($0.smsMatch).contains(cleanD) }) {
                    return exact
                }
                return matchingDigitsAccounts.first
            }
        }

        // 2. Bank matching (via detected bank name, bank phone number like Tel 17515151, or SMS sender ID)
        let eligibleAll = accounts.filter { $0.kind != .loan }
        let sortedAccounts = eligibleAll.sorted { ($0.kind.isLiquid ? 0 : 1) < ($1.kind.isLiquid ? 0 : 1) }
        if hasBank, let b = trimmedBank {
            let matchingBankAccounts = sortedAccounts.filter { accountMatchesBank($0, bank: b) }
            if !matchingBankAccounts.isEmpty {
                // Narrow by card/account type when the SMS explicitly specifies Debit card vs Credit card
                let typedCandidates: [Account] = {
                    if isDebitCardSMS {
                        let liquid = matchingBankAccounts.filter { $0.kind.isLiquid }
                        return liquid
                    }
                    if isCreditCardSMS {
                        let cards = matchingBankAccounts.filter { $0.kind == .creditCard }
                        return cards.isEmpty ? matchingBankAccounts : cards
                    }
                    return matchingBankAccounts
                }()

                // If there is exactly ONE eligible account at this bank, match it unambiguously!
                if typedCandidates.count == 1 {
                    return typedCandidates[0]
                }

                // If multiple accounts exist at this bank:
                // - If SMS had card/account digits that didn't match ANY account, NEVER randomly guess!
                if let digits, !digits.isEmpty {
                    let unconfigured = typedCandidates.filter { $0.smsMatch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    // Only pick an unconfigured account if it is the sole unconfigured candidate AND no other liquid candidate competes
                    if typedCandidates.count == 1, let only = unconfigured.first {
                        return only
                    }
                    return nil
                }

                // - If SMS had no digits, only pick if there's a single liquid bank account for this bank
                let liquidOnly = typedCandidates.filter { $0.kind.isLiquid }
                if liquidOnly.count == 1 {
                    return liquidOnly[0]
                }
                return nil
            }
        }

        // 3. Check if sender/phone digits match an account's smsMatch field
        if let senderOrPhone {
            let cleanSender = senderOrPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            let phoneDigits = normalizePhoneDigits(cleanSender)
            if !phoneDigits.isEmpty {
                let phoneMatches = sortedAccounts.filter {
                    let m = normalizePhoneDigits($0.smsMatch)
                    guard !m.isEmpty && (m == phoneDigits || phoneDigits.hasSuffix(m) || m.hasSuffix(phoneDigits)) else { return false }
                    if hasBank, let b = trimmedBank, $0.kind != .creditCard, bankName(forAccount: $0) != nil, !accountMatchesBank($0, bank: b) {
                        return false
                    }
                    return true
                }
                if phoneMatches.count == 1 {
                    return phoneMatches[0]
                }
            }
        }

        return nil
    }

    /// Scans raw SMS text to check if any registered account's `smsMatch` (card/account/IBAN digits, 3–19 digits)
    /// appears in the message as an account/card/IBAN token, while ignoring dates, times, amounts, balances,
    /// helpline numbers, and middle-of-IBAN digits.
    static func findAccountInSMSText(_ text: String, detectedBank: String? = nil, in context: ModelContext) -> Account? {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return findAccountInSMSText(text, detectedBank: detectedBank, in: accounts)
    }

    static func findAccountInSMSText(_ text: String, detectedBank: String? = nil, in accounts: [Account]) -> Account? {
        guard !accounts.isEmpty else { return nil }
        let cleanText = normalizeText(text).replacingOccurrences(of: "\n", with: " ")
        let lowerText = cleanText.lowercased()
        let hasCardKeyword = lowerText.contains("card") || lowerText.contains("بطاق") || lowerText.contains("visa") || lowerText.contains("mastercard")
        let trimmedBank = detectedBank?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasBank = (trimmedBank?.isEmpty == false)

        // Scrub dates, times, monetary amounts/balances, helpline phones, and external counterparty clauses
        // so 3-6 digit account/card suffixes only match actual account/card/IBAN tokens in the SMS.
        var scrubbed = cleanText
        let scrubPatterns = [
            // Dates and times (e.g. 2026/11/06, 22/04/26, 17:46)
            "\\b[0-9]{1,4}[/\\-][0-9]{1,2}(?:[/\\-][0-9]{1,4})?\\b",
            "\\b[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?\\b",
            // Currency + amount / balance
            "(?i)\\b(?:\(allCurrencyPattern))\\s*\\.?\\s*[0-9][0-9,]*(?:\\.[0-9]+)?",
            "(?i)[0-9][0-9,]*(?:\\.[0-9]+)?\\s*(?:\(allCurrencyPattern))\\b",
            "\\b[0-9][0-9,]*\\.[0-9]{2,3}\\b",
            // Helpline / tel / enquiry numbers and transaction references
            "(?i)\\b(?:tel|call|phone|contact|helpline|enquiry|inquiry|from|sender)\\s*[:.\\-]?\\s*(?:\\+?973\\s*|00973\\s*)?[0-9]{4}\\s*[0-9]{4}\\b",
            "(?i)\\b(?:ref(?:erence)?\\.?\\s*(?:no\\.?|number|id|#)?|txn\\s*(?:id|ref|no\\.?)|transaction\\s*(?:id|ref))\\s*[:\\-#=.]?\\s*[A-Z0-9][A-Z0-9\\-]{3,30}\\b"
        ]
        for pat in scrubPatterns {
            scrubbed = scrubbed.replacingOccurrences(of: pat, with: " ", options: .regularExpression)
        }
        // Strip external counterparty IBAN/account so only the user's own account/card token remains primary
        let isOutgoingCreditedToIBAN = lowerText.range(of: "\\bpayment\\b.*\\bwas\\s+credited\\s+to\\s+iban\\s+ending\\b", options: .regularExpression) != nil
        let isIncoming = !isOutgoingCreditedToIBAN && lowerText.range(
            of: "\\breceived\\s+(?:from|a\\s+|in|into|to)|\\bfrom\\s+(?!your\\b)(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b|\\bcredit\\s+transaction|\\b(?:has\\s+been|was)\\s+credited|\\bcredited\\s+(?:to\\s+(?:your|[a-z]{3}\\s+(?:a/c|acct|acc|ac|account))|with)|حوالة واردة|تحويل وارد|تم إيداع|تم ايداع|تم استلام",
            options: .regularExpression
        ) != nil
        if isIncoming {
            scrubbed = scrubbed.replacingOccurrences(
                of: "(?i)(?:received\\s+from|\\bfrom)\\s+(?!your\\b)(?:iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:#.\\-]?\\s*[A-Z0-9*xX•#\\-]+",
                with: " ",
                options: .regularExpression
            )
        } else {
            scrubbed = scrubbed.replacingOccurrences(
                of: "(?i)(?:credited\\s+to|transferred\\s+to|sent\\s+to|\\bto)\\s+(?!your\\b)(?:iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:#.\\-]?\\s*[A-Z0-9*xX•#\\-]+",
                with: " ",
                options: .regularExpression
            )
        }

        var matchedAccounts: [(account: Account, matchLength: Int, matchesBank: Bool)] = []
        let ibanTokensInScrubbed: [String] = {
            guard let regex = try? NSRegularExpression(pattern: #"(?i)\b[A-Z]{2}[0-9*xX•#]{2}[A-Z0-9*xX•#\-]{6,30}\b"#) else { return [] }
            return regex.matches(in: scrubbed, range: NSRange(scrubbed.startIndex..., in: scrubbed))
                .compactMap { Range($0.range, in: scrubbed).map { String(scrubbed[$0]) } }
        }()
        for acc in accounts {
            let bankMatch = hasBank ? accountMatchesBank(acc, bank: trimmedBank) : false
            let accMaskedIBAN = IBANMatcher.cleanMasked(acc.iban)
            let fullAccIBAN = IBANMatcher.cleanFull(acc.iban)
            if !accMaskedIBAN.isEmpty {
                if IBANMatcher.isCompleteIBAN(accMaskedIBAN),
                   fullAccIBAN.count >= 12,
                   IBANMatcher.cleanFull(scrubbed).contains(fullAccIBAN) {
                    matchedAccounts.append((acc, 100, bankMatch))
                    continue
                }
                if let bestTokScore = ibanTokensInScrubbed.map({ IBANMatcher.matchScore(account: acc, token: $0) }).max(),
                   bestTokScore >= 80 {
                    matchedAccounts.append((acc, bestTokScore, bankMatch))
                    continue
                }
            }
            var candidates = accountMatchCandidates(acc.smsMatch)
            if let tail4 = BankNotificationExtractor.suffixDigits(of: acc.iban) {
                if !candidates.contains(tail4) { candidates.append(tail4) }
            }
            guard !candidates.isEmpty else { continue }

            for m in candidates where m.count >= 3 {
                // 1. Full account / card number (8+ digits) appearing verbatim in SMS text
                if m.count >= 8 && cleanText.contains(m) {
                    matchedAccounts.append((acc, m.count, bankMatch))
                    break
                }
                // 2. Check trailing 4 digits if user entered an 8-19 digit card/account/IBAN number
                let queryToken = m.count >= 8 ? String(m.suffix(4)) : m
                let escaped = NSRegularExpression.escapedPattern(for: queryToken)
                // Matches token at the end of a word or masked IBAN/card (e.g. "IBAN 3876", "*4821", "BH69ALSA00219XXXXX0020")
                // Never matches middle digits like "00219" in "BH69ALSA00219XXXXX0020" because of trailing \b
                let tokenPattern = "(?:^|[^0-9])\(escaped)\\b"
                if scrubbed.range(of: tokenPattern, options: .regularExpression) != nil {
                    matchedAccounts.append((acc, queryToken.count, bankMatch))
                    break
                }
            }
        }
        guard !matchedAccounts.isEmpty else { return nil }

        if hasCardKeyword, let cardAcc = matchedAccounts.first(where: { $0.account.kind == .creditCard }) {
            return cardAcc.account
        }
        matchedAccounts.sort {
            if $0.matchesBank != $1.matchesBank { return $0.matchesBank && !$1.matchesBank }
            if $0.matchLength != $1.matchLength { return $0.matchLength > $1.matchLength }
            if ($0.account.kind == .creditCard) != ($1.account.kind == .creditCard) {
                return $0.account.kind == .creditCard
            }
            return false
        }
        return matchedAccounts.first?.account
    }

    static func findMatchingGoal(suffix: String? = nil, accountID: UUID? = nil, in context: ModelContext) -> SavingsGoal? {
        let goals = (try? context.fetch(FetchDescriptor<SavingsGoal>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        if let accountID, let matchByAccount = goals.first(where: { $0.linkedAccountID == accountID }) {
            return matchByAccount
        }
        if let suffix {
            let clean = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                if let matchBySuffix = goals.first(where: { goal in
                    let m = goal.smsMatch.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !m.isEmpty else { return false }
                    return clean.hasSuffix(m) || m.hasSuffix(clean)
                }) {
                    return matchBySuffix
                }
                if let acc = findMatchingAccount(suffix: clean, in: context),
                   let matchByLinkedAcc = goals.first(where: { $0.linkedAccountID == acc.id }) {
                    return matchByLinkedAcc
                }
            }
        }
        return nil
    }

    // MARK: - Field Extractors (Reference, Suffixes, Balance, Date/Time, Amount, Merchant)

    /// Extracts transaction reference numbers such as "ref: BIB103KAK000KZUM", "ref. ALS103KAU005SVOW", "Ref No: 123456", "رقم المرجع: ...".
    static func referenceNumber(in raw: String) -> String? {
        let text = normalizeText(raw)
        let patterns = [
            "(?i)\\b(?:ref(?:erence)?\\.?\\s*(?:no\\.?|number|id|#)?|txn\\s*(?:id|ref|no\\.?)|transaction\\s*(?:id|ref)|auth(?:orization)?\\s*(?:code|id))\\s*[:\\-#=.]\\s*([A-Z0-9][A-Z0-9\\-]{3,30})\\b",
            "(?i)\\b(?:ref(?:erence)?\\.?)\\s+([A-Z0-9][A-Z0-9\\-]{5,30})\\b",
            "(?i)(?:رقم\\s*المرجع|المرجع|رقم\\s*العملية)\\s*[:\\-#=.]?\\s*([A-Za-z0-9\\-]{4,30})\\b"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(m.range(at: 1), in: text) else { continue }
            let candidate = String(text[r]).trimmingCharacters(in: .punctuationCharacters)
            if candidate.count >= 4 {
                return candidate
            }
        }
        return nil
    }

    /// Distinguishes the user's own account/card suffix (`accountSuffix`) from a counterparty/recipient IBAN/account suffix (`recipientSuffix`).
    static func extractSuffixes(in raw: String) -> (accountSuffix: String?, recipientSuffix: String?) {
        let text = normalizeText(raw).replacingOccurrences(of: "\n", with: " ")
        let lower = text.lowercased()

        // Detect whether this message is an INCOMING credit/transfer where "from <IBAN/account>" is the external sender
        // and "to <IBAN/account>" is the user's own receiving account (e.g. "Fawri+ payment BHD5.000 received from IBAN 0001 to IBAN 3876").
        let isOutgoingCreditedToIBAN = lower.range(of: "\\bpayment\\b.*\\bwas\\s+credited\\s+to\\s+iban\\s+ending\\b", options: .regularExpression) != nil
        let isIncomingContext: Bool = {
            if isOutgoingCreditedToIBAN { return false }
            let incomingSignals = [
                "\\breceived\\s+from\\b",
                "\\breceived\\s+(?:a\\s+)?(?:fawri\\+?|transfer|payment|amount)\\b",
                "\\breceived\\s+(?:in|into|to)\\b",
                "\\bfrom\\s+(?!your\\b)(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b",
                "\\bcredit\\s+(?:transaction|txn|alert|advice|amount|of)\\b",
                "\\b(?:has\\s+been|was|is)\\s+credited\\b",
                "\\bcredited\\s+(?:to\\s+(?:your\\s+)?(?:[a-z]{3}\\s+)?(?:a/c|acct|acc|ac|account|iban)(?!\\s+ending)|with)\\b",
                "\\b(?:inward|incoming)\\s+(?:fawri\\+?|transfer|remittance|payment)\\b",
                "حوالة واردة", "تحويل وارد", "حوالة فوري\\+? واردة", "تم إيداع", "تم ايداع", "تم استلام", "وارد لحسابك"
            ]
            return incomingSignals.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })
        }()

        var recipientSuffix: String?
        let counterpartyPatterns: [String] = isIncomingContext
            ? [
                // Incoming transfer: "received from IBAN 0001" or "from account 0001" (when NOT "from your") is the external sender
                "(?i)(?:received\\s+from|\\bfrom)\\s+(?!your\\b)(?:iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b",
                "(?i)(?:sender)\\s+(?:iban|a/c|acct|acc\\.?|account)?\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b",
                "(?i)(?:من)\\s*(?!حسابك)(?:حساب|آيبان|ايبان|الأيبان|الايبان)\\s*(?:ينتهي\\s*بـ?|رقم)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b"
            ]
            : [
                // Outgoing transfer: "credited to IBAN ending 0846", "to IBAN 0846", "beneficiary account 0846" is the external recipient
                "(?i)(?:credited\\s+to|transferred\\s+to|sent\\s+to|\\bto)\\s+(?!your\\b)(?:iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b",
                "(?i)(?:beneficiary|recipient)\\s+(?:iban|a/c|acct|acc\\.?|account)?\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b",
                "(?i)(?<!your\\s)(?<!from\\s)\\biban\\s+ending\\s+(?:with\\s+|in\\s+)?[xX*#•]*([0-9]{3,6})\\b",
                "(?i)(?:إلى|الى|لصالح)\\s*(?!حسابك)(?:حساب|آيبان|ايبان|الأيبان|الايبان)\\s*(?:ينتهي\\s*بـ?|رقم)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b"
            ]

        for pattern in counterpartyPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
                for groupIdx in 1..<m.numberOfRanges {
                    if let r = Range(m.range(at: groupIdx), in: text) {
                        recipientSuffix = String(text[r])
                        break
                    }
                }
                if recipientSuffix != nil { break }
            }
        }

        // Remove external counterparty clause before searching for the user's own account/card suffix
        let textWithoutCounterparty: String = {
            if isIncomingContext {
                return text.replacingOccurrences(
                    of: "(?i)(?:received\\s+from|\\bfrom)\\s+(?!your\\b)(?:iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*?|[xX*#•.]*)?[0-9]{3,6}\\b",
                    with: " ",
                    options: .regularExpression
                )
            } else {
                return text.replacingOccurrences(
                    of: "(?i)(?:credited\\s+to|transferred\\s+to|sent\\s+to|\\bto)\\s+(?!your\\b)(?:iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*?|[xX*#•.]*)?[0-9]{3,6}\\b",
                    with: " ",
                    options: .regularExpression
                )
            }
        }()

        let acctNouns = "(?:credit\\s+card|debit\\s+card|prepaid\\s+card|visa(?:\\s+card)?|mastercard|card|a/c|acct|acc\\.?|account|iban)"
        var accountSuffix: String?
        let sourcePatterns = [
            // Full or masked GCC IBAN (e.g. "BH69ALSA00219XXXXX0020", "from your account BH69ALSA00219XXXXX0020") -> always extracts trailing 4 digits ("0020")
            "(?i)\\b(?:BH|SA|AE|KW|QA|OM)[0-9*xX•#]{2}[A-Z*xX•#]{4}[0-9A-Z*xX•#\\-]*([0-9]{4})\\b",
            "(?i)\\b(?:BH|SA|AE|KW|QA|OM)[0-9*xX•#]{2}[A-Z*xX•#]{4}[0-9*xX•#\\-]*?[xX*#•]+([0-9]{3,6})\\b",
            // "Your credit card ending 1234", "to IBAN 3876", "to account 0846", "using card no: 1234", "in your account 3876"
            "(?i)(?:your|using|to|in|into|on)\\s+(?:your\\s+)?\(acctNouns)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:#=.()\\-]*\\s*(?:[0-9]{2,12}[\\s\\-]*[xX*#•]{1,10}[\\s\\-]*|(?:xx|[xX*#•.])*)+([0-9]{3,19})\\b(?![\\s\\-]*[xX*#•]+[\\s\\-]*[0-9])",
            // "from your credit card ending 1234", "from card 1234", "from your account 00219XXXXX0020"
            "(?i)(?:from)\\s+(?:your\\s+)?\(acctNouns)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:#=.()\\-]*\\s*(?:[0-9]{2,12}[\\s\\-]*[xX*#•]{1,10}[\\s\\-]*|(?:xx|[xX*#•.])*)+([0-9]{3,19})\\b(?![\\s\\-]*[xX*#•]+[\\s\\-]*[0-9])",
            // "credit card ending in 1234", "card ending 1234", "IBAN ending 3876", "account ending 3876"
            "(?i)\(acctNouns)\\s+ending\\s*(?:with|in)?\\s*[:#=.()\\-]*\\s*[xX*#•.]*([0-9]{3,19})\\b",
            // "Card 4532XXXXXXXX1234" or "4532 **** **** 1234" or "Card ..1234" or "Card: 1234" or "IBAN 3876" or "ACCT *7711"
            "(?i)\(acctNouns)\\s*(?:no\\.?|number|#)?\\s*[:#=.()*xX•#\\-]*\\s*(?:[0-9]{2,12}[\\s\\-]*[xX*#•]{1,10}[\\s\\-]*|[xX*#•.]{1,12}[\\s\\-]*)?([0-9]{3,19})\\b(?![\\s\\-]*[xX*#•]+[\\s\\-]*[0-9])",
            // "card: 1234", "card #1234", "card - 1234", "acct *1234", "iban *3876"
            "(?i)\\b(?:credit\\s*card|card|acct|acc|a/c|iban)\\s*[:#=.()*xX•#\\-]\\s*([0-9]{3,19})\\b(?![\\s\\-]*[xX*#•]+[\\s\\-]*[0-9])",
            // Standalone masked card or account token (e.g. "4532XXXXXXXX4821", "4532 **** 4821")
            "\\b[0-9]{4,6}[\\s\\-]*[xX*#•]{2,10}[\\s\\-]*([0-9]{3,6})\\b",
            // Arabic:
            // "بطاقة ائتمانية رقم 1234" / "بطاقتك الائتمانية المنتهية بـ 1234" / "حساب 3876" / "آيبان 3876"
            "(?i)(?:البطاقة|بطاقة|بطاقتك|الحساب|حساب|حسابك|آيبان|ايبان|الأيبان|الايبان)\\s*(?:الائتمانية|ائتمانية|مدى|مسبقة\\s*الدفع)?\\s*(?:رقم|مدى|ائتمانية|ينتهي\\s*بـ?|تنتهي\\s*بـ?|المنتهية\\s*بـ?|المنتهي\\s*بـ?|تنتهي\\s*في|ينتهي\\s*في)?\\s*[:#=.()\\-]*\\s*(?:[0-9]{2,12}[\\s\\-]*[xX*#•]{1,10}[\\s\\-]*|[xX*#•.]*)([0-9]{3,19})\\b"
        ]
        for pattern in sourcePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: textWithoutCounterparty, range: NSRange(textWithoutCounterparty.startIndex..., in: textWithoutCounterparty)),
               let r = Range(m.range(at: 1), in: textWithoutCounterparty) {
                accountSuffix = String(textWithoutCounterparty[r])
                break
            }
        }

        return (accountSuffix, recipientSuffix)
    }

    /// Clearly distinguishes who sent the money (`senderSuffix`) from who received the money (`recipientSuffix`)
    /// across all English and Arabic bank SMS messages.
    /// - For explicit "from <IBAN/account> ... to <IBAN/account>" messages, `senderSuffix` is ALWAYS the `from` party
    ///   and `recipientSuffix` is ALWAYS the `to` party.
    /// - Otherwise falls back cleanly using message direction (`isIncoming`).
    static func extractTransferParties(in raw: String) -> (senderSuffix: String?, recipientSuffix: String?, isIncoming: Bool) {
        let text = normalizeText(raw).replacingOccurrences(of: "\n", with: " ")
        let lower = text.lowercased()

        let isOutgoingCreditedToIBAN = lower.range(of: "\\bpayment\\b.*\\bwas\\s+credited\\s+to\\s+iban\\s+ending\\b", options: .regularExpression) != nil
        let isIncoming: Bool = {
            if isOutgoingCreditedToIBAN { return false }
            let incomingSignals = [
                "\\breceived\\s+from\\b",
                "\\breceived\\s+(?:a\\s+)?(?:fawri\\+?|transfer|payment|amount)\\b",
                "\\breceived\\s+(?:in|into|to)\\b",
                "\\bfrom\\s+(?!your\\b)(?:iban|a/c|acct|acc|ac|account)\\b.*\\bcredited\\s+to\\b",
                "\\bcredit\\s+(?:transaction|txn|alert|advice|amount|of)\\b",
                "\\b(?:has\\s+been|was|is)\\s+credited\\b",
                "\\bcredited\\s+(?:to\\s+(?:your\\s+)?(?:[a-z]{3}\\s+)?(?:a/c|acct|acc|ac|account|iban)(?!\\s+ending)|with)\\b",
                "\\b(?:inward|incoming)\\s+(?:fawri\\+?|transfer|remittance|payment)\\b",
                "حوالة واردة", "تحويل وارد", "حوالة فوري\\+? واردة", "تم إيداع", "تم ايداع", "تم استلام", "وارد لحسابك"
            ]
            return incomingSignals.contains(where: { lower.range(of: $0, options: .regularExpression) != nil })
        }()

        func firstMatch(patterns: [String]) -> String? {
            for pattern in patterns {
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
                    for groupIdx in 1..<m.numberOfRanges {
                        if let r = Range(m.range(at: groupIdx), in: text) {
                            let val = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !val.isEmpty { return val }
                        }
                    }
                }
            }
            return nil
        }

        let explicitFromPatterns = [
            "(?i)(?:received\\s+from|\\bfrom)\\s+(?:your\\s+)?(?:credit\\s+card|debit\\s+card|prepaid\\s+card|visa(?:\\s+card)?|mastercard|card|iban|a/c|acct|acc\\.?|account)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:#=.()\\-]*\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[0-9]{2,12}[\\s\\-]*[xX*#•]{1,10}[\\s\\-]*([0-9]{3,6})|[xX*#•.]*([0-9]{3,6}))\\b",
            "(?i)(?:من)\\s*(?:حسابك|حساب|آيبان|ايبان|الأيبان|الايبان|بطاقة)\\s*(?:رقم|ينتهي\\s*بـ?|المنتهية\\s*بـ?)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b"
        ]
        let explicitToPatterns = [
            "(?i)(?:credited\\s+to|transferred\\s+to|sent\\s+to|\\bto|\\binto)\\s+(?:your\\s+)?(?:iban|a/c|acct|acc\\.?|account|card)\\s*(?:ending(?:\\s+with|\\s+in)?|no\\.?|number|#)?\\s*[:#=.()\\-]*\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[0-9]{2,12}[\\s\\-]*[xX*#•]{1,10}[\\s\\-]*([0-9]{3,6})|[xX*#•.]*([0-9]{3,6}))\\b",
            "(?i)(?:إلى|الى|لصالح)\\s*(?:حسابك|حساب|آيبان|ايبان|الأيبان|الايبان)\\s*(?:رقم|ينتهي\\s*بـ?)?\\s*[:\\-]?\\s*(?:[A-Z]{2}[0-9A-Z*xX•#\\-]*([0-9]{4})|[xX*#•.]*([0-9]{3,6}))\\b"
        ]

        let explicitFrom = firstMatch(patterns: explicitFromPatterns)
        let explicitTo = firstMatch(patterns: explicitToPatterns)
        let suffixes = extractSuffixes(in: raw)

        let senderSuffix = explicitFrom ?? (isIncoming ? suffixes.recipientSuffix : suffixes.accountSuffix)
        let recipientSuffix = explicitTo ?? (isIncoming ? suffixes.accountSuffix : suffixes.recipientSuffix)
        return (senderSuffix, recipientSuffix, isIncoming)
    }

    /// Legacy helper returning the user's card/account suffix (or any suffix if non-transfer).
    static func cardDigits(in raw: String) -> String? {
        let s = extractSuffixes(in: raw)
        return s.accountSuffix
    }

    static func detectRail(in text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("benefitpay") || lower.contains("benefit pay") || lower.contains("بنفت") {
            if lower.contains("fawri+") || lower.contains("فوري+") { return "BenefitPay · Fawri+" }
            if lower.contains("fawri") || lower.contains("فوري") { return "BenefitPay · Fawri" }
            return "BenefitPay"
        }
        if lower.contains("fawri+") || lower.contains("فوري+") { return "Fawri+" }
        if lower.contains("fawri") || lower.contains("فوري") { return "Fawri" }
        if lower.contains("apple pay") || lower.contains("أبل باي") || lower.contains("ابل باي") { return "Apple Pay" }
        if lower.contains("atm ") || lower.contains("cash withdrawal") || lower.contains("سحب صراف") || lower.contains("صراف آلي") {
            return "ATM Withdrawal"
        }
        if lower.contains("mada") || lower.contains("مدى") { return "mada" }
        if lower.contains("knet") || lower.contains("كي نت") { return "KNET" }
        if lower.contains("sadad") || lower.contains("سداد") { return "SADAD" }
        return nil
    }

    private static func buildNote(rail: String?, reference: String?) -> String? {
        var parts: [String] = []
        if let rail, !rail.isEmpty { parts.append(rail) }
        if let reference, !reference.isEmpty { parts.append("Ref: \(reference)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func defaultMerchant(for type: SMSTransactionType, rail: String?, recipientSuffix: String?) -> String {
        switch type {
        case .transferOut:
            if let recipientSuffix { return "IBAN ending \(recipientSuffix)" }
            if let rail { return "\(rail) Transfer Out" }
            return "Outgoing transfer"
        case .transferIn:
            if let rail { return "\(rail) Transfer In" }
            return "Incoming transfer"
        case .internalTransfer:
            if let recipientSuffix { return "Own account ending \(recipientSuffix)" }
            return "Internal transfer"
        case .fee:
            return "Bank Fee"
        case .refund:
            return "Merchant Refund"
        case .income:
            return "Incoming credit"
        case .expense:
            if rail == "ATM Withdrawal" { return "ATM Withdrawal" }
            return "Card purchase"
        case .unknown:
            if let rail { return rail }
            return "Other Transaction"
        }
    }

    /// Extracts available/reported balance in both English and Arabic formats:
    /// "Balance BHD263.195", "Avl Bal BHD 1,234.500", "Available balance: 980.250", "الرصيد المتاح: 120.500 د.ب"
    static func balance(in raw: String) -> Double? {
        balanceWithCurrency(in: raw)?.value
    }

    private static func balanceWithCurrency(in raw: String) -> (value: Double, currency: String?)? {
        let text = normalizeText(raw).replacingOccurrences(of: "\n", with: " ")
        let balLabels = "(?:(?:avl|avail)\\.?\\s*bal(?:ance)?\\.?|available\\s*(?:bal(?:ance)?\\.?)?|a/c\\s*bal(?:ance)?\\.?|current\\s*bal(?:ance)?\\.?|new\\s*bal(?:ance)?\\.?|bal(?:ance)?\\.?|الرصيد\\s*المتاح|الرصيد\\s*الحالي|الرصيد\\s*الفعلي|إجمالي\\s*الرصيد|رصيدك|الرصيد)"
        let specs: [(pattern: String, currencyGroup: Int?, valueGroup: Int)] = [
            // Currency before number: "Balance BHD263.195", "Balance USD 6.25"
            ("(?i)\\b\(balLabels)\\s*(?:is|:|-|=)?\\s*(\(allCurrencyPattern))\\s*\\.?\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", 1, 2),
            // Number before currency: "الرصيد المتاح 1,234.500 د.ب"
            ("(?i)\\b\(balLabels)\\s*(?:is|:|-|=)?\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)\\s*(\(allCurrencyPattern))", 2, 1),
            // Symbol before number: "Balance $6.25"
            ("(?i)\\b\(balLabels)\\s*(?:is|:|-|=)?\\s*(\(currencySymbolPattern))\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", 1, 2),
            // Label with colon/is followed by decimal number without repeated currency: "Avl Bal: 263.195"
            ("(?i)\\b\(balLabels)\\s*(?:is|:|=)\\s*([0-9][0-9,]*\\.[0-9]{2,3})\\b", nil, 1)
        ]
        for spec in specs {
            guard let regex = try? NSRegularExpression(pattern: spec.pattern) else { continue }
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            if let last = matches.last, let valRange = Range(last.range(at: spec.valueGroup), in: text),
               let v = Money.parse(String(text[valRange])) {
                let cur: String? = spec.currencyGroup.flatMap { grp in
                    Range(last.range(at: grp), in: text).map { normaliseCurrency(String(text[$0])) }
                }
                return (v, cur)
            }
        }
        return nil
    }

    /// Extracts transaction date and optional time ("2026/10/27 15:26", "2026-10-27", "24-Oct", etc.).
    private struct ExtractedTimeComponents {
        let hour: Int
        let minute: Int
        let second: Int?
        let formatted: String
        let hasExplicitMeridiem: Bool
    }

    private static func extractTimeComponents(in text: String) -> ExtractedTimeComponents? {
        // 1. 12-hour time with explicit AM/PM or Arabic ص/م (supports 1- or 2-digit hours)
        let pattern12 = "(?i)(?:^|(?<=\\d)[Tt]|[^A-Za-z0-9:])(1[0-2]|0?[1-9]):([0-5][0-9])(?::([0-5][0-9]))?\\s*(am|pm|a\\.m\\.|p\\.m\\.|ص|م|صباحا|صباحاً|مساء|مساءً)(?![A-Za-z0-9\\u0621-\\u064A])"
        if let regex12 = try? NSRegularExpression(pattern: pattern12),
           let m = regex12.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let hrRange = Range(m.range(at: 1), in: text),
           let minRange = Range(m.range(at: 2), in: text),
           let merRange = Range(m.range(at: 4), in: text),
           let rawHour = Int(text[hrRange]),
           let minute = Int(text[minRange]) {
            let sec: Int? = m.range(at: 3).location != NSNotFound
                ? Range(m.range(at: 3), in: text).flatMap { Int(text[$0]) }
                : nil
            let meridiem = String(text[merRange]).lowercased()
            let isPM = meridiem.hasPrefix("p") || meridiem.hasPrefix("م")
            let hour24 = isPM ? (rawHour == 12 ? 12 : rawHour + 12) : (rawHour == 12 ? 0 : rawHour)
            let formatted = sec.map { String(format: "%02d:%02d:%02d", hour24, minute, $0) }
                ?? String(format: "%02d:%02d", hour24, minute)
            return ExtractedTimeComponents(hour: hour24, minute: minute, second: sec, formatted: formatted, hasExplicitMeridiem: true)
        }

        // 2. 24-hour time (supports 1- or 2-digit hours, ISO 'T' prefix, optional seconds)
        let pattern24 = "(?:^|(?<=\\d)[Tt]|[^A-Za-z0-9:])([01]?[0-9]|2[0-3]):([0-5][0-9])(?::([0-5][0-9]))?(?![0-9:])"
        if let regex24 = try? NSRegularExpression(pattern: pattern24),
           let m = regex24.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let hrRange = Range(m.range(at: 1), in: text),
           let minRange = Range(m.range(at: 2), in: text),
           let hour = Int(text[hrRange]),
           let minute = Int(text[minRange]) {
            let sec: Int? = m.range(at: 3).location != NSNotFound
                ? Range(m.range(at: 3), in: text).flatMap { Int(text[$0]) }
                : nil
            let formatted = sec.map { String(format: "%02d:%02d:%02d", hour, minute, $0) }
                ?? String(format: "%02d:%02d", hour, minute)
            return ExtractedTimeComponents(hour: hour, minute: minute, second: sec, formatted: formatted, hasExplicitMeridiem: false)
        }
        return nil
    }

    static func applyTimeString(_ timeString: String?, to baseDate: Date) -> Date? {
        guard let timeString, !timeString.isEmpty else { return nil }
        let parts = timeString.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        let sec = (parts.count >= 3 && (0...59).contains(parts[2])) ? parts[2] : 0
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: sec, of: baseDate)
    }

    static func resolveTransactionDate(parsedDate: Date?, parsedTime: String?, fallbackDate: Date = .now) -> Date {
        let cal = Calendar.current
        if let parsedDate {
            if let parsedTime {
                let comps = cal.dateComponents([.hour, .minute, .second], from: parsedDate)
                let parts = parsedTime.split(separator: ":").compactMap { Int($0) }
                if parts.count >= 2,
                   (comps.hour != parts[0] || comps.minute != parts[1]),
                   let adjusted = applyTimeString(parsedTime, to: parsedDate) {
                    return adjusted
                }
            }
            return parsedDate
        }
        if let timed = applyTimeString(parsedTime, to: fallbackDate) {
            if timed > fallbackDate.addingTimeInterval(6 * 3600),
               let prevDay = cal.date(byAdding: .day, value: -1, to: timed) {
                return prevDay
            }
            return timed
        }
        return fallbackDate
    }

    static func extractDate(in raw: String) -> Date? {
        extractDateAndTime(in: raw).date
    }

    static func extractDateAndTime(in raw: String) -> (date: Date?, time: String?) {
        let text = normalizeText(raw)
        let cal = Calendar.current
        let now = Date.now

        // 0. Full ISO-8601 timestamp with explicit timezone offset / Z (converts accurately to device timezone)
        if let isoRegex = try? NSRegularExpression(pattern: "\\b(20[0-9]{2}-[01][0-9]-[0-3][0-9][Tt][0-2][0-9]:[0-5][0-9]:[0-5][0-9](?:\\.[0-9]+)?(?:[Zz]|[+-][0-2][0-9]:?[0-5][0-9]))\\b"),
           let im = isoRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let ir = Range(im.range(at: 1), in: text) {
            let isoToken = String(text[ir])
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoBasic = ISO8601DateFormatter()
            isoBasic.formatOptions = [.withInternetDateTime]
            if let isoDate = isoFrac.date(from: isoToken) ?? isoBasic.date(from: isoToken) {
                let comps = cal.dateComponents([.hour, .minute, .second], from: isoDate)
                let hhmm = (comps.second ?? 0) != 0
                    ? String(format: "%02d:%02d:%02d", comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0)
                    : String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
                return (isoDate, hhmm)
            }
        }

        // Extract standalone or inline time (supports 24h, 12h AM/PM, Arabic ص/م, 1- or 2-digit hours)
        let timeComps = extractTimeComponents(in: text)
        let extractedTime = timeComps?.formatted

        let regexPatterns: [(String, [String])] = [
            // Date + 24h time (space or T)
            ("\\b(20[0-9]{2}/[01]?[0-9]/[0-3]?[0-9][\\sTt]+[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?)\\b",
             ["yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm", "yyyy/M/d H:mm:ss", "yyyy/M/d H:mm"]),
            ("\\b(20[0-9]{2}-[01]?[0-9]-[0-3]?[0-9][\\sTt]+[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?)\\b",
             ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-M-d H:mm:ss", "yyyy-M-d H:mm"]),
            ("\\b([0-3]?[0-9]/[01]?[0-9]/20[0-9]{2}[\\sTt]+[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?)\\b",
             ["dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "d/M/yyyy H:mm:ss", "d/M/yyyy H:mm"]),
            ("\\b([0-3]?[0-9]-[01]?[0-9]-20[0-9]{2}[\\sTt]+[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?)\\b",
             ["dd-MM-yyyy HH:mm:ss", "dd-MM-yyyy HH:mm", "d-M-yyyy H:mm:ss", "d-M-yyyy H:mm"]),
            ("\\b([0-3]?[0-9]/[01]?[0-9]/[0-9]{2}[\\sTt]+[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?)\\b",
             ["dd/MM/yy HH:mm:ss", "dd/MM/yy HH:mm", "d/M/yy H:mm:ss", "d/M/yy H:mm"]),
            ("\\b([0-3]?[0-9]-[01]?[0-9]-[0-9]{2}[\\sTt]+[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?)\\b",
             ["dd-MM-yy HH:mm:ss", "dd-MM-yy HH:mm", "d-M-yy H:mm:ss", "d-M-yy H:mm"]),
            // Numeric dates with 4-digit or 2-digit year (/, -, .)
            ("\\b(20[0-9]{2}/[01]?[0-9]/[0-3]?[0-9])\\b", ["yyyy/MM/dd", "yyyy/M/d"]),
            ("\\b(20[0-9]{2}-[01]?[0-9]-[0-3]?[0-9])\\b", ["yyyy-MM-dd", "yyyy-M-d"]),
            ("\\b(20[0-9]{2}\\.[01]?[0-9]\\.[0-3]?[0-9])\\b", ["yyyy.MM.dd", "yyyy.M.d"]),
            ("\\b([0-3]?[0-9]/[01]?[0-9]/20[0-9]{2})\\b", ["dd/MM/yyyy", "d/M/yyyy"]),
            ("\\b([0-3]?[0-9]-[01]?[0-9]-20[0-9]{2})\\b", ["dd-MM-yyyy", "d-M-yyyy"]),
            ("\\b([0-3]?[0-9]\\.[01]?[0-9]\\.20[0-9]{2})\\b", ["dd.MM.yyyy", "d.M.yyyy"]),
            ("\\b([0-3]?[0-9]/[01]?[0-9]/[0-9]{2})\\b", ["dd/MM/yy", "d/M/yy"]),
            ("\\b([0-3]?[0-9]-[01]?[0-9]-[0-9]{2})\\b", ["dd-MM-yy", "d-M-yy"]),
            ("\\b([0-3]?[0-9]\\.[01]?[0-9]\\.[0-9]{2})\\b", ["dd.MM.yy", "d.M.yy"]),
            // Named month day-first (with -, /, or space; 4-digit year, 2-digit year, or yearless)
            ("(?i)\\b([0-3]?[0-9][\\s\\-/]+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*(?:[\\s\\-/,]+(?:20)?[0-9]{2})?)\\b",
             ["dd-MMM-yyyy", "d-MMM-yyyy", "dd/MMM/yyyy", "d/MMM/yyyy", "dd MMM yyyy", "d MMM yyyy",
              "dd-MMM-yy", "d-MMM-yy", "dd/MMM/yy", "d/MMM/yy", "dd MMM yy", "d MMM yy",
              "dd-MMM", "d-MMM", "dd/MMM", "d/MMM", "dd MMM", "d MMM"]),
            // Named month first (e.g. "Dec 07, 2026" or "December 7, 2026" or "Dec 07")
            ("(?i)\\b((?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*[\\s\\-/]+[0-3]?[0-9](?:[\\s\\-,]+(?:20)?[0-9]{2})?)\\b",
             ["MMM dd, yyyy", "MMM d, yyyy", "MMM dd yyyy", "MMM d yyyy", "MMM-dd-yyyy", "MMM/dd/yyyy",
              "MMMM dd, yyyy", "MMMM d, yyyy", "MMM dd, yy", "MMM d, yy", "MMM dd yy", "MMM d yy",
              "MMM dd", "MMM d"]),
            // Yearless numeric date (e.g. "on 07/12", "on 24/10", "date: 07-12")
            ("(?i)(?:\\bon|\\bdate(?:d)?|\\bat|بتاريخ|في)\\s+([0-3]?[0-9][/-][01]?[0-9])\\b(?![/-][0-9])",
             ["dd/MM", "d/M", "dd-MM", "d-M"]),
            ("(?<![0-9/\\-.])([0-3]?[0-9]/[01]?[0-9])(?![0-9/\\-.])",
             ["dd/MM", "d/M"])
        ]

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")

        for (pattern, formats) in regexPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(match.range(at: 1), in: text) else { continue }
            let token = String(text[r])
                .replacingOccurrences(of: "[Tt]", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s*,\\s*", with: ", ", options: .regularExpression)
            for fmt in formats {
                df.dateFormat = fmt
                if var parsed = df.date(from: token) {
                    if !fmt.contains("y") {
                        var comps = cal.dateComponents([.month, .day], from: parsed)
                        comps.year = cal.component(.year, from: now)
                        if var resolved = cal.date(from: comps) {
                            if resolved > now.addingTimeInterval(86_400),
                               let prev = cal.date(byAdding: .year, value: -1, to: resolved) {
                                resolved = prev
                            }
                            parsed = resolved
                        }
                    }
                    if let timeComps, (!fmt.contains("H") || timeComps.hasExplicitMeridiem) {
                        parsed = cal.date(
                            bySettingHour: timeComps.hour,
                            minute: timeComps.minute,
                            second: timeComps.second ?? 0,
                            of: parsed
                        ) ?? parsed
                    } else if !fmt.contains("H") {
                        parsed = cal.date(bySettingHour: 12, minute: 0, second: 0, of: parsed) ?? parsed
                    }
                    return (parsed, extractedTime)
                }
            }
        }
        return (nil, extractedTime)
    }

    private static func strippingBalanceClause(from text: String) -> String {
        text.replacingOccurrences(
            of: "(?i)\\b(?:(?:avl|avail)\\.?\\s*bal(?:ance)?\\.?|available\\s*(?:bal(?:ance)?\\.?)?|a/c\\s*bal(?:ance)?\\.?|current\\s*bal(?:ance)?\\.?|new\\s*bal(?:ance)?\\.?|bal(?:ance)?\\.?|الرصيد\\s*المتاح|الرصيد\\s*الحالي|الرصيد\\s*الفعلي|إجمالي\\s*الرصيد|رصيدك|الرصيد)\\s*(?:is|:|-|=)?\\s*(?:\(allCurrencyPattern)|\(currencySymbolPattern))?\\s*\\.?\\s*[0-9][0-9,]*(?:\\.[0-9]+)?\\s*(?:\(allCurrencyPattern))?",
            with: " ",
            options: .regularExpression
        )
    }

    private static func explicitCurrencyAmounts(in target: String) -> [(Double, String)] {
        var labeledMatches: [(Double, String)] = []
        var generalMatches: [(Double, String)] = []

        // 1. Explicit labeled amount: "payment BHD3.000", "Amount: BHD 12.500", "for $7.25", "مبلغ: 12.500 د.ب"
        let labeledSpecs: [(pattern: String, curGroup: Int, numGroup: Int)] = [
            ("(?i)(?:amount|amt|payment|transfer|for|of|with|مبلغ|بمبلغ|مقداره|بقيمة|خصم|إيداع|ايداع|شراء)\\s*(?:is|:|-|=)?\\s*(\(allCurrencyPattern))\\s*\\.?\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", 1, 2),
            ("(?i)(?:amount|amt|payment|transfer|for|of|with|مبلغ|بمبلغ|مقداره|بقيمة|خصم|إيداع|ايداع|شراء)\\s*(?:is|:|-|=)?\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)\\s*(\(allCurrencyPattern))", 2, 1),
            ("(?i)(?:amount|amt|payment|transfer|for|of|with|مبلغ|بمبلغ|مقداره|بقيمة|خصم|إيداع|ايداع|شراء)\\s*(?:is|:|-|=)?\\s*(\(currencySymbolPattern))\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", 1, 2)
        ]
        for spec in labeledSpecs {
            guard let regex = try? NSRegularExpression(pattern: spec.pattern) else { continue }
            for match in regex.matches(in: target, range: NSRange(target.startIndex..., in: target)) {
                if let rCur = Range(match.range(at: spec.curGroup), in: target),
                   let rNum = Range(match.range(at: spec.numGroup), in: target),
                   let val = Money.parse(String(target[rNum])), val > 0 {
                    labeledMatches.append((val, normaliseCurrency(String(target[rCur]))))
                }
            }
        }

        // 2. General currency + number (e.g. "BHD3.000", "BHD 3.000", "$7.25") or number + currency ("3.000 BHD", "3.000 د.ب")
        let generalSpecs: [(pattern: String, curGroup: Int, numGroup: Int)] = [
            ("(?i)(?:^|\\s|:|\\()(\(allCurrencyPattern))\\s*\\.?\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", 1, 2),
            ("(?i)\\b([0-9][0-9,]*(?:\\.[0-9]+)?)\\s*(\(allCurrencyPattern))(?:\\b|\\s|$|\\.|،|,)", 2, 1),
            ("(?i)(?:^|\\s|:|\\(|/)(\(currencySymbolPattern))\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", 1, 2)
        ]
        for spec in generalSpecs {
            guard let regex = try? NSRegularExpression(pattern: spec.pattern) else { continue }
            for match in regex.matches(in: target, range: NSRange(target.startIndex..., in: target)) {
                if let rCur = Range(match.range(at: spec.curGroup), in: target),
                   let rNum = Range(match.range(at: spec.numGroup), in: target),
                   let val = Money.parse(String(target[rNum])), val > 0 {
                    generalMatches.append((val, normaliseCurrency(String(target[rCur]))))
                }
            }
        }

        return labeledMatches + generalMatches
    }

    static func amount(in raw: String, preferredCurrency: String = AppSettings.currency) -> (Double, String?)? {
        let text = normalizeText(raw).replacingOccurrences(of: "\n", with: " ")
        let localCurrency = normaliseCurrency(preferredCurrency)
        let withoutBalance = strippingBalanceClause(from: text)

        let searchTargets = [withoutBalance, text]
        for target in searchTargets {
            let explicit = explicitCurrencyAmounts(in: target)
            if let localMatch = explicit.first(where: { $0.1 == localCurrency }) {
                return (localMatch.0, localMatch.1)
            }
            if let firstMatch = explicit.first {
                return (firstMatch.0, firstMatch.1)
            }
        }

        // 3. Fallback: first decimal number with 2 or 3 decimal places (excluding balance clause)
        if let regex = try? NSRegularExpression(pattern: "\\b([0-9][0-9,]*\\.[0-9]{2,3})\\b"),
           let match = regex.firstMatch(in: withoutBalance, range: NSRange(withoutBalance.startIndex..., in: withoutBalance)),
           let r = Range(match.range(at: 1), in: withoutBalance),
           let v = Money.parse(String(withoutBalance[r])), v > 0 {
            return (v, nil)
        }
        return nil
    }

    static func normaliseCurrency(_ rawCode: String) -> String {
        let cleaned = rawCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .uppercased()
        switch cleaned {
        case "BD", "BHD", "د.ب", "د.ب.", "دينار بحريني": return "BHD"
        case "SR", "SAR", "ر.س", "ر.س.", "ريال سعودي", "ريال": return "SAR"
        case "AED", "DHS", "DH", "د.إ", "د.إ.", "درهم": return "AED"
        case "KD", "KWD", "د.ك", "د.ك.", "دينار كويتي": return "KWD"
        case "QR", "QAR", "ر.ق", "ر.ق.", "ريال قطري": return "QAR"
        case "RO", "OMR", "ر.ع", "ر.ع.", "ريال عماني": return "OMR"
        case "USD", "$", "US$", "دولار", "دولار أمريكي", "دولار امريكي": return "USD"
        case "EUR", "€", "يورو": return "EUR"
        case "GBP", "£", "جنيه إسترليني", "جنيه استرليني": return "GBP"
        case "EGP", "جنيه مصري": return "EGP"
        case "INR", "₹": return "INR"
        case "JPY", "¥": return "JPY"
        case "CA$": return "CAD"
        case "AU$": return "AUD"
        case "NZ$": return "NZD"
        case "HK$": return "HKD"
        case "S$": return "SGD"
        default: return cleaned
        }
    }

    static func extractRecipientOrMerchantKey(in raw: String) -> String? {
        let s = extractSuffixes(in: raw)
        if let recip = s.recipientSuffix { return "iban_\(recip)" }
        if let m = merchant(in: raw, isIncome: false, rail: nil, recipientSuffix: nil) {
            return Finance.merchantKey(m)
        }
        if let m = merchant(in: raw, isIncome: true, rail: nil, recipientSuffix: nil) {
            return Finance.merchantKey(m)
        }
        return s.accountSuffix.map { "acct_\($0)" }
    }

    private static func merchant(in raw: String, isIncome: Bool, rail: String?, recipientSuffix: String?) -> String? {
        let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        // 1. Check structured key:value lines
        let linePrefixes = isIncome
            ? ["من:", "من :", "المحوّل:", "المرسل:", "الجهة:", "from:", "sender:", "by:"]
            : ["لدى:", "لدى :", "المتجر:", "اسم المتجر:", "إلى:", "الى:", "المستفيد:", "الجهة:", "الفاتورة:", "merchant:", "at:", "to:", "towards:", "beneficiary:", "biller:"]

        for line in lines {
            let lowerLine = line.lowercased()
            for prefix in linePrefixes where lowerLine.hasPrefix(prefix) {
                let value = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let cleaned = cleanMerchantCandidate(value), !cleaned.isEmpty {
                    return cleaned
                }
            }
        }

        // 2. Inline marker extraction (single-line SMS)
        let singleLine = lines.joined(separator: " ")
        let markers = isIncome
            ? [" from ", " by ", " من ", " من حساب ", " بواسطة "]
            : [" towards ", " towards: ", " at ", " to ", " @ ", " merchant: ", " at: ", " لدى ", " إلى ", " الى ", " لصالح ", " عبر "]

        let lower = singleLine.lowercased()
        for marker in markers {
            guard let range = lower.range(of: marker) else { continue }
            let offset = lower.distance(from: lower.startIndex, to: range.upperBound)
            let start = singleLine.index(singleLine.startIndex, offsetBy: offset)
            let tail = String(singleLine[start...])
            if let cleaned = cleanMerchantCandidate(tail), !cleaned.isEmpty {
                return cleaned
            }
        }

        if let recipientSuffix {
            return "IBAN ending \(recipientSuffix)"
        }
        return nil
    }

    private static func cleanMerchantCandidate(_ rawTail: String) -> String? {
        var tail = rawTail
        // If the tail is specifically "IBAN ending 0846...", preserve "IBAN ending 0846"
        if let ibanMatch = try? NSRegularExpression(pattern: "(?i)^(iban\\s+ending\\s+(?:with\\s+|in\\s+)?[x*#]*[0-9]{3,6})\\b"),
           let m = ibanMatch.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)),
           let r = Range(m.range(at: 1), in: tail) {
            let s = String(tail[r]).replacingOccurrences(of: "(?i)^iban", with: "IBAN", options: .regularExpression)
            return s
        }

        let stops = [
            ", your balance", " your balance", ", balance", " balance",
            " to iban", " to account", " to a/c", " to acct", " ref.",
            " on ", " dated", ". ", ", ", "، ", " using", " with", " via", " ref", " card",
            " from ", " avl", " available", " bal", " a/c", " acct", " في ", " بتاريخ ", " بطاقة ",
            " الرصيد", " رصيد", " رقم ", " بنجاح", " يوم "
        ]
        for stop in stops {
            if let r = tail.lowercased().range(of: stop) {
                let len = tail.lowercased().distance(from: tail.lowercased().startIndex, to: r.lowerBound)
                tail = String(tail.prefix(len))
            }
        }
        tail = tail.replacingOccurrences(
            of: "(?i)\\s+(?:MANAMA|MUHARRAQ|RIFFA|BAHRAIN|BH|BHR|RIYADH|JEDDAH|DAMMAM|KSA|SAU|DUBAI|ABU DHABI|UAE|ARE|KUWAIT|KWT|DOHA|QAT|MUSCAT|OMN)\\s*$",
            with: "",
            options: .regularExpression
        )
        let cleaned = tail.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let lowerCleaned = cleaned.lowercased()
        let invalidPrefixes = ["your ", "account", "card", "iban", "حسابك", "حساب", "بطاقتك"]
        if cleaned.count >= 2 && cleaned.count <= 42 && !invalidPrefixes.contains(where: { lowerCleaned.hasPrefix($0) }) {
            if cleaned.unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) }) {
                return cleaned
            }
            if cleaned == cleaned.uppercased() && cleaned.range(of: "^[A-Z0-9&\\-]{2,8}$", options: .regularExpression) != nil {
                return cleaned
            }
            return cleaned.capitalized
        }
        return nil
    }
}
