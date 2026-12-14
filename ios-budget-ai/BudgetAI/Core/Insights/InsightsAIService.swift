import Foundation

struct DetectedProductInfo: Hashable {
    var name: String?
    var price: Double?
    var imageURL: String?
    var categoryRaw: String?
    var sourceNote: String
}

/// Independent AI intelligence layer grounded strictly in deterministic `FinancialProjectionEngine`
/// outputs and real product metadata. Never invents financial figures or mutates user records.
enum InsightsAIService {

    // MARK: - Product Metadata Detection (URL OpenGraph/JSON-LD + Optional Gemini)

    static func detectProductMetadata(queryOrURL: String, currency: String) async -> DetectedProductInfo? {
        let trimmed = queryOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var fetchedTitle: String? = nil
        var fetchedImage: String? = nil
        var fetchedPrice: Double? = nil
        var fetchedCurrency: String? = nil
        var pageSnippet = ""
        var sourceNote = "Manual entry"

        // 1. If input looks like a URL, fetch real OpenGraph / JSON-LD / HTML metadata safely
        if let url = normalizedURL(from: trimmed) {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode),
               let html = String(data: data.prefix(600_000), encoding: .utf8) ?? String(data: data.prefix(600_000), encoding: .isoLatin1) {
                fetchedTitle = extractMetaContent(in: html, keys: ["og:title", "twitter:title"]) ?? extractHTMLTitle(in: html)
                fetchedImage = extractMetaContent(in: html, keys: ["og:image", "twitter:image"])
                if let img = fetchedImage, img.hasPrefix("//") {
                    fetchedImage = "https:" + img
                }
                if let extracted = extractPriceAndCurrencyFromHTML(in: html) {
                    fetchedCurrency = extracted.currencyCode
                    fetchedPrice = convertPriceToTargetCurrency(extracted.price, from: extracted.currencyCode, to: currency)
                }
                pageSnippet = stripHTMLTags(in: html).prefix(2400).description
                sourceNote = fetchedPrice != nil ? "Actual price detected from link" : "Detected from product link"
            }
        }

        // 2. If Gemini is configured, refine clean product name, category, and fallback price from page content
        if GeminiAccount.isConfigured, let client = try? GeminiAccount.client() {
            let categories = SpendCategory.expenseCases.map(\.rawValue)
            let schema: [String: Any] = [
                "type": "OBJECT",
                "properties": [
                    "cleanName": ["type": "STRING", "nullable": true],
                    "estimatedPrice": ["type": "NUMBER", "nullable": true],
                    "category": ["type": "STRING", "enum": categories],
                    "imageURL": ["type": "STRING", "nullable": true]
                ],
                "required": ["category"]
            ]
            let fetchedDesc: String = {
                guard let fetchedPrice else { return "none" }
                if let fc = fetchedCurrency, fc.caseInsensitiveCompare(currency) != .orderedSame {
                    return "\(String(format: "%.3f", fetchedPrice)) \(currency) (converted from \(fc))"
                }
                return "\(String(format: "%.3f", fetchedPrice)) \(currency)"
            }()
            let prompt = """
            Extract clean product details for a personal wishlist in target currency \(currency).
            Input: \(trimmed)
            Fetched page title: \(fetchedTitle ?? "none")
            Fetched page price: \(fetchedDesc)
            Fetched page image: \(fetchedImage ?? "none")
            Fetched page text excerpt:
            \(pageSnippet.isEmpty ? "none" : pageSnippet)
            RULES:
            - Never invent a fake price if no live selling price is present; return null for estimatedPrice if unknown.
            - If Fetched page price is provided, return it (in \(currency)) unless clearly invalid (e.g. shipping fee).
            - If Fetched page price is none but the page text shows a live price (in another currency or \(currency)), convert it accurately into \(currency) and return it in estimatedPrice.
            - Return a short clean product title in cleanName.
            - Keep fetched page image URL if present; otherwise return null for imageURL.
            """
            if let reply = try? await client.generate(system: nil, turns: [GeminiTurn(isUser: true, text: prompt)], schema: schema, temperature: 0.1),
               let obj = try? GeminiClient.decodeObject(reply) {
                let aiName = (obj["cleanName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let aiPrice = (obj["estimatedPrice"] as? NSNumber)?.doubleValue
                let aiCat = obj["category"] as? String
                let aiImg = (obj["imageURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

                let resolvedName = (aiName?.isEmpty == false ? aiName : nil) ?? fetchedTitle
                let resolvedPrice = fetchedPrice ?? ((aiPrice ?? 0) > 0 ? aiPrice : nil)
                let resolvedImage = fetchedImage ?? ((aiImg?.hasPrefix("http") == true) ? aiImg : nil)
                return DetectedProductInfo(
                    name: resolvedName,
                    price: resolvedPrice,
                    imageURL: resolvedImage,
                    categoryRaw: aiCat,
                    sourceNote: fetchedPrice != nil
                        ? "Actual price detected from product link"
                        : (resolvedPrice != nil ? "Price detected from link & AI" : "Name & category detected by AI")
                )
            }
        }

        if fetchedTitle != nil || fetchedPrice != nil || fetchedImage != nil {
            return DetectedProductInfo(
                name: fetchedTitle,
                price: fetchedPrice,
                imageURL: fetchedImage,
                categoryRaw: SpendCategory.shopping.rawValue,
                sourceNote: sourceNote
            )
        }
        return nil
    }

    // MARK: - Grounded AI Forecast Insight

    static func enhanceForecastInsight(projection: FinancialProjectionResult, currency: String) async -> PrimaryForecastInsight? {
        guard projection.hasSufficientData, GeminiAccount.isConfigured, let client = try? GeminiAccount.client() else {
            return nil
        }
        let schema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "title": ["type": "STRING"],
                "what": ["type": "STRING"],
                "why": ["type": "STRING"],
                "when": ["type": "STRING"],
                "action": ["type": "STRING"]
            ],
            "required": ["title", "what", "why", "when", "action"]
        ]
        let topEvents = projection.events.prefix(8).map {
            "- \($0.title) (\($0.kind.title)) on \($0.date.formatted(.dateTime.month(.abbreviated).day())): \(Money.format($0.amount, currency))"
        }.joined(separator: "\n")
        let system = """
        You are FALAK's financial intelligence assistant. Write one concise, actionable forecast insight strictly from the verified engine data provided.
        CRITICAL RULES:
        - NEVER invent numbers, dates, bills, or income that are not in the input.
        - Keep each field to 1 short sentence (title under 50 chars).
        - Clearly distinguish confirmed commitments from estimated pace.
        """
        let prompt = """
        Period: \(projection.period.title)
        Currency: \(currency)
        Starting balance: \(Money.format(projection.startingBalance, currency))
        Projected end balance: \(Money.format(projection.projectedEndBalance, currency))
        Lowest projected balance: \(Money.format(projection.lowestBalance, currency)) on \(projection.lowestBalanceDate.formatted(.dateTime.month(.abbreviated).day()))
        Expected monthly income: \(Money.format(projection.expectedMonthlyIncome, currency))
        Expected monthly expenses: \(Money.format(projection.expectedMonthlyExpenses, currency))
        Monthly commitments (bills + loans): \(Money.format(projection.expectedMonthlyCommitments, currency))
        Shortfall date: \(projection.shortfallDate?.formatted(.dateTime.month(.abbreviated).day()) ?? "None")
        Upcoming events:
        \(topEvents.isEmpty ? "None" : topEvents)
        """
        guard let reply = try? await client.generate(system: system, turns: [GeminiTurn(isUser: true, text: prompt)], schema: schema, temperature: 0.2),
              let obj = try? GeminiClient.decodeObject(reply),
              let title = obj["title"] as? String,
              let what = obj["what"] as? String,
              let why = obj["why"] as? String,
              let when = obj["when"] as? String,
              let action = obj["action"] as? String else {
            return nil
        }
        return PrimaryForecastInsight(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            what: what.trimmingCharacters(in: .whitespacesAndNewlines),
            why: why.trimmingCharacters(in: .whitespacesAndNewlines),
            when: when.trimmingCharacters(in: .whitespacesAndNewlines),
            action: action.trimmingCharacters(in: .whitespacesAndNewlines),
            severity: projection.primaryInsight.severity,
            isAIEnhanced: true
        )
    }

    // MARK: - Grounded AI Recommendations for Simulations & Wishlist

    static func generateBuyNowRecommendation(simulation: BuyNowSimulationResult, currency: String) async -> String? {
        guard GeminiAccount.isConfigured, let client = try? GeminiAccount.client() else { return nil }
        let prompt = """
        Give a concise 2-sentence practical recommendation for this hypothetical purchase in \(currency). Never invent numbers.
        Purchase: \(simulation.input.name.isEmpty ? "Unnamed item" : simulation.input.name) for \(Money.format(simulation.input.amount, currency))
        Overall status: \(simulation.overallStatus.title)
        Safe to Spend: \(Money.format(simulation.safeToSpend.before, currency)) -> \(Money.format(simulation.safeToSpend.after, currency))
        Budget remaining: \(Money.format(simulation.budget.beforeRemaining, currency)) -> \(Money.format(simulation.budget.afterRemaining, currency))
        Bills covered: \(simulation.bills.billsCovered), Loans covered: \(simulation.bills.loansCovered), Cash shortfall: \(simulation.bills.createsCashShortfall)
        Goal delay days: \(simulation.savingGoals.estimatedDelayDays.map(String.init) ?? "none")
        """
        let reply = try? await client.generate(
            system: "You are FALAK, a concise, honest personal finance advisor. Use only the provided verified numbers.",
            turns: [GeminiTurn(isUser: true, text: prompt)],
            schema: nil,
            temperature: 0.25
        )
        let clean = reply?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean?.isEmpty == false) ? clean : nil
    }

    static func generateSavingGoalAdvice(simulation: SavingGoalSimulationResult, currency: String) async -> String? {
        guard GeminiAccount.isConfigured, let client = try? GeminiAccount.client() else { return nil }
        let prompt = """
        Give a concise 2-sentence practical saving plan suggestion in \(currency). Never invent numbers.
        Goal: \(simulation.input.name.isEmpty ? "New Goal" : simulation.input.name), target \(Money.format(simulation.input.targetAmount, currency)), remaining \(Money.format(simulation.remainingAmount, currency))
        Required monthly: \(Money.format(simulation.requiredMonthlyContribution, currency)) over \(String(format: "%.1f", simulation.remainingMonths)) months
        Achievable: \(simulation.isAchievable), Sustainable: \(simulation.isSustainable)
        Safe to Spend: \(Money.format(simulation.safeToSpendBeforeMonthly, currency)) -> \(Money.format(simulation.safeToSpendAfterMonthly, currency))
        Adjustable categories: \(simulation.adjustableCategories.joined(separator: ", "))
        """
        let reply = try? await client.generate(
            system: "You are FALAK, a concise, honest personal finance advisor. Use only the provided verified numbers.",
            turns: [GeminiTurn(isUser: true, text: prompt)],
            schema: nil,
            temperature: 0.25
        )
        let clean = reply?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean?.isEmpty == false) ? clean : nil
    }

    static func checkWishlistItemPrice(_ item: WishlistItem, currency: String) async -> Double? {
        var fetchedPrice: Double? = nil
        var fetchedTitle: String? = nil
        var pageSnippet = ""

        if let urlStr = item.productURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !urlStr.isEmpty,
           let url = normalizedURL(from: urlStr) {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode),
               let html = String(data: data.prefix(600_000), encoding: .utf8) ?? String(data: data.prefix(600_000), encoding: .isoLatin1) {
                fetchedTitle = extractMetaContent(in: html, keys: ["og:title", "twitter:title"]) ?? extractHTMLTitle(in: html)
                if let extracted = extractPriceAndCurrencyFromHTML(in: html) {
                    fetchedPrice = convertPriceToTargetCurrency(extracted.price, from: extracted.currencyCode, to: currency)
                }
                pageSnippet = stripHTMLTags(in: html).prefix(2400).description
            }
        }

        if let fetchedPrice, fetchedPrice > 0 {
            return fetchedPrice
        }

        if GeminiAccount.isConfigured, let client = try? GeminiAccount.client() {
            let schema: [String: Any] = [
                "type": "OBJECT",
                "properties": [
                    "verifiedPrice": ["type": "NUMBER", "nullable": true],
                    "isConfident": ["type": "BOOLEAN"]
                ],
                "required": ["isConfident"]
            ]
            let prompt = """
            Check the current selling price for this tracked wishlist item in currency \(currency).
            Item name: \(item.name)
            Tracked price: \(String(format: "%.3f", item.currentPrice)) \(currency)
            Product URL: \(item.productURL ?? "none")
            Fetched page title: \(fetchedTitle ?? "none")
            Fetched page meta/JSON-LD price: \(fetchedPrice.map { String(format: "%.3f", $0) } ?? "none")
            Fetched page text excerpt:
            \(pageSnippet.isEmpty ? "none" : pageSnippet)

            CRITICAL RULES:
            - Never guess or invent a price drop.
            - If fetched page price or fetched page text clearly shows the live current price, return that numeric price in verifiedPrice and isConfident = true.
            - If no reliable live price is present or uncertain, set verifiedPrice = null and isConfident = false.
            """
            if let reply = try? await client.generate(system: nil, turns: [GeminiTurn(isUser: true, text: prompt)], schema: schema, temperature: 0.05),
               let obj = try? GeminiClient.decodeObject(reply),
               let confident = obj["isConfident"] as? Bool,
               confident,
               let aiPrice = (obj["verifiedPrice"] as? NSNumber)?.doubleValue,
               aiPrice > 0 {
                return aiPrice
            }
        }

        if let fetchedPrice, fetchedPrice > 0 {
            return fetchedPrice
        }
        return nil
    }

    // MARK: - Private HTML Parsing Helpers

    private static func stripHTMLTags(in html: String) -> String {
        html.replacingOccurrences(of: "(?is)<script[^>]*>.*?</script>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style[^>]*>.*?</style>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedURL(from text: String) -> URL? {
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: text)
        }
        if lower.hasPrefix("www.") {
            return URL(string: "https://" + text)
        }
        return nil
    }

    private static func extractMetaContent(in html: String, keys: [String]) -> String? {
        for key in keys {
            let escaped = NSRegularExpression.escapedPattern(for: key)
            let patterns = [
                "(?is)<meta[^>]+(?:property|name)=[\"']\(escaped)[\"'][^>]+content=[\"']([^\"']+)[\"']",
                "(?is)<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+(?:property|name)=[\"']\(escaped)[\"']"
            ]
            for pat in patterns {
                if let regex = try? NSRegularExpression(pattern: pat),
                   let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                   let r = Range(match.range(at: 1), in: html) {
                    let val = decodeHTMLEntities(String(html[r])).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !val.isEmpty { return val }
                }
            }
        }
        return nil
    }

    private static func extractHTMLTitle(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "(?is)<title[^>]*>([^<]+)</title>"),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let val = decodeHTMLEntities(String(html[r])).trimmingCharacters(in: .whitespacesAndNewlines)
        return val.isEmpty ? nil : val
    }

    static func extractPriceFromHTML(in html: String) -> Double? {
        extractPriceAndCurrencyFromHTML(in: html)?.price
    }

    static func extractPriceAndCurrencyFromHTML(in html: String) -> (price: Double, currencyCode: String?)? {
        // 1. Structured JSON-LD Product / Offer blocks
        if let ldPattern = try? NSRegularExpression(pattern: #"(?is)<script[^>]+type=["']application/ld\+json["'][^>]*>(.*?)</script>"#) {
            let matches = ldPattern.matches(in: html, range: NSRange(html.startIndex..., in: html))
            for m in matches {
                guard let r = Range(m.range(at: 1), in: html),
                      let data = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data),
                      let found = findPriceInJSONLD(obj) else {
                    continue
                }
                return found
            }
        }

        // 2. OpenGraph / product meta tags
        let metaCurrency = normalizeCurrencyCode(
            extractMetaContent(in: html, keys: ["product:price:currency", "og:price:currency"])
        )
        for key in ["product:price:amount", "og:price:amount", "twitter:data1"] {
            if let metaVal = extractMetaContent(in: html, keys: [key]) {
                let numericOnly = metaVal.replacingOccurrences(of: #"[^0-9.,]"#, with: "", options: .regularExpression)
                if let parsed = Money.parse(numericOnly), parsed > 0 {
                    let cur = metaCurrency ?? normalizeCurrencyCode(metaVal)
                    return (parsed, cur)
                }
            }
        }

        // 3. Microdata itemprop="price" & itemprop="priceCurrency"
        let itemCurrency = normalizeCurrencyCode(
            extractFirstRegexGroup(in: html, pattern: #"(?is)itemprop=["']priceCurrency["'][^>]*(?:content=["']([^"']+)["']|>([^<]+)<)"#)
        )
        let itempropPatterns = [
            #"(?is)itemprop=["']price["'][^>]*content=["']([0-9][0-9,]*(?:\.[0-9]{1,3})?)["']"#,
            #"(?is)content=["']([0-9][0-9,]*(?:\.[0-9]{1,3})?)["'][^>]*itemprop=["']price["']"#,
            #"(?is)itemprop=["']price["'][^>]*>\s*(?:BHD|BD|SAR|AED|KWD|QAR|OMR|USD|EUR|GBP|[$€£])?\s*([0-9][0-9,]*(?:\.[0-9]{1,3})?)"#
        ]
        for pat in itempropPatterns {
            if let raw = extractFirstRegexGroup(in: html, pattern: pat),
               let parsed = Money.parse(raw), parsed > 0 {
                return (parsed, itemCurrency ?? metaCurrency)
            }
        }

        // 4. Amazon / retail price selectors (priceAmount, a-offscreen / priceToPay, a-price-whole + a-price-fraction)
        if let amazonWhole = extractFirstRegexGroup(in: html, pattern: #"(?is)class=["'][^"']*a-price-whole[^"']*["'][^>]*>\s*([0-9][0-9,]*)"#),
           let wholeVal = Money.parse(amazonWhole.replacingOccurrences(of: ".", with: "")) {
            let frac = extractFirstRegexGroup(in: html, pattern: #"(?is)class=["'][^"']*a-price-fraction[^"']*["'][^>]*>\s*([0-9]{1,3})"#)
            let composed = frac.map { "\(Int(wholeVal)).\($0)" } ?? "\(Int(wholeVal))"
            if let parsed = Money.parse(composed), parsed > 0 {
                let amazonSymbol = extractFirstRegexGroup(in: html, pattern: #"(?is)class=["'][^"']*a-price-symbol[^"']*["'][^>]*>\s*([^<\s]+)"#)
                return (parsed, normalizeCurrencyCode(amazonSymbol) ?? metaCurrency)
            }
        }

        let retailJsonPatterns = [
            #"(?i)"priceAmount"\s*:\s*"?([0-9][0-9,]*(?:\.[0-9]{1,3})?)"?"#,
            #"(?i)"final_price"\s*:\s*"?([0-9][0-9,]*(?:\.[0-9]{1,3})?)"?"#,
            #"(?i)data-price-amount=["']([0-9][0-9,]*(?:\.[0-9]{1,3})?)["']"#
        ]
        for pat in retailJsonPatterns {
            if let raw = extractFirstRegexGroup(in: html, pattern: pat),
               let parsed = Money.parse(raw), parsed > 0 {
                return (parsed, metaCurrency)
            }
        }

        // 5. Fallback scan of JSON "price" fields (skip zero-value shipping prices)
        if let regex = try? NSRegularExpression(pattern: #"(?i)"price"\s*:\s*"?([0-9][0-9,]*(?:\.[0-9]{1,3})?)"?"#) {
            for m in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let r = Range(m.range(at: 1), in: html),
                      let parsed = Money.parse(String(html[r])), parsed > 0 else { continue }
                let afterEnd = html.index(r.upperBound, offsetBy: 120, limitedBy: html.endIndex) ?? html.endIndex
                let snippetAfter = String(html[r.upperBound..<afterEnd])
                let inlineCur = normalizeCurrencyCode(
                    extractFirstRegexGroup(in: snippetAfter, pattern: #"(?i)"priceCurrency"\s*:\s*"([^"]+)""#)
                )
                return (parsed, inlineCur ?? metaCurrency)
            }
        }
        return nil
    }

    private static func extractFirstRegexGroup(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        for idx in 1..<match.numberOfRanges {
            if match.range(at: idx).location != NSNotFound,
               let r = Range(match.range(at: idx), in: text) {
                let s = decodeHTMLEntities(String(text[r])).trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { return s }
            }
        }
        return nil
    }

    private static func findPriceInJSONLD(_ node: Any) -> (price: Double, currencyCode: String?)? {
        if let arr = node as? [Any] {
            for item in arr {
                if let hit = findPriceInJSONLD(item) { return hit }
            }
            return nil
        }
        guard let dict = node as? [String: Any] else { return nil }
        let typeStr = (dict["@type"] as? String)?.lowercased() ?? ""
        if typeStr.contains("shipping") || dict["shippingRate"] != nil && dict["offers"] == nil && typeStr.contains("delivery") {
            return nil
        }
        if let offers = dict["offers"] {
            if let hit = findPriceInJSONLD(offers) { return hit }
        }
        let rawCurrency = normalizeCurrencyCode(dict["priceCurrency"] as? String)
        for key in ["price", "lowPrice"] {
            if let num = (dict[key] as? NSNumber)?.doubleValue, num > 0 {
                return (num, rawCurrency)
            }
            if let str = dict[key] as? String, let parsed = Money.parse(str), parsed > 0 {
                return (parsed, rawCurrency ?? normalizeCurrencyCode(str))
            }
        }
        for (_, val) in dict where !(val is String || val is NSNumber) {
            if let hit = findPriceInJSONLD(val) { return hit }
        }
        return nil
    }

    static func normalizeCurrencyCode(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.isEmpty { return nil }
        let codes = ["BHD", "SAR", "AED", "KWD", "QAR", "OMR", "USD", "EUR", "GBP"]
        if let exact = codes.first(where: { s.contains($0) }) { return exact }
        if s == "BD" || s.contains("BD ") { return "BHD" }
        if s.contains("$") { return "USD" }
        if s.contains("€") { return "EUR" }
        if s.contains("£") { return "GBP" }
        return nil
    }

    static func convertPriceToTargetCurrency(_ amount: Double, from sourceCurrency: String?, to targetCurrency: String) -> Double {
        guard amount > 0 else { return amount }
        let target = normalizeCurrencyCode(targetCurrency) ?? targetCurrency.uppercased()
        guard let src = normalizeCurrencyCode(sourceCurrency), src != target else {
            return amount
        }
        // Units of each currency per 1 USD (GCC pegged rates + major FX anchors)
        let perUSD: [String: Double] = [
            "USD": 1.0,
            "BHD": 0.3769,
            "SAR": 3.75,
            "AED": 3.6725,
            "QAR": 3.64,
            "OMR": 0.3845,
            "KWD": 0.307,
            "EUR": 0.92,
            "GBP": 0.79
        ]
        guard let srcRate = perUSD[src], let dstRate = perUSD[target], srcRate > 0 else {
            return amount
        }
        let converted = (amount / srcRate) * dstRate
        let factor = pow(10.0, Double(Money.digits(target)))
        return (converted * factor).rounded() / factor
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

/// Runs daily AI/URL price checks across tracked Wishlist items, notifies immediately on drops,
/// and surfaces resulting alerts inside Insights & Alerts + Home.
enum WishlistPriceMonitor {
    static let lastCheckKey = "falak.insights.wishlist.lastDailyPriceCheck.v1"
    static let safeToSpendNotifiedKey = "falak.insights.wishlist.safeToSpendNotified.v1"
    @MainActor private static var isChecking = false

    static func lastCheckDate(defaults: UserDefaults = .standard) -> Date? {
        let ts = defaults.double(forKey: lastCheckKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    static func isDailyCheckDue(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        guard let last = lastCheckDate(defaults: defaults) else { return true }
        return !Calendar.current.isDate(last, inSameDayAs: now)
    }

    /// Checks all tracked wishlist prices once per calendar day (or immediately when `force == true`).
    /// Sends notifications for both price drops and price increases, and returns the number of price drops detected.
    @MainActor
    @discardableResult
    static func checkDailyPricesIfNeeded(
        wishlistStore: WishlistStore? = nil,
        currency: String = AppSettings.currency,
        force: Bool = false,
        notifyOnDrop: Bool = true,
        defaults: UserDefaults = .standard,
        now: Date = Date(),
        fetcher: ((WishlistItem, String) async -> Double?)? = nil
    ) async -> Int {
        let store = wishlistStore ?? WishlistStore.shared
        guard !store.items.isEmpty else { return 0 }
        guard !isChecking else { return 0 }
        guard force || isDailyCheckDue(now: now, defaults: defaults) else { return 0 }

        isChecking = true
        defer { isChecking = false }

        defaults.set(now.timeIntervalSince1970, forKey: lastCheckKey)

        let trackedItems = store.items
        var dropCount = 0
        var anyChange = false

        for item in trackedItems {
            let livePrice: Double?
            if let fetcher {
                livePrice = await fetcher(item, currency)
            } else {
                livePrice = await InsightsAIService.checkWishlistItemPrice(item, currency: currency)
            }

            guard let livePrice, livePrice > 0 else { continue }

            if livePrice < item.currentPrice - 0.005 {
                if let drop = store.recordPriceDrop(itemID: item.id, newPrice: livePrice, at: now) {
                    dropCount += 1
                    anyChange = true
                    if notifyOnDrop {
                        let saved = Money.format(drop.oldPrice - drop.newPrice, currency)
                        _ = await Notifier.requestAuthorization()
                        Notifier.post(
                            title: "Price Dropped: \(drop.itemName)",
                            body: "Now \(Money.format(drop.newPrice, currency)) (down \(saved) from \(Money.format(drop.oldPrice, currency))).",
                            id: drop.id
                        )
                    }
                }
            } else if livePrice > item.currentPrice + 0.005 {
                if let inc = store.recordPriceIncrease(itemID: item.id, newPrice: livePrice, at: now) {
                    anyChange = true
                    if notifyOnDrop {
                        let diff = Money.format(inc.newPrice - inc.oldPrice, currency)
                        _ = await Notifier.requestAuthorization()
                        Notifier.post(
                            title: "Price Increased: \(inc.itemName)",
                            body: "Now \(Money.format(inc.newPrice, currency)) (up \(diff) from \(Money.format(inc.oldPrice, currency))).",
                            id: inc.id
                        )
                    }
                }
            }
        }

        if anyChange {
            Ledger.notifyDataChanged()
        }
        return dropCount
    }

    /// Sends a local notification when the user's remaining Safe to Spend covers a tracked wishlist item.
    /// Deduplicates per cycle & price, and automatically re-arms if Safe to Spend drops below the item's price.
    @MainActor
    @discardableResult
    static func checkSafeToSpendNotifications(
        finance: Finance,
        wishlistStore: WishlistStore? = nil,
        currency: String = AppSettings.currency,
        notify: Bool = true,
        defaults: UserDefaults = .standard
    ) async -> Int {
        let store = wishlistStore ?? WishlistStore.shared
        let items = store.items
        var stateMap = (defaults.dictionary(forKey: safeToSpendNotifiedKey) as? [String: String]) ?? [:]
        guard !items.isEmpty else {
            if !stateMap.isEmpty {
                defaults.removeObject(forKey: safeToSpendNotifiedKey)
            }
            return 0
        }

        let remainingSafe = finance.safeToSpend.monthly
        let cycleTag = "\(Int(Cycle.interval(containing: finance.now, startDay: finance.cycleStartDay).start.timeIntervalSince1970))"
        var newlyNotified = 0
        var requestedAuth = false
        let liveIDs = Set(items.map { $0.id.uuidString })
        stateMap = stateMap.filter { liveIDs.contains($0.key) }

        for item in items where item.currentPrice > 0 {
            let key = item.id.uuidString
            if remainingSafe >= item.currentPrice - 0.0005 {
                let sig = "\(cycleTag)|\(Int((item.currentPrice * 1000).rounded()))"
                if stateMap[key] != sig {
                    stateMap[key] = sig
                    newlyNotified += 1
                    if notify {
                        if !requestedAuth {
                            _ = await Notifier.requestAuthorization()
                            requestedAuth = true
                        }
                        Notifier.post(
                            title: "Safe to Spend Covers \(item.name)",
                            body: "You have \(Money.format(remainingSafe, currency)) left in Safe to Spend — enough for \(item.name) (\(Money.format(item.currentPrice, currency))).",
                            id: "wishlist-safe-\(key)-\(cycleTag)-\(Int((item.currentPrice * 1000).rounded()))"
                        )
                    }
                }
            } else {
                stateMap.removeValue(forKey: key)
            }
        }

        defaults.set(stateMap, forKey: safeToSpendNotifiedKey)
        return newlyNotified
    }
}
