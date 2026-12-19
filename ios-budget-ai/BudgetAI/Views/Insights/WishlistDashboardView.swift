import SwiftUI
import SwiftData

// MARK: - Wishlist Intelligence Dashboard (Card 2)

struct WishlistDashboardView: View {
    var onSimulateBuyNow: (Double, String) -> Void

    @Environment(AppState.self) private var appState
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var budgets: [Budget]
    @Query private var goals: [SavingsGoal]
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.cycleStartDay) private var cycleStartDay = 1
    @AppStorage(Keys.timeMachineExcludedAccounts) private var excludedAccountsRaw = ""

    @State private var showAddSheet = false
    @State private var editingItem: WishlistItem? = nil
    @State private var inspectingItem: WishlistItem? = nil
    @State private var checkingPrices = false
    @State private var priceCheckStatus: String? = nil

    private let store = WishlistStore.shared

    var body: some View {
        let _ = cycleStartDay
        let f = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let projection = FinancialProjectionEngine.project(finance: f, period: .threeMonths, currency: currency)
        let tmAccounts: [Account] = {
            let excluded = AppSettings.timeMachineExcludedIDs(from: excludedAccountsRaw)
            if UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts) != nil {
                return accounts.filter { !excluded.contains($0.id) }
            }
            return FinancialProjectionEngine.resolveTimeMachineAccounts(from: accounts)
        }()
        let tmFinance = FinancialProjectionEngine.scopedFinance(
            for: tmAccounts,
            transactions: transactions,
            accounts: accounts,
            budgets: budgets,
            goals: goals,
            bills: bills
        )
        let tmVisaTxs = FinancialProjectionEngine.scopedVisaTransactions(
            for: tmAccounts,
            transactions: transactions,
            accounts: accounts
        )
        let oneMonthProjection = FinancialProjectionEngine.project(
            finance: tmFinance,
            period: .oneMonth,
            currency: currency,
            visaTransactions: tmVisaTxs
        )
        let sortedItems = store.items.sorted { lhs, rhs in
            if lhs.priority.sortRank != rhs.priority.sortRank {
                return lhs.priority.sortRank < rhs.priority.sortRank
            }
            return lhs.updatedAt > rhs.updatedAt
        }

        List {
            if !sortedItems.isEmpty {
                if let status = priceCheckStatus {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.cobalt)
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                    }
                    .card(padding: 12)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                } else if let lastCheck = WishlistPriceMonitor.lastCheckDate() {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.caption2)
                            .foregroundStyle(Theme.positive)
                        Text("AI checks prices daily · Last checked \(lastCheck.formatted(.relative(presentation: .named)))")
                            .font(.caption2)
                            .foregroundStyle(Theme.secondaryInk)
                        Spacer()
                    }
                    .padding(.horizontal, 4)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 2, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                ForEach(sortedItems) { item in
                    let eval = WishlistEvaluator.evaluate(item: item, finance: f, projection: projection, currency: currency)
                    let quickVerdict = oneMonthProjection.hasSufficientData
                        ? FinancialProjectionEngine.evaluateBuyNowQuick(amount: item.currentPrice, projection: oneMonthProjection, currency: currency)
                        : nil
                    Button {
                        inspectingItem = item
                    } label: {
                        wishlistRow(item: item, eval: eval, buyNowVerdict: quickVerdict)
                    }
                    .buttonStyle(PressableStyle())
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                store.delete(id: item.id)
                                appState.show("Removed \(item.name)")
                            }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                .onDelete { offsets in
                    for idx in offsets where sortedItems.indices.contains(idx) {
                        store.delete(id: sortedItems[idx].id)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .canvasBackground()
        .overlay {
            if sortedItems.isEmpty {
                ContentUnavailableView {
                    Label("Your Wishlist is Empty", systemImage: "heart.text.square")
                } description: {
                    Text("Add products or links you want to buy. FALAK tracks prices and tells you when each item fits your budget safely.")
                } actions: {
                    Button("Add Wishlist Item") { showAddSheet = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Wishlist Intelligence")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !sortedItems.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await runManualPriceCheck() }
                    } label: {
                        if checkingPrices {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(checkingPrices)
                    .accessibilityLabel("Check Prices Now")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add", systemImage: "plus") { showAddSheet = true }
            }
        }
        .task {
            await WishlistPriceMonitor.checkDailyPricesIfNeeded(currency: currency)
            await WishlistPriceMonitor.checkSafeToSpendNotifications(finance: f, currency: currency)
        }
        .sheet(isPresented: $showAddSheet) {
            WishlistItemEditorSheet(existing: nil)
        }
        .sheet(item: $editingItem) { item in
            WishlistItemEditorSheet(existing: item)
        }
        .sheet(item: $inspectingItem) { item in
            let latest = store.items.first(where: { $0.id == item.id }) ?? item
            let eval = WishlistEvaluator.evaluate(item: latest, finance: f, projection: projection, currency: currency)
            let quickVerdict = oneMonthProjection.hasSufficientData
                ? FinancialProjectionEngine.evaluateBuyNowQuick(amount: latest.currentPrice, projection: oneMonthProjection, currency: currency)
                : nil
            WishlistItemDetailSheet(
                item: latest,
                evaluation: eval,
                buyNowVerdict: quickVerdict,
                currency: currency,
                onEdit: {
                    inspectingItem = nil
                    editingItem = latest
                }
            )
        }
    }

    private func wishlistRow(item: WishlistItem, eval: WishlistEvaluation, buyNowVerdict: BuyNowQuickVerdict?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                wishlistThumbnail(item: item, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(item.priority.rawValue)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.track, in: Capsule())
                            .foregroundStyle(Theme.secondaryInk)
                    }

                    HStack(spacing: 8) {
                        Text(Money.format(item.currentPrice, currency))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                        if let target = item.targetPrice, target > 0 {
                            Text("Target \(Money.format(target, currency))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(item.hasReachedTargetPrice ? Theme.positive : Theme.secondaryInk)
                        }
                        if item.priceReductionPercent >= 1 {
                            Text("−\(Int(item.priceReductionPercent.rounded()))%")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.positive)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack {
                let badgeTitle = buyNowVerdict?.badgeTitle ?? eval.suitability.rawValue
                let badgeColor = buyNowVerdict?.status.color ?? eval.suitability.status.color
                Text(badgeTitle)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(badgeColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(badgeColor)
                if item.hasReachedTargetPrice {
                    Text("Target Reached")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.positive.opacity(0.14), in: Capsule())
                        .foregroundStyle(Theme.positive)
                }
                if let urlStr = item.productURL, let url = normalizedWishlistURL(urlStr) {
                    Label(url.host ?? "Link", systemImage: "link")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.cobalt)
                        .lineLimit(1)
                }
                Spacer()
            }
        }
        .card(padding: 14)
    }

    @ViewBuilder
    private func wishlistThumbnail(item: WishlistItem, size: CGFloat) -> some View {
        if let urlStr = item.imageURL, let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                if let img = phase.image {
                    img.resizable().scaledToFill()
                } else {
                    CategoryIcon(category: SpendCategory(rawValue: item.categoryRaw) ?? .shopping, size: size)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            CategoryIcon(category: SpendCategory(rawValue: item.categoryRaw) ?? .shopping, size: size)
        }
    }

    @MainActor
    private func runManualPriceCheck() async {
        checkingPrices = true
        defer { checkingPrices = false }
        let startDrops = store.priceDropEvents.count
        let startIncreases = store.priceIncreaseEvents.count
        let drops = await WishlistPriceMonitor.checkDailyPricesIfNeeded(currency: currency, force: true)
        let f = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let safeAlerts = await WishlistPriceMonitor.checkSafeToSpendNotifications(finance: f, currency: currency)
        let newDrops = max(drops, store.priceDropEvents.count - startDrops)
        let newIncreases = max(0, store.priceIncreaseEvents.count - startIncreases)

        if newDrops > 0 || newIncreases > 0 {
            var parts: [String] = []
            if newDrops > 0 { parts.append("\(newDrops) price drop\(newDrops == 1 ? "" : "s")") }
            if newIncreases > 0 { parts.append("\(newIncreases) price increase\(newIncreases == 1 ? "" : "s")") }
            priceCheckStatus = AppSettings.wishlistAlerts
                ? "Detected " + parts.joined(separator: " and ") + " and sent notifications."
                : "Detected " + parts.joined(separator: " and ") + "."
        } else if safeAlerts > 0 {
            priceCheckStatus = "Checked \(store.items.count) item\(store.items.count == 1 ? "" : "s") — Safe to Spend now covers \(safeAlerts) item\(safeAlerts == 1 ? "" : "s")."
        } else {
            priceCheckStatus = "Checked \(store.items.count) item\(store.items.count == 1 ? "" : "s") — prices unchanged."
        }
    }
}

private func normalizedWishlistURL(_ raw: String?) -> URL? {
    guard let raw else { return nil }
    return InsightsAIService.extractProductURL(from: raw)
}

private func looksLikeWishlistURL(_ raw: String) -> Bool {
    normalizedWishlistURL(raw) != nil
}

// MARK: - Add / Edit Wishlist Item Sheet

struct WishlistItemEditorSheet: View {
    let existing: WishlistItem?
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @AppStorage(Keys.currency) private var currency = "BHD"

    @State private var nameOrLink = ""
    @State private var productURL = ""
    @State private var priceText = ""
    @State private var targetPriceText = ""
    @State private var imageURL = ""
    @State private var priority: WishlistPriority = .medium
    @State private var category: SpendCategory = .shopping
    @State private var hasDesiredDate = false
    @State private var desiredDate = Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now
    @State private var detecting = false
    @State private var detectNote: String? = nil
    @State private var lastAutoDetectedInput = ""
    @State private var didAppearSetup = false
    @State private var detectTask: Task<Void, Never>? = nil

    private var canSave: Bool {
        !nameOrLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (Money.parse(priceText) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Product name or paste link", text: $nameOrLink)
                        .onChange(of: nameOrLink) { _, newValue in
                            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if let detectedURL = normalizedWishlistURL(clean) {
                                let abs = detectedURL.absoluteString
                                if productURL != abs {
                                    productURL = abs
                                }
                                if didAppearSetup && abs != lastAutoDetectedInput {
                                    scheduleDetection(for: clean, trackingKey: abs)
                                }
                            }
                        }
                    TextField("Product Link (optional)", text: $productURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: productURL) { _, newValue in
                            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if let detectedURL = normalizedWishlistURL(clean) {
                                let abs = detectedURL.absoluteString
                                if abs != clean {
                                    productURL = abs
                                }
                                if didAppearSetup && abs != lastAutoDetectedInput {
                                    scheduleDetection(for: clean, trackingKey: abs)
                                }
                            }
                        }
                    Button {
                        scheduleDetection(for: nil)
                    } label: {
                        HStack(spacing: 8) {
                            if detecting {
                                ProgressView().scaleEffect(0.8)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(detecting ? "Fetching actual price & details…" : "Detect Actual Price & Image")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .disabled(detecting || (nameOrLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && productURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))

                    if let detectNote {
                        Text(detectNote)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                } header: {
                    Text("Product")
                } footer: {
                    Text("Paste any product URL to automatically fetch its live price and keep the link saved.")
                }

                Section("Pricing") {
                    HStack {
                        Text("Current Price (\(Money.symbol(currency)))")
                        Spacer()
                        TextField("0.000", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 120)
                    }
                    HStack {
                        Text("Target Price (optional)")
                        Spacer()
                        TextField("Optional", text: $targetPriceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 120)
                    }
                }

                Section("Preferences") {
                    Picker("Priority", selection: $priority) {
                        ForEach(WishlistPriority.allCases) { p in Text(p.rawValue).tag(p) }
                    }
                    Picker("Category", selection: $category) {
                        ForEach(SpendCategory.expenseCases) { cat in Text(cat.title).tag(cat) }
                    }
                    Toggle("Desired purchase date", isOn: $hasDesiredDate)
                    if hasDesiredDate {
                        DatePicker("Date", selection: $desiredDate, displayedComponents: .date)
                    }
                }

                if let existing {
                    Section {
                        Button("Remove from Wishlist", role: .destructive) {
                            WishlistStore.shared.delete(id: existing.id)
                            appState.show("Removed \(existing.name)")
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle(existing == nil ? "Add Wishlist Item" : "Edit Wishlist Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveItem() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                defer { didAppearSetup = true }
                guard let existing else { return }
                nameOrLink = existing.name
                productURL = existing.productURL ?? ""
                lastAutoDetectedInput = existing.productURL ?? ""
                priceText = Money.number(existing.currentPrice, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
                if let tp = existing.targetPrice, tp > 0 {
                    targetPriceText = Money.number(tp, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
                }
                imageURL = existing.imageURL ?? ""
                priority = existing.priority
                category = SpendCategory(rawValue: existing.categoryRaw) ?? .shopping
                if let dd = existing.desiredDate {
                    hasDesiredDate = true
                    desiredDate = dd
                }
            }
        }
    }

    private func scheduleDetection(for explicitInput: String?, trackingKey: String? = nil) {
        if let trackingKey {
            lastAutoDetectedInput = trackingKey
        }
        detectTask?.cancel()
        detectTask = Task {
            await runDetection(explicitInput: explicitInput)
        }
    }

    private func runDetection(explicitInput: String? = nil) async {
        let trimmedURL = productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = nameOrLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = explicitInput
            ?? (looksLikeWishlistURL(trimmedURL) ? trimmedURL : trimmedName)
        guard !input.isEmpty else { return }
        if let normalized = normalizedWishlistURL(input)?.absoluteString {
            productURL = normalized
            lastAutoDetectedInput = normalized
        }
        detecting = true
        let info = await InsightsAIService.detectProductMetadata(queryOrURL: input, currency: currency)
        if Task.isCancelled { return }
        detecting = false
        guard let info else {
            detectNote = "Could not detect price automatically — please enter it manually."
            return
        }
        if let n = info.name, !n.isEmpty, trimmedName.isEmpty || looksLikeWishlistURL(trimmedName) || explicitInput == nil {
            nameOrLink = n
        }
        if let p = info.price, p > 0 {
            priceText = Money.number(p, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
        }
        if let img = info.imageURL, !img.isEmpty { imageURL = img }
        if let catRaw = info.categoryRaw, let c = SpendCategory(rawValue: catRaw) { category = c }
        detectNote = info.price == nil ? "\(info.sourceNote) · Enter price manually." : info.sourceNote
    }

    private func saveItem() {
        guard let price = Money.parse(priceText), price > 0 else { return }
        let target = Money.parse(targetPriceText).flatMap { $0 > 0 ? $0 : nil }
        let cleanNameRaw = nameOrLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURLStr = productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedURLObj = normalizedWishlistURL(cleanURLStr) ?? normalizedWishlistURL(cleanNameRaw)
        let cleanName: String = {
            if let inNameURL = normalizedWishlistURL(cleanNameRaw) {
                return InsightsAIService.shareTextHintTitle(from: cleanNameRaw, extractedURL: inNameURL)
                    ?? InsightsAIService.extractTitleFromURLSlug(inNameURL)
                    ?? inNameURL.host?.replacingOccurrences(of: "www.", with: "")
                    ?? cleanNameRaw
            }
            return cleanNameRaw
        }()
        let finalURL: String? = {
            if let resolvedURLObj { return resolvedURLObj.absoluteString }
            if !cleanURLStr.isEmpty { return cleanURLStr }
            return nil
        }()
        if var item = existing {
            item.name = cleanName
            item.productURL = finalURL
            item.currentPrice = price
            item.targetPrice = target
            item.imageURL = imageURL.isEmpty ? item.imageURL : imageURL
            item.priority = priority
            item.categoryRaw = category.rawValue
            item.desiredDate = hasDesiredDate ? desiredDate : nil
            WishlistStore.shared.update(item)
            appState.show("Updated \(cleanName)")
        } else {
            let item = WishlistItem(
                name: cleanName,
                productURL: finalURL,
                currentPrice: price,
                originalPrice: price,
                targetPrice: target,
                imageURL: imageURL.isEmpty ? nil : imageURL,
                priority: priority,
                desiredDate: hasDesiredDate ? desiredDate : nil,
                categoryRaw: category.rawValue
            )
            WishlistStore.shared.add(item)
            appState.show("Added \(cleanName) to Wishlist")
        }
        let ctx = DataStore.shared.mainContext
        let cur = currency
        Task { @MainActor in
            let txs = (try? ctx.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
            let accs = (try? ctx.fetch(FetchDescriptor<Account>())) ?? []
            let buds = (try? ctx.fetch(FetchDescriptor<Budget>())) ?? []
            let gls = (try? ctx.fetch(FetchDescriptor<SavingsGoal>())) ?? []
            let bls = (try? ctx.fetch(FetchDescriptor<Bill>())) ?? []
            let f = Finance(transactions: txs, accounts: accs, budgets: buds, goals: gls, bills: bls)
            _ = await WishlistPriceMonitor.checkSafeToSpendNotifications(finance: f, currency: cur)
        }
        dismiss()
    }
}

// MARK: - Wishlist Detail Sheet

private struct WishlistItemDetailSheet: View {
    let item: WishlistItem
    let evaluation: WishlistEvaluation
    let buyNowVerdict: BuyNowQuickVerdict?
    let currency: String
    let onEdit: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        if let img = item.imageURL, let url = URL(string: img) {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    CategoryIcon(category: SpendCategory(rawValue: item.categoryRaw) ?? .shopping, size: 54)
                                }
                            }
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else {
                            CategoryIcon(category: SpendCategory(rawValue: item.categoryRaw) ?? .shopping, size: 54)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline).foregroundStyle(Theme.ink)
                            let statusTitle = buyNowVerdict?.badgeTitle ?? evaluation.suitability.rawValue
                            let statusColor = buyNowVerdict?.status.color ?? evaluation.suitability.status.color
                            Text(statusTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(statusColor)
                        }
                    }

                    LabeledContent("Current Price", value: Money.format(item.currentPrice, currency))
                    if let tp = item.targetPrice, tp > 0 {
                        LabeledContent("Target Price", value: Money.format(tp, currency))
                    }
                    if item.priceReductionPercent >= 1 {
                        LabeledContent("Price Drop", value: "−\(Int(item.priceReductionPercent.rounded()))%")
                    }
                    LabeledContent("Priority", value: item.priority.rawValue)
                }

                if let v = buyNowVerdict {
                    let vColor = v.status.color
                    Section("Buy Now? · This Cycle") {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: v.status.symbol)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(vColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(v.badgeTitle)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(vColor)
                                Text(v.reason)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 2)

                        LabeledContent("Expected on \(v.horizonEnd.formatted(.dateTime.day().month(.abbreviated)))") {
                            Text(Money.format(v.expectedAfter, currency))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(v.expectedAfter < -0.0005 ? Theme.negative : Theme.ink)
                        }
                        LabeledContent("Committed After") {
                            Text(Money.format(v.committedAfter, currency))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(v.committedAfter < -0.0005 ? Theme.negative : Theme.ink)
                        }
                        LabeledContent("Safe / day (\(v.daysUntilPayday)d left)") {
                            Text(Money.format(v.safePerDayAfter, currency))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(vColor)
                        }
                    }
                } else {
                    Section("Financial Purchase Intelligence") {
                        Text(evaluation.reason)
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                        Text(evaluation.recommendation)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }

                Section {
                    if let url = normalizedWishlistURL(item.productURL) {
                        Link(destination: url) {
                            HStack(spacing: 10) {
                                Label("Open Product Link", systemImage: "safari")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Theme.cobalt)
                                Spacer()
                                Text(url.host ?? "Open")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .lineLimit(1)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.cobalt)
                            }
                        }
                    }
                    Button {
                        onEdit()
                    } label: {
                        Label("Update Price / Edit Item", systemImage: "pencil")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Wishlist Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
