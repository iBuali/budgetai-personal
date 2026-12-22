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

    // MARK: - Product Metadata Detection (URL OpenGraph/JSON-LD/Retail + Optional Gemini)

    private struct WebProductSnapshot {
        let finalURL: URL
        let html: String
        let title: String?
        let imageURL: String?
        let price: Double?
        let currencyCode: String?
        let pageSnippet: String
        let isBotBlocked: Bool
        let slugFallbackTitle: String?
    }

    private static let webSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 15
        return URLSession(configuration: cfg)
    }()

    static func extractProductURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://"),
           !trimmed.contains(where: \.isWhitespace),
           let direct = URL(string: trimmed) {
            return direct
        }
        if lower.hasPrefix("www."),
           !trimmed.contains(where: \.isWhitespace),
           let direct = URL(string: "https://" + trimmed) {
            return direct
        }

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let matches = detector.matches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed))
            for match in matches {
                if let url = match.url,
                   let scheme = url.scheme?.lowercased(),
                   (scheme == "http" || scheme == "https"),
                   let host = url.host, host.contains(".") {
                    return url
                }
            }
        }

        if let regex = try? NSRegularExpression(pattern: #"(?i)\b((?:https?://|www\.)[^\s<>"{}|\\^`\[\]]+|(?:[a-z0-9-]+\.)*(?:amazon\.[a-z.]{2,6}|amzn\.(?:to|eu)|a\.co|aliexpress\.[a-z.]{2,6}|noon\.com|shein\.com|temu\.com|ebay\.[a-z.]{2,6}|apple\.com|ikea\.com)/[^\s<>"{}|\\^`\[\]]*)"#),
           let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r = Range(m.range(at: 1), in: trimmed) {
            var candidate = String(trimmed[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)']\""))
            if !candidate.lowercased().hasPrefix("http://") && !candidate.lowercased().hasPrefix("https://") {
                candidate = "https://" + candidate
            }
            return URL(string: candidate)
        }
        return nil
    }

    static func shareTextHintTitle(from raw: String, extractedURL: URL?) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let extractedURL {
            let abs = extractedURL.absoluteString
            text = text.replacingOccurrences(of: abs, with: "")
            if let host = extractedURL.host {
                let noScheme = abs.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
                text = text.replacingOccurrences(of: noScheme, with: "")
                if noScheme.hasPrefix("www.") {
                    text = text.replacingOccurrences(of: String(noScheme.dropFirst(4)), with: "")
                }
                if text.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(host) == .orderedSame {
                    return nil
                }
            }
        }
        text = text.replacingOccurrences(of: #"(?i)^(?:check this out(?:\s+on\s+\w+)?[:!]?\s*|just found this amazing item on aliexpress[:!]?\s*)"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)^(?:[A-Z]{2,3}|BD|US\s*\$|\$|€|£)\s*[0-9.,]+\s*(?:[0-9]{1,2}%\s*OFF\s*\|\s*)?"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-|:")))
        guard text.count >= 3, !text.lowercased().hasPrefix("http") else { return nil }
        return String(text.prefix(120))
    }

    static func detectProductMetadata(queryOrURL: String, currency: String) async -> DetectedProductInfo? {
        let trimmed = queryOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let extractedURL = extractProductURL(from: trimmed)
        let hintTitle = shareTextHintTitle(from: trimmed, extractedURL: extractedURL)

        var fetchedTitle: String? = nil
        var fetchedImage: String? = nil
        var fetchedPrice: Double? = nil
        var fetchedCurrency: String? = nil
        var pageSnippet = ""
        var isBotBlocked = false
        var sourceNote = "Manual entry"

        // 1. If input contains a URL, fetch HTML/OpenGraph/JSON-LD/Amazon/AliExpress metadata cleanly
        if let url = extractedURL {
            if let snap = await fetchWebProductSnapshot(for: url) {
                fetchedTitle = snap.title ?? hintTitle ?? snap.slugFallbackTitle
                fetchedImage = snap.imageURL
                fetchedCurrency = snap.currencyCode
                isBotBlocked = snap.isBotBlocked
                if let rawPrice = snap.price, rawPrice > 0 {
                    fetchedPrice = convertPriceToTargetCurrency(rawPrice, from: snap.currencyCode, to: currency)
                }
                pageSnippet = snap.pageSnippet
                if fetchedPrice != nil {
                    sourceNote = "Actual price detected from link"
                } else if snap.isBotBlocked {
                    let hostLabel = snap.finalURL.host?.replacingOccurrences(of: "www.", with: "") ?? "website"
                    sourceNote = "\(hostLabel) blocked automated price lookup — link saved"
                } else {
                    sourceNote = "Detected from product link"
                }
            } else {
                fetchedTitle = hintTitle ?? extractTitleFromURLSlug(url)
                sourceNote = "Could not reach product page — link saved"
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
            Fetched page bot-blocked: \(isBotBlocked ? "yes" : "no")
            Fetched page text excerpt:
            \(pageSnippet.isEmpty ? "none" : pageSnippet)
            RULES:
            - Never invent a fake price if no live selling price is present; return null for estimatedPrice if unknown.
            - If Fetched page price is provided, return it (in \(currency)) unless clearly invalid (e.g. shipping fee).
            - If Fetched page price is none but the page text shows a live price (in another currency or \(currency)), convert it accurately into \(currency) and return it in estimatedPrice.
            - Return a short clean product title in cleanName (never return generic site names like Amazon, AliExpress, or Robot Check).
            - Keep fetched page image URL if present; otherwise return null for imageURL.
            """
            if let reply = try? await client.generate(system: nil, turns: [GeminiTurn(isUser: true, text: prompt)], schema: schema, temperature: 0.1),
               let obj = try? GeminiClient.decodeObject(reply) {
                let rawAiName = (obj["cleanName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let aiName = rawAiName.flatMap { isGenericOrBlockedTitle($0) ? nil : $0 }
                let aiPrice = (obj["estimatedPrice"] as? NSNumber)?.doubleValue
                let aiCat = obj["category"] as? String
                let aiImg = (obj["imageURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

                let resolvedName = aiName ?? fetchedTitle
                let resolvedPrice = fetchedPrice ?? ((aiPrice ?? 0) > 0 ? aiPrice : nil)
                let resolvedImage = fetchedImage ?? ((aiImg?.hasPrefix("http") == true) ? aiImg : nil)
                let finalNote: String = {
                    if fetchedPrice != nil { return "Actual price detected from product link" }
                    if resolvedPrice != nil { return "Price detected from link & AI" }
                    if isBotBlocked { return sourceNote }
                    return "Name & category detected by AI"
                }()
                return DetectedProductInfo(
                    name: resolvedName,
                    price: resolvedPrice,
                    imageURL: resolvedImage,
                    categoryRaw: aiCat,
                    sourceNote: finalNote
                )
            }
        }

        if fetchedTitle != nil || fetchedPrice != nil || fetchedImage != nil || extractedURL != nil {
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

    // MARK: - Weekly Cached AI Seasonal Occasions Prediction (non-blocking, silent fallback)

    private struct CachedAISeasonalEvent: Codable {
        let id: String
        let title: String
        let dateISO: String
        let note: String
    }

    private struct CachedAISeasonalPayload: Codable {
        let fetchedAt: Date
        let events: [CachedAISeasonalEvent]
    }

    private static let seasonalCacheKey = "falak.ai.seasonalPredictions.v1"
    private static let seasonalRefreshInterval: TimeInterval = 7 * 86_400

    static func cachedWeeklySeasonalPredictions(now: Date = .now) -> [FinancialProjectionEvent] {
        guard let data = UserDefaults.standard.data(forKey: seasonalCacheKey),
              let payload = try? JSONDecoder().decode(CachedAISeasonalPayload.self, from: data) else {
            return []
        }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return payload.events.compactMap { item in
            guard let date = fmt.date(from: item.dateISO) else { return nil }
            return FinancialProjectionEvent(
                id: item.id,
                title: item.title,
                date: date,
                amount: 0,
                signedImpact: 0,
                kind: .seasonalEid,
                accountOrCategory: "Seasonal Planning",
                explanation: item.note,
                isConfirmed: false
            )
        }
    }

    static func fetchWeeklySeasonalPredictionsIfDue(now: Date = .now) async -> [FinancialProjectionEvent] {
        if let data = UserDefaults.standard.data(forKey: seasonalCacheKey),
           let payload = try? JSONDecoder().decode(CachedAISeasonalPayload.self, from: data),
           now.timeIntervalSince(payload.fetchedAt) < seasonalRefreshInterval {
            return cachedWeeklySeasonalPredictions(now: now)
        }
        guard GeminiAccount.isConfigured, let client = try? GeminiAccount.client() else {
            return cachedWeeklySeasonalPredictions(now: now)
        }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let startStr = fmt.string(from: now)
        let end = Calendar.current.date(byAdding: .day, value: 45, to: now) ?? now.addingTimeInterval(45 * 86_400)
        let endStr = fmt.string(from: end)

        let schema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "events": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "title": ["type": "STRING"],
                            "date": ["type": "STRING"],
                            "note": ["type": "STRING"]
                        ],
                        "required": ["title", "date", "note"]
                    ]
                ]
            ],
            "required": ["events"]
        ]
        let system = """
        You list real upcoming public, cultural, religious, or family spending occasions in Bahrain / GCC between two dates.
        Only return genuine notable occasions (max 4). Use YYYY-MM-DD dates strictly within range. Keep notes short (1 sentence).
        """
        let prompt = "List notable spending occasions or holidays in Bahrain/GCC from \(startStr) to \(endStr)."

        guard let reply = try? await client.generate(system: system, turns: [GeminiTurn(isUser: true, text: prompt)], schema: schema, temperature: 0.2),
              let obj = try? GeminiClient.decodeObject(reply),
              let rawEvents = obj["events"] as? [[String: Any]] else {
            return cachedWeeklySeasonalPredictions(now: now)
        }

        let cachedItems: [CachedAISeasonalEvent] = rawEvents.prefix(4).compactMap { dict in
            guard let title = (dict["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let dateISO = (dict["date"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let note = (dict["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty,
                  let parsed = fmt.date(from: dateISO),
                  parsed >= Calendar.current.startOfDay(for: now),
                  parsed <= end else {
                return nil
            }
            let slug = title.lowercased().replacingOccurrences(of: " ", with: "-")
            return CachedAISeasonalEvent(id: "ai-seasonal-\(slug)-\(dateISO)", title: title, dateISO: dateISO, note: note)
        }

        if let encoded = try? JSONEncoder().encode(CachedAISeasonalPayload(fetchedAt: now, events: cachedItems)) {
            UserDefaults.standard.set(encoded, forKey: seasonalCacheKey)
        }
        return cachedWeeklySeasonalPredictions(now: now)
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
           let url = extractProductURL(from: urlStr),
           let snap = await fetchWebProductSnapshot(for: url) {
            fetchedTitle = snap.title
            if let rawPrice = snap.price, rawPrice > 0 {
                fetchedPrice = convertPriceToTargetCurrency(rawPrice, from: snap.currencyCode, to: currency)
            }
            pageSnippet = snap.pageSnippet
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

    // MARK: - Private Web Fetch & HTML Parsing Helpers

    private static func fetchWebProductSnapshot(for initialURL: URL) async -> WebProductSnapshot? {
        let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1"
        let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"

        guard var snap = await performSingleFetch(url: initialURL, userAgent: mobileUA) else {
            return nil
        }

        let host = snap.finalURL.host?.lowercased() ?? ""
        let isAmazon = host.contains("amazon.") || host.contains("amzn.") || host == "a.co"
        if snap.price == nil || snap.isBotBlocked {
            if isAmazon, let asin = extractAmazonASIN(from: snap.finalURL) {
                var comps = URLComponents()
                comps.scheme = "https"
                comps.host = host.contains("amazon.") ? snap.finalURL.host : "www.amazon.com"
                comps.path = "/dp/\(asin)"
                if let canonicalURL = comps.url,
                   let retry = await performSingleFetch(url: canonicalURL, userAgent: desktopUA),
                   (retry.price != nil || (!retry.isBotBlocked && snap.isBotBlocked)) {
                    snap = retry
                }
            } else if snap.price == nil && !snap.isBotBlocked {
                // Retry once with desktop UA in case site serves JS-only mobile shell vs SSR desktop JSON-LD/meta
                if let desktopRetry = await performSingleFetch(url: snap.finalURL, userAgent: desktopUA),
                   desktopRetry.price != nil || (desktopRetry.title != nil && snap.title == nil) {
                    snap = desktopRetry
                }
            }
        }
        return snap
    }

    private static func performSingleFetch(url: URL, userAgent: String) async -> WebProductSnapshot? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("1", forHTTPHeaderField: "Upgrade-Insecure-Requests")
        request.setValue("document", forHTTPHeaderField: "Sec-Fetch-Dest")
        request.setValue("navigate", forHTTPHeaderField: "Sec-Fetch-Mode")
        request.setValue("none", forHTTPHeaderField: "Sec-Fetch-Site")

        guard let (data, response) = try? await webSession.data(for: request),
              let http = response as? HTTPURLResponse else {
            return nil
        }

        let finalURL = response.url ?? url
        let cappedData = data.prefix(3_000_000)
        let html = String(data: cappedData, encoding: .utf8) ?? String(decoding: cappedData, as: UTF8.self)
        guard !html.isEmpty else { return nil }

        let rawTitle = extractMetaContent(in: html, keys: ["og:title", "twitter:title"])
            ?? extractAliExpressTitle(in: html)
            ?? extractHTMLTitle(in: html)
        let cleanTitle = cleanProductTitle(rawTitle, sourceURL: finalURL)
        let blocked = !(200..<400).contains(http.statusCode) || isBlockedChallengeHTML(html, title: rawTitle)

        var imageURL = extractMetaContent(in: html, keys: ["og:image", "twitter:image"])
            ?? extractAliExpressImage(in: html)
            ?? extractAmazonImage(in: html)
        if let img = imageURL, img.hasPrefix("//") {
            imageURL = "https:" + img
        }

        let extracted = blocked ? nil : extractPriceAndCurrencyFromHTML(in: html, sourceURL: finalURL)
        let snippet = blocked ? "" : String(stripHTMLTags(in: html).prefix(2800))

        return WebProductSnapshot(
            finalURL: finalURL,
            html: html,
            title: cleanTitle,
            imageURL: imageURL,
            price: extracted?.price,
            currencyCode: extracted?.currencyCode,
            pageSnippet: snippet,
            isBotBlocked: blocked,
            slugFallbackTitle: extractTitleFromURLSlug(finalURL)
        )
    }

    static func extractAmazonASIN(from url: URL) -> String? {
        let path = url.path
        let patterns = [
            #"(?i)/(?:dp|gp/product|gp/aw/d|product)/([A-Z0-9]{10})(?:/|\?|$)"#,
            #"(?i)\b([B][0-9A-Z]{9})\b"#
        ]
        for pat in patterns {
            if let hit = extractFirstRegexGroup(in: path, pattern: pat) {
                return hit.uppercased()
            }
        }
        return nil
    }

    static func extractTitleFromURLSlug(_ url: URL) -> String? {
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let best = segments.first(where: { seg in
            let low = seg.lowercased()
            if ["dp", "gp", "product", "item", "p", "en", "ar", "bahrain-en", "uae-en", "saudi-en", "products", "collections"].contains(low) {
                return false
            }
            if seg.range(of: #"^[A-Z0-9]{8,12}$"#, options: .regularExpression) != nil { return false }
            if seg.range(of: #"^[0-9]+(?:\.html)?$"#, options: .regularExpression) != nil { return false }
            return seg.contains("-") || seg.contains("_")
        }) else {
            return nil
        }
        var cleaned = best.replacingOccurrences(of: ".html", with: "")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 4 else { return nil }
        cleaned = cleaned.split(separator: " ").map { w in
            let s = String(w)
            return s.count <= 3 && s.allSatisfy({ $0.isUppercase || $0.isNumber }) ? s : s.capitalized
        }.joined(separator: " ")
        return String(cleaned.prefix(90))
    }

    static func isBlockedChallengeHTML(_ html: String, title: String?) -> Bool {
        let lowHTML = html.prefix(120_000).lowercased()
        let lowTitle = (title ?? "").lowercased()
        if lowTitle.contains("robot check") || lowTitle.contains("just a moment") || lowTitle.contains("access denied") || lowTitle.contains("attention required") {
            return true
        }
        let signatures = [
            "validatecaptcha", "opfcaptcha", "api-services-support@amazon",
            "sorry, we just need to make sure you're not a robot",
            "type the characters you see in this image",
            "__cf_chl_", "cf-browser-verification",
            "_____tmd_____", "x5secdata", "captcha-delivery", "px-captcha"
        ]
        if signatures.contains(where: { lowHTML.contains($0) }) {
            return true
        }
        return false
    }

    static func isGenericOrBlockedTitle(_ raw: String) -> Bool {
        let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low.isEmpty { return true }
        let generic: Set<String> = [
            "amazon", "amazon.com", "amazon.ae", "amazon.sa", "amazon.co.uk",
            "aliexpress", "aliexpress.com", "noon", "noon.com", "shein", "temu", "ebay",
            "robot check", "just a moment...", "just a moment", "access denied", "attention required!",
            "sorry! something went wrong!"
        ]
        return generic.contains(low) || low.contains("robot check") || low.contains("captcha")
    }

    static func cleanProductTitle(_ raw: String?, sourceURL: URL?) -> String? {
        guard var title = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return nil
        }
        // Strip retail boilerplate prefixes/suffixes (Amazon / AliExpress)
        title = title.replacingOccurrences(of: #"(?i)^Amazon\.[a-z.]+\s*:\s*"#, with: "", options: .regularExpression)
        title = title.replacingOccurrences(of: #"(?i)\s*[-|:]\s*(?:Amazon\.[a-z.]+|AliExpress(?:\s+\d+)?|noon|SHEIN|Temu)\s*$"#, with: "", options: .regularExpression)
        title = title.replacingOccurrences(of: #"(?i)^(?:US\s*\$|\$|€|£|BD|BHD|AED|SAR)\s*[0-9.,]+\s*(?:[0-9]{1,2}%\s*OFF\s*\|\s*)?"#, with: "", options: .regularExpression)
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if isGenericOrBlockedTitle(title) { return nil }
        return String(title.prefix(120))
    }

    private static func extractAliExpressTitle(in html: String) -> String? {
        extractFirstRegexGroup(in: html, pattern: #"(?s)"subject"\s*:\s*"([^"\\]{4,200})""#)
    }

    private static func extractAliExpressImage(in html: String) -> String? {
        extractFirstRegexGroup(in: html, pattern: #"(?s)"imagePathList"\s*:\s*\[\s*"(https?:[^"\\]+|//[^"\\]+)""#)
    }

    private static func extractAmazonImage(in html: String) -> String? {
        extractFirstRegexGroup(in: html, pattern: #"(?is)id=["']landingImage["'][^>]+src=["'](https?://[^"']+)["']"#)
            ?? extractFirstRegexGroup(in: html, pattern: #"(?is)"hiRes"\s*:\s*"(https?://[^"]+)""#)
    }

    private static func stripHTMLTags(in html: String) -> String {
        html.replacingOccurrences(of: "(?is)<script[^>]*>.*?</script>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style[^>]*>.*?</style>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedURL(from text: String) -> URL? {
        extractProductURL(from: text)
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

    static func extractPriceFromHTML(in html: String, sourceURL: URL? = nil) -> Double? {
        extractPriceAndCurrencyFromHTML(in: html, sourceURL: sourceURL)?.price
    }

    static func extractPriceAndCurrencyFromHTML(in html: String, sourceURL: URL? = nil) -> (price: Double, currencyCode: String?)? {
        let host = sourceURL?.host?.lowercased() ?? ""
        let isAmazon = host.contains("amazon.") || host.contains("amzn.") || host == "a.co"
        let isAliExpress = host.contains("aliexpress.")

        // 1. Structured JSON-LD Product / Offer blocks (including @graph / hasVariant)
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

        let metaCurrency = normalizeCurrencyCode(
            extractMetaContent(in: html, keys: ["product:price:currency", "og:price:currency"])
        )

        // 2. Amazon buybox & corePrice selectors (before generic OG/JSON scans)
        if isAmazon || html.contains("corePrice") || html.contains("priceToPay") || html.contains("twister-plus-price-data-price") {
            if let hit = extractAmazonPrice(in: html, fallbackCurrency: metaCurrency ?? amazonDefaultCurrency(forHost: host)) {
                return hit
            }
        }

        // 3. AliExpress embedded runParams / SKU activity pricing
        if isAliExpress || html.contains("minActivityAmount") || html.contains("formatedActivityPrice") || html.contains("runParams") {
            if let hit = extractAliExpressPrice(in: html, fallbackCurrency: metaCurrency) {
                return hit
            }
        }

        // 4. OpenGraph / product meta tags
        for key in ["product:price:amount", "product:sale_price:amount", "og:price:amount", "twitter:data1"] {
            if let metaVal = extractMetaContent(in: html, keys: [key]),
               let parsed = parseFormattedPrice(metaVal) {
                return (parsed.price, parsed.currencyCode ?? metaCurrency)
            }
        }

        // 5. Microdata itemprop="price" & itemprop="priceCurrency"
        let itemCurrency = normalizeCurrencyCode(
            extractFirstRegexGroup(in: html, pattern: #"(?is)itemprop=["']priceCurrency["'][^>]*(?:content=["']([^"']+)["']|>([^<]+)<)"#)
        )
        let itempropPatterns = [
            #"(?is)itemprop=["']price["'][^>]*content=["']([0-9][0-9.,]*)["']"#,
            #"(?is)content=["']([0-9][0-9.,]*)["'][^>]*itemprop=["']price["']"#,
            #"(?is)itemprop=["']price["'][^>]*>\s*([^<]{1,28})<"#
        ]
        for pat in itempropPatterns {
            if let raw = extractFirstRegexGroup(in: html, pattern: pat),
               let parsed = parseFormattedPrice(raw) {
                return (parsed.price, parsed.currencyCode ?? itemCurrency ?? metaCurrency)
            }
        }

        // 6. Common retail / Next.js / Noon / Shopify JSON & attribute selectors
        if let retailHit = extractRetailJSONPrice(in: html, fallbackCurrency: metaCurrency) {
            return retailHit
        }

        // 7. Fallback Amazon / AliExpress detection when host wasn't passed
        if !isAmazon, let hit = extractAmazonPrice(in: html, fallbackCurrency: metaCurrency) {
            return hit
        }

        // 8. Fallback scan of JSON "price" fields (skip zero-value shipping prices)
        if let regex = try? NSRegularExpression(pattern: #"(?i)"price"\s*:\s*"?([0-9][0-9,]*(?:\.[0-9]{1,3})?)"?"#) {
            for m in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let r = Range(m.range(at: 1), in: html),
                      let parsed = Money.parse(String(html[r])), parsed > 0 else { continue }
                let startLookback = html.index(r.lowerBound, offsetBy: -120, limitedBy: html.startIndex) ?? html.startIndex
                let snippetBefore = String(html[startLookback..<r.lowerBound]).lowercased()
                if snippetBefore.contains("shipping") || snippetBefore.contains("delivery") { continue }
                let afterEnd = html.index(r.upperBound, offsetBy: 120, limitedBy: html.endIndex) ?? html.endIndex
                let snippetAfter = String(html[r.upperBound..<afterEnd])
                let inlineCur = normalizeCurrencyCode(
                    extractFirstRegexGroup(in: snippetAfter, pattern: #"(?i)"priceCurrency"\s*:\s*"([^"]+)""#)
                        ?? extractFirstRegexGroup(in: snippetBefore, pattern: #"(?i)"priceCurrency"\s*:\s*"([^"]+)""#)
                )
                return (parsed, inlineCur ?? metaCurrency)
            }
        }
        return nil
    }

    private static func amazonDefaultCurrency(forHost host: String) -> String? {
        if host.hasSuffix(".com") { return "USD" }
        if host.hasSuffix(".ae") { return "AED" }
        if host.hasSuffix(".sa") { return "SAR" }
        if host.hasSuffix(".co.uk") { return "GBP" }
        if host.hasSuffix(".de") || host.hasSuffix(".fr") || host.hasSuffix(".it") || host.hasSuffix(".es") { return "EUR" }
        if host.hasSuffix(".ca") { return "CAD" }
        if host.hasSuffix(".com.au") { return "AUD" }
        if host.hasSuffix(".in") { return "INR" }
        if host.hasSuffix(".co.jp") { return "JPY" }
        return nil
    }

    private static func extractAmazonPrice(in html: String, fallbackCurrency: String?) -> (price: Double, currencyCode: String?)? {
        // A. Direct hidden buybox inputs (very reliable on Amazon SSR pages)
        if let hiddenPriceRaw = extractFirstRegexGroup(in: html, pattern: #"(?is)id=["']attach-base-product-price["'][^>]*value=["']([0-9][0-9.,]*)["']"#),
           let parsed = parseFormattedPrice(hiddenPriceRaw) {
            let hiddenCur = normalizeCurrencyCode(
                extractFirstRegexGroup(in: html, pattern: #"(?is)id=["']attach-currency-code["'][^>]*value=["']([^"']+)["']"#)
            )
            return (parsed.price, hiddenCur ?? parsed.currencyCode ?? fallbackCurrency)
        }

        // B. Scoped buybox containers so we never pick unrelated sponsored carousel prices or mismatched symbols
        let containerMarkers = [
            "id=\"corePriceDisplay_desktop_feature_div\"",
            "id=\"corePriceDisplay_mobile_feature_div\"",
            "id=\"corePrice_feature_div\"",
            "id=\"apex_desktop\"",
            "id=\"apex_mobile\"",
            "priceToPay"
        ]
        for marker in containerMarkers {
            if let range = html.range(of: marker) {
                let end = html.index(range.lowerBound, offsetBy: 4000, limitedBy: html.endIndex) ?? html.endIndex
                let block = String(html[range.lowerBound..<end])
                if let offscreen = extractFirstRegexGroup(in: block, pattern: #"(?is)<span[^>]*class=["'][^"']*a-offscreen[^"']*["'][^>]*>\s*([^<]+)\s*</span>"#),
                   let parsed = parseFormattedPrice(offscreen) {
                    return (parsed.price, parsed.currencyCode ?? fallbackCurrency)
                }
                if let whole = extractFirstRegexGroup(in: block, pattern: #"(?is)class=["'][^"']*a-price-whole[^"']*["'][^>]*>\s*([0-9][0-9,]*)"#),
                   let wholeVal = Money.parse(whole.replacingOccurrences(of: ".", with: "")) {
                    let frac = extractFirstRegexGroup(in: block, pattern: #"(?is)class=["'][^"']*a-price-fraction[^"']*["'][^>]*>\s*([0-9]{1,3})"#)
                    let composed = frac.map { "\(Int(wholeVal)).\($0)" } ?? "\(Int(wholeVal))"
                    if let parsedVal = Money.parse(composed), parsedVal > 0 {
                        let sym = extractFirstRegexGroup(in: block, pattern: #"(?is)class=["'][^"']*a-price-symbol[^"']*["'][^>]*>\s*([^<\s]+)"#)
                        return (parsedVal, normalizeCurrencyCode(sym) ?? fallbackCurrency)
                    }
                }
            }
        }

        // C. twister-plus / buyingPrice JSON embedded on Amazon product pages
        if let rawTwister = extractFirstRegexGroup(in: html, pattern: #"(?is)id=["']twister-plus-price-data-price["'][^>]*value=["']([0-9][0-9.,]*)["']"#),
           let parsed = parseFormattedPrice(rawTwister) {
            let unit = normalizeCurrencyCode(
                extractFirstRegexGroup(in: html, pattern: #"(?is)id=["']twister-plus-price-data-price-unit["'][^>]*value=["']([^"']+)["']"#)
            )
            return (parsed.price, unit ?? parsed.currencyCode ?? fallbackCurrency)
        }

        // D. Global fallback of a-price-whole within 400 chars of its own symbol/fraction
        if let wholeRegex = try? NSRegularExpression(pattern: #"(?is)class=["'][^"']*a-price-whole[^"']*["'][^>]*>\s*([0-9][0-9,]*)"#),
           let m = wholeRegex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let r = Range(m.range(at: 1), in: html),
           let wholeVal = Money.parse(String(html[r]).replacingOccurrences(of: ".", with: "")) {
            let startSym = html.index(r.lowerBound, offsetBy: -220, limitedBy: html.startIndex) ?? html.startIndex
            let endFrac = html.index(r.upperBound, offsetBy: 220, limitedBy: html.endIndex) ?? html.endIndex
            let symBlock = String(html[startSym..<r.lowerBound])
            let fracBlock = String(html[r.upperBound..<endFrac])
            let frac = extractFirstRegexGroup(in: fracBlock, pattern: #"(?is)class=["'][^"']*a-price-fraction[^"']*["'][^>]*>\s*([0-9]{1,3})"#)
            let sym = extractFirstRegexGroup(in: symBlock, pattern: #"(?is)class=["'][^"']*a-price-symbol[^"']*["'][^>]*>\s*([^<\s]+)"#)
            let composed = frac.map { "\(Int(wholeVal)).\($0)" } ?? "\(Int(wholeVal))"
            if let parsedVal = Money.parse(composed), parsedVal > 0 {
                return (parsedVal, normalizeCurrencyCode(sym) ?? fallbackCurrency)
            }
        }
        return nil
    }

    private static func extractAliExpressPrice(in html: String, fallbackCurrency: String?) -> (price: Double, currencyCode: String?)? {
        // 1. Structured AliExpress activity / min SKU price objects (handles {"currency":"USD","value":12.99} or {"value":12.99,"currency":"USD"})
        let objectKeys = ["minActivityAmount", "minAmount", "skuActivityAmount", "skuAmount", "salePrice"]
        for key in objectKeys {
            let pat = "(?is)\"\(key)\"\\s*:\\s*\\{([^}]{1,300})\\}"
            if let body = extractFirstRegexGroup(in: html, pattern: pat),
               let valRaw = extractFirstRegexGroup(in: body, pattern: #"(?i)"(?:value|minPrice|amount|formatedAmount)"\s*:\s*"?([0-9][0-9.,]*)"?"#),
               let val = Money.parse(valRaw), val > 0 {
                let cur = normalizeCurrencyCode(
                    extractFirstRegexGroup(in: body, pattern: #"(?i)"(?:currency|currencyCode)"\s*:\s*"([^"]+)""#)
                )
                return (val, cur ?? fallbackCurrency)
            }
        }

        // 2. Formatted AliExpress activity/sale price strings ("BD 4.52", "US $12.99", "SAR 48.50")
        let formattedPatterns = [
            #"(?i)"formatedActivityPrice"\s*:\s*"([^"]+)""#,
            #"(?i)"formattedActivityPrice"\s*:\s*"([^"]+)""#,
            #"(?i)"actMinPrice"\s*:\s*"?([0-9][0-9.,]*)"?"#,
            #"(?i)"formatedPrice"\s*:\s*"([^"]+)""#,
            #"(?i)"formattedPrice"\s*:\s*"([^"]+)""#
        ]
        let runParamsCur = normalizeCurrencyCode(
            extractFirstRegexGroup(in: html, pattern: #"(?i)"(?:tradeCurrency|currencyCode|tradeCurrencyCode)"\s*:\s*"([^"]+)""#)
        )
        for pat in formattedPatterns {
            if let raw = extractFirstRegexGroup(in: html, pattern: pat),
               let parsed = parseFormattedPrice(raw) {
                return (parsed.price, parsed.currencyCode ?? runParamsCur ?? fallbackCurrency)
            }
        }
        return nil
    }

    private static func extractRetailJSONPrice(in html: String, fallbackCurrency: String?) -> (price: Double, currencyCode: String?)? {
        let retailPatterns = [
            #"(?i)"(?:priceAmount|final_price|finalPrice|sellingPrice|offerPrice|currentPrice|sale_price|salePrice)"\s*:\s*"?([0-9][0-9,]*(?:\.[0-9]{1,3})?)"?"#,
            #"(?i)data-price-amount=["']([0-9][0-9,]*(?:\.[0-9]{1,3})?)["']"#
        ]
        for pat in retailPatterns {
            if let regex = try? NSRegularExpression(pattern: pat),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let r = Range(match.range(at: 1), in: html),
               let val = Money.parse(String(html[r])), val > 0 {
                let aroundStart = html.index(r.lowerBound, offsetBy: -120, limitedBy: html.startIndex) ?? html.startIndex
                let aroundEnd = html.index(r.upperBound, offsetBy: 120, limitedBy: html.endIndex) ?? html.endIndex
                let ctx = String(html[aroundStart..<aroundEnd])
                let cur = normalizeCurrencyCode(
                    extractFirstRegexGroup(in: ctx, pattern: #"(?i)"(?:currency|currencyCode|priceCurrency)"\s*:\s*"([^"]+)""#)
                )
                return (val, cur ?? fallbackCurrency)
            }
        }
        return nil
    }

    static func parseFormattedPrice(_ raw: String) -> (price: Double, currencyCode: String?)? {
        let cleaned = decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let currency = normalizeCurrencyCode(cleaned)

        // Extract numeric token, supporting both US ("1,299.99") and European ("1.299,99" / "49,99") formats
        guard let numRaw = extractFirstRegexGroup(in: cleaned, pattern: #"([0-9][0-9.,]*)"#) else {
            return nil
        }
        var numStr = numRaw
        if numStr.contains(",") && numStr.contains(".") {
            if let lastComma = numStr.lastIndex(of: ","), let lastDot = numStr.lastIndex(of: "."), lastComma > lastDot {
                // e.g. 1.299,99 -> 1299.99
                numStr = numStr.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                numStr = numStr.replacingOccurrences(of: ",", with: "")
            }
        } else if numStr.contains(","),
                  numStr.range(of: #",[0-9]{1,2}$"#, options: .regularExpression) != nil {
            // e.g. 49,99 -> 49.99
            numStr = numStr.replacingOccurrences(of: ",", with: ".")
        }
        guard let val = Money.parse(numStr), val > 0 else { return nil }
        return (val, currency)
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
        let codes = ["BHD", "SAR", "AED", "KWD", "QAR", "OMR", "USD", "EUR", "GBP", "CAD", "AUD", "JPY", "INR", "CHF", "SGD", "HKD"]
        if let exact = codes.first(where: { s.range(of: "(?<![A-Z])\($0)(?![A-Z])", options: .regularExpression) != nil }) {
            return exact
        }
        if s.range(of: "(?<![A-Z])(?:CA|C)\\$", options: .regularExpression) != nil { return "CAD" }
        if s.range(of: "(?<![A-Z])(?:AU|A)\\$", options: .regularExpression) != nil { return "AUD" }
        if s.range(of: "(?<![A-Z])S\\$", options: .regularExpression) != nil { return "SGD" }
        if s.range(of: "(?<![A-Z])HK\\$", options: .regularExpression) != nil { return "HKD" }
        if s == "BD" || s.range(of: "(?<![A-Z])BD(?=[0-9\\s.])", options: .regularExpression) != nil { return "BHD" }
        if s == "SR" || s.range(of: "(?<![A-Z])SR(?=[0-9\\s.])", options: .regularExpression) != nil || s.contains("ر.س") { return "SAR" }
        if s.contains("د.ب") { return "BHD" }
        if s.contains("د.إ") { return "AED" }
        if s.contains("د.ك") { return "KWD" }
        if s.contains("ر.ق") { return "QAR" }
        if s.contains("ر.ع") { return "OMR" }
        if s.contains("$") { return "USD" }
        if s.contains("€") { return "EUR" }
        if s.contains("£") { return "GBP" }
        if s.contains("¥") { return "JPY" }
        if s.contains("₹") { return "INR" }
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
            "GBP": 0.79,
            "CAD": 1.39,
            "AUD": 1.54,
            "JPY": 152.0,
            "INR": 84.5,
            "CHF": 0.88,
            "SGD": 1.34,
            "HKD": 7.78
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
                    if notifyOnDrop && AppSettings.wishlistAlerts {
                        let saved = Money.format(drop.oldPrice - drop.newPrice, currency)
                        await Notifier.requestAuthorizationIfNeeded()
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
                    if notifyOnDrop && AppSettings.wishlistAlerts {
                        let diff = Money.format(inc.newPrice - inc.oldPrice, currency)
                        await Notifier.requestAuthorizationIfNeeded()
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
                    if notify && AppSettings.wishlistAlerts {
                        if !requestedAuth {
                            await Notifier.requestAuthorizationIfNeeded()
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
