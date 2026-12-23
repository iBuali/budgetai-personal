import SwiftUI
import SwiftData

struct ProfileView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @AppStorage(Keys.userName) private var userName = ""
    @AppStorage(Keys.faceID) private var faceID = false
    @AppStorage(Keys.billReminders) private var billReminders = true
    @AppStorage(Keys.budgetAlerts) private var budgetAlerts = true
    @AppStorage(Keys.paymentDueAlerts) private var paymentDueAlerts = true
    @AppStorage(Keys.wishlistAlerts) private var wishlistAlerts = true
    @AppStorage(Keys.insightsAlerts) private var insightsAlerts = true
    @AppStorage(Keys.onboarded) private var onboarded = true
    @AppStorage(Keys.cycleStartDay) private var cycleStartDay = 1
    @AppStorage(Keys.appearanceMode) private var appearanceModeRaw = AppAppearanceMode.automatic.rawValue
    @AppStorage(Keys.sharedExpenseIntelligenceEnabled) private var sharedExpenseIntelligence = true
    @AppStorage(Keys.transactionReviewEnabled) private var transactionReviewEnabled = true
    @Query private var customCategories: [CustomCategory]
    @State private var confirmSample = false
    @State private var confirmErase = false
    @State private var showStatementImport = false
    @State private var showStatementExport = false
    @State private var geminiOn = GeminiAccount.isConfigured

    private var netWorth: Double { Finance(transactions: [], accounts: accounts).netWorth }

    private var initials: String {
        let parts = userName.split(separator: " ").prefix(2)
        let s = parts.compactMap(\.first).map(String.init).joined().uppercased()
        return s.isEmpty ? "F" : s
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { NetWorthView() } label: {
                        HStack(spacing: 14) {
                            Text(initials)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Theme.cobalt)
                                .frame(width: 60, height: 60)
                                .background(Theme.cobaltSoft, in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(userName.isEmpty ? "Your profile" : userName)
                                    .font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text("Net worth \(Money.format(netWorth, currency))")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Theme.secondaryInk)
                                    .animatedNumber(netWorth)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    TextField("Your name", text: $userName)
                        .textContentType(.name)
                }

                Section("Appearance") {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "moon.fill", color: Theme.cobalt, size: 32)
                        SheetPickerRow(
                            title: "Dark mode",
                            selection: Binding(
                                get: { AppAppearanceMode(rawValue: appearanceModeRaw) ?? .automatic },
                                set: { newMode in
                                    appearanceModeRaw = newMode.rawValue
                                    AppAppearanceMode.applyToWindows(newMode)
                                }
                            ),
                            options: AppAppearanceMode.allCases.map {
                                SheetPickerOption(id: $0, title: $0.title, symbol: $0.symbol, color: Theme.cobalt)
                            }
                        )
                    }
                }

                Section("Money") {
                    NavigationLink { NetWorthView() } label: {
                        row("Accounts & net worth", "building.columns.fill", Theme.cobalt, value: "\(accounts.count)")
                    }
                    NavigationLink { BillsView() } label: {
                        row("Bills & subscriptions", "calendar.badge.clock", SpendCategory.bills.color, value: "\(bills.count)")
                    }
                    NavigationLink { CategoriesView() } label: {
                        row("Categories", "square.grid.2x2.fill", SpendCategory.shopping.color)
                    }
                    Picker(selection: $cycleStartDay) {
                        ForEach(1...28, id: \.self) { d in Text(ordinal(d)).tag(d) }
                    } label: {
                        row("Salary day start on", "calendar", Theme.warning)
                    }
                    .onChange(of: cycleStartDay) { _, _ in appState.show("Budgets now run \(Cycle.label(Cycle.interval(containing: .now)))") }
                    NavigationLink {
                        CurrencyPickerView(selection: $currency).toolbar(.hidden, for: .tabBar)
                    } label: {
                        row("Currency", "dollarsign.circle.fill", Theme.positive, value: currency)
                    }
                }

                Section("Import & Export") {
                    Button { showStatementImport = true } label: {
                        row("Import Bank Statement", "doc.badge.arrow.up.fill", Theme.cobalt)
                    }
                    Button { showStatementExport = true } label: {
                        row("Export Statement (Excel)", "square.and.arrow.up.fill", Theme.cobalt)
                    }
                    Button { appState.showPasteSMS = true } label: {
                        row("Paste bank SMS", "doc.on.clipboard.fill", Theme.cobalt)
                    }
                    NavigationLink { TransactionRulesListView() } label: {
                        let count = TransactionRuleStore.shared.rules.count
                        row("Transaction Rules", "slider.horizontal.3", Theme.cobalt, value: count > 0 ? "\(count)" : "None")
                    }
                }

                SMSImportSettingsSection()

                Section {
                    NavigationLink { GeminiSettingsView() } label: {
                        row("Gemini AI", "sparkles", Theme.cobalt, value: geminiOn ? "Connected" : "Not connected")
                    }
                    Toggle(isOn: $sharedExpenseIntelligence) {
                        row("Shared Expense AI", "person.2.wave.2.fill", Theme.cobalt)
                    }
                    .onChange(of: sharedExpenseIntelligence) { _, on in
                        Ledger.notifyDataChanged()
                        appState.show(on ? "Shared Expense Intelligence enabled" : "Shared Expense Intelligence disabled")
                    }
                    if sharedExpenseIntelligence {
                        NavigationLink { SharedExpenseCenterView() } label: {
                            let pending = SharedExpenseAdjustmentStore.shared.pendingSuggestions.count
                            let waiting = SharedExpenseAdjustmentStore.shared.monitoredReviewTransactionIDs.count
                            let active = SharedExpenseAdjustmentStore.shared.activeAdjustments.count
                            let badge = pending > 0 ? "\(pending) to review" : (waiting > 0 ? "\(waiting) waiting" : (active > 0 ? "\(active) active" : "Ready"))
                            row("Shared Expenses & Memory", "person.2.fill", Theme.positive, value: badge)
                        }
                    }
                } header: {
                    Text("AI")
                } footer: {
                    Text("AI features run on your own Google Gemini account. Shared Expense Intelligence can be disabled anytime without changing your bank transactions or rules.")
                }

                Section {
                    Toggle(isOn: $transactionReviewEnabled) {
                        row("Transaction review", "eye.trianglebadge.exclamationmark", Theme.warning)
                    }
                    .onChange(of: transactionReviewEnabled) { _, on in
                        Ledger.notifyDataChanged()
                        appState.show(on ? "Transaction review enabled" : "Transaction review hidden")
                    }
                } header: {
                    Text("Transactions")
                } footer: {
                    Text("When turned off, the Review filter and system review items are hidden from Transactions. Shared expenses marked as waiting stay visible in All/Expenses with a Shared · Waiting badge and are managed in Shared Expenses & Memory.")
                }

                Section("Security") {
                    Toggle(isOn: $faceID) { row("Face ID lock", "faceid", Theme.ink) }
                }

                Section("Notifications") {
                    Toggle(isOn: $billReminders) { row("Bill reminders", "bell.badge.fill", Theme.warning) }
                        .onChange(of: billReminders) { _, on in
                            if on { Task { _ = await Notifier.requestAuthorization() } }
                            Notifier.rescheduleBills(bills)
                        }
                    Toggle(isOn: $budgetAlerts) { row("Budget alerts", "exclamationmark.triangle.fill", Theme.negative) }
                        .onChange(of: budgetAlerts) { _, on in
                            if on { Task { _ = await Notifier.requestAuthorization() } }
                        }
                    Toggle(isOn: $paymentDueAlerts) { row("Payment due dates", "creditcard.fill", Theme.cobalt) }
                        .onChange(of: paymentDueAlerts) { _, on in
                            if on { Task { _ = await Notifier.requestAuthorization() } }
                            Notifier.rescheduleCreditCards(accounts)
                        }
                    Toggle(isOn: $wishlistAlerts) { row("Wishlist price changes", "heart.circle.fill", Theme.positive) }
                        .onChange(of: wishlistAlerts) { _, on in
                            if on { Task { _ = await Notifier.requestAuthorization() } }
                        }
                    Toggle(isOn: $insightsAlerts) { row("Insights & alerts", "sparkles.rectangle.stack.fill", SpendCategory.shopping.color) }
                        .onChange(of: insightsAlerts) { _, on in
                            if on {
                                Task {
                                    _ = await Notifier.requestAuthorization()
                                    appState.refreshAlerts(context: context)
                                }
                            }
                        }
                }

                Section {
                    NavigationLink {
                        ICloudBackupView()
                    } label: {
                        row("iCloud Backup & Restore", "icloud.and.arrow.up.fill", Theme.cobalt,
                            value: ICloudBackupService.shared.lastBackupDate != nil ? "Protected" : "Setup")
                    }
                    Button { confirmSample = true } label: {
                        row("Load sample data", "wand.and.stars", SpendCategory.shopping.color)
                    }
                    Button(role: .destructive) { confirmErase = true } label: {
                        Label("Erase all data", systemImage: "trash").foregroundStyle(Theme.negative)
                    }
                } header: {
                    Text("Data & Backup")
                } footer: {
                    Label("Financial data is stored locally and securely backed up to your personal iCloud.", systemImage: "lock.shield.fill")
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { geminiOn = GeminiAccount.isConfigured }
            .alert("Replace your data with sample data?", isPresented: $confirmSample) {
                Button("Load sample data", role: .destructive) {
                    Ledger.eraseAll(context: context)
                    SampleData.load(into: context)
                    Notifier.rescheduleBills((try? context.fetch(FetchDescriptor<Bill>())) ?? [])
                    appState.show("Sample data loaded")
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Your current accounts, transactions, budgets and bills will be erased.")
            }
            .alert("Erase all data?", isPresented: $confirmErase) {
                Button("Erase everything", role: .destructive) {
                    Ledger.eraseAll(context: context)
                    UserDefaults.standard.removeObject(forKey: "aiFindingsCache")
                    UserDefaults.standard.removeObject(forKey: "aiFindingsDate")
                    for key in [Keys.cycleStartDay, Keys.smsAccountID, Keys.smsAutoApprove, Keys.smsSyncBalance, Keys.timeMachineMainAccountID, Keys.timeMachineAccountIDs] {
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                    appState.tab = .home
                    onboarded = false
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This permanently deletes everything on this iPhone and can't be undone.")
            }
            .sheet(isPresented: $showStatementImport) {
                StatementImportSheet()
            }
            .sheet(isPresented: $showStatementExport) {
                StatementExportSheet()
            }
        }
        .preferredColorScheme((AppAppearanceMode(rawValue: appearanceModeRaw) ?? .automatic).colorScheme)
    }

    private func ordinal(_ d: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f.string(from: NSNumber(value: d)) ?? "\(d)"
    }

    private func row(_ title: String, _ symbol: String, _ color: Color, value: String? = nil) -> some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, color: Theme.cobalt, size: 32)
            Text(title).foregroundStyle(Theme.ink)
            Spacer()
            if let value {
                Text(value).foregroundStyle(Theme.secondaryInk)
            }
        }
    }
}
