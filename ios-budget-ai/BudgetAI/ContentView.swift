import SwiftUI
import SwiftData
import LocalAuthentication
import UIKit

enum AppTab: Hashable { case home, transactions, budgets, insights, accounts }

@Observable
final class AppState {
    var tab: AppTab = .home
    var requestedTransactionsFilter: TxFilter?
    var toast: String?
    var toastIsWarning = false
    var showAddTransaction = false
    var requestedAddTransactionKind: EntryKind = .expense
    var requestedInsightRoute: InsightRoute?
    var showPasteSMS = false
    var showDrawer = false
    var showNotifications = false
    var showSettings = false
    var notificationsReadSignature: String = UserDefaults.standard.string(forKey: "notificationsReadSignature") ?? ""
    var hasUnreadAlerts = false
    var dataVersion = 0

    func markNotificationsRead(signature: String) {
        notificationsReadSignature = signature
        UserDefaults.standard.set(signature, forKey: "notificationsReadSignature")
        hasUnreadAlerts = false
    }

    func markAllAlertsRead(_ alerts: [FinancialAlert]) {
        FinancialAlertStateStore.shared.markAllRead(alerts)
        hasUnreadAlerts = false
    }

    @MainActor
    func refreshAlerts(context: ModelContext) {
        let bills = (try? context.fetch(FetchDescriptor<Bill>())) ?? []
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        let gls = (try? context.fetch(FetchDescriptor<SavingsGoal>())) ?? []

        let fullFinance = Finance(transactions: txs, accounts: accounts, budgets: budgets, goals: gls, bills: bills)
        let cur = AppSettings.currency
        let selectedAssets: [Account] = {
            let excludedRaw = UserDefaults.standard.string(forKey: Keys.timeMachineExcludedAccounts)
            if let excludedRaw {
                let excluded = AppSettings.timeMachineExcludedIDs(from: excludedRaw)
                return accounts.filter { !excluded.contains($0.id) }
            }
            return FinancialProjectionEngine.resolveTimeMachineAccounts(from: accounts)
        }()
        let scopedFinance = !selectedAssets.isEmpty
            ? FinancialProjectionEngine.scopedFinance(for: selectedAssets, transactions: txs, accounts: accounts, budgets: budgets, goals: gls, bills: bills)
            : fullFinance
        let visaTxs = !selectedAssets.isEmpty
            ? FinancialProjectionEngine.scopedVisaTransactions(for: selectedAssets, transactions: txs, accounts: accounts)
            : []
        let projection = FinancialProjectionEngine.project(
            finance: scopedFinance,
            period: .oneMonth,
            currency: cur,
            visaTransactions: visaTxs,
            excludedReviewIDs: SharedExpenseAdjustmentStore.shared.monitoredReviewTransactionIDs,
            aiSeasonalEvents: InsightsAIService.cachedWeeklySeasonalPredictions()
        )
        let stateStore = FinancialAlertStateStore.shared
        let activeAlerts = FinancialAlertsEngine.generate(
            finance: fullFinance,
            projection: projection,
            wishlistItems: WishlistStore.shared.items,
            currency: cur
        ).filter { !stateStore.isDismissed($0.id) }

        hasUnreadAlerts = activeAlerts.contains { !stateStore.isRead($0.id) }

        WidgetSnapshotWriter.write(
            fullFinance: fullFinance,
            projection: projection,
            alerts: activeAlerts,
            unreadAlertCount: activeAlerts.filter { !stateStore.isRead($0.id) }.count,
            wishlistItems: WishlistStore.shared.items,
            currency: cur
        )

        if AppSettings.insightsAlerts {
            Task { @MainActor in
                await Notifier.notifyInsightsAlertsIfNeeded(activeAlerts)
            }
        }

        if !WishlistStore.shared.items.isEmpty {
            Task { @MainActor in
                _ = await WishlistPriceMonitor.checkSafeToSpendNotifications(finance: fullFinance, currency: cur)
            }
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "falak" else { return }
        let host = (url.host ?? "").lowercased()
        switch host {
        case "home":
            tab = .home
        case "add-expense":
            requestedAddTransactionKind = .expense
            showAddTransaction = true
        case "add-income":
            requestedAddTransactionKind = .income
            showAddTransaction = true
        case "time-machine":
            tab = .insights
            requestedInsightRoute = .timeMachine
        case "wishlist":
            tab = .insights
            requestedInsightRoute = .wishlist
        case "alerts":
            tab = .insights
            requestedInsightRoute = .alerts
        case "bills":
            tab = .insights
            requestedInsightRoute = .bills
        case "budgets":
            tab = .budgets
        case "accounts":
            tab = .accounts
        case "transactions":
            tab = .transactions
        default:
            break
        }
    }

    func openTransactions(filter: TxFilter) {
        requestedTransactionsFilter = filter
        tab = .transactions
    }

    func show(_ text: String, warning: Bool = false) {
        toastIsWarning = warning
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { toast = text }
        let current = text
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if toast == current { withAnimation(.easeOut(duration: 0.25)) { toast = nil } }
        }
    }

    func report(_ result: LedgerResult, base: String) {
        if let alert = result.alerts.first {
            show(alert, warning: true)
        } else if result.flaggedDuplicate {
            show("\(base) · flagged as possible duplicate", warning: true)
        } else {
            show(base)
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Keys.onboarded) private var onboarded = false
    @AppStorage(Keys.faceID) private var faceID = false
    @State private var locked = true

    var body: some View {
        @Bindable var state = appState
        ZStack(alignment: .top) {
            if onboarded {
                MainTabs()
            } else {
                OnboardingView()
                    .transition(.opacity)
            }

            if let toast = appState.toast {
                Toast(text: toast,
                      symbol: appState.toastIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                      color: appState.toastIsWarning ? Theme.warning : Theme.positive)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(2)
            }

            if onboarded && faceID && locked {
                LockView(unlock: authenticate)
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: onboarded)
        .sheet(isPresented: $state.showAddTransaction) {
            AddTransactionSheet(initialKind: state.requestedAddTransactionKind)
        }
        .sheet(isPresented: $state.showPasteSMS) { PasteSMSSheet() }
        .onOpenURL { url in
            appState.handleDeepLink(url)
        }
        .onAppear {
            if faceID { authenticate() } else { locked = false }
            Task { @MainActor in
                await Task.yield()
                await BankSMSInboxQueue.shared.drain(context: context)
                SMSImporter.reconcileExistingTransactions(context: context)
                Ledger.reconcileSavingsGoals(context: context)
                _ = Ledger.processScheduledLoanInstallments(context: context)
                Ledger.recordSnapshot(context: context)
                Ledger.refreshCardReminders(context: context)
                ICloudBackupService.shared.performAutoBackupIfDue(context: context)
                if AppSettings.billReminders || AppSettings.budgetAlerts || AppSettings.paymentDueAlerts || AppSettings.wishlistAlerts || AppSettings.insightsAlerts {
                    await Notifier.requestAuthorizationIfNeeded()
                }
                await WishlistPriceMonitor.checkDailyPricesIfNeeded(currency: AppSettings.currency)
                appState.refreshAlerts(context: context)
            }
        }
        .onChange(of: appState.dataVersion) { _, _ in
            appState.refreshAlerts(context: context)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                if faceID { locked = true }
                appState.refreshAlerts(context: context)
            }
            if phase == .active {
                if faceID && locked { authenticate() }
                Task { @MainActor in
                    await Task.yield()
                    await BankSMSInboxQueue.shared.drain(context: context)
                    SMSImporter.reconcileExistingTransactions(context: context)
                    _ = Ledger.processScheduledLoanInstallments(context: context)
                    ICloudBackupService.shared.performAutoBackupIfDue(context: context)
                    await WishlistPriceMonitor.checkDailyPricesIfNeeded(currency: AppSettings.currency)
                    appState.refreshAlerts(context: context)
                }
            }
        }
    }

    private func authenticate() {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            locked = false
            return
        }
        Task {
            let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your finances")) ?? false
            if ok { withAnimation { locked = false } }
        }
    }
}

enum DrawerDestination: Identifiable {
    case bills, categories, rules, importStatement, exportStatement, aiAssistant
    var id: Self { self }
}

struct MainTabs: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @State private var drawerDestination: DrawerDestination?
    @State private var alertRefreshTask: Task<Void, Never>?
    @State private var drawerProgress: CGFloat = 0
    @State private var isDraggingDrawer: Bool = false
    @State private var isSyncingDrawerState: Bool = false

    private let drawerWidth: CGFloat = 292

    private func setDrawerOpen(_ open: Bool, animated: Bool = true) {
        let target: CGFloat = open ? 1 : 0
        isSyncingDrawerState = true
        appState.showDrawer = open
        isSyncingDrawerState = false

        if animated {
            withAnimation(.spring(duration: 0.28, bounce: 0)) {
                drawerProgress = target
            }
        } else {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                drawerProgress = target
            }
        }
    }

    var body: some View {
        @Bindable var state = appState
        let clampedProgress = min(1, max(0, drawerProgress))
        let drawerVisible = clampedProgress > 0.001

        // Keep MainTabBarHost as the stable root view so opening/dragging the drawer in overlays
        // never triggers TabView safe-area or navigation bar vertical shifts.
        MainTabBarHost(tab: $state.tab)
            .allowsHitTesting(!drawerVisible)
            .background(Theme.canvas.ignoresSafeArea())
            .overlay {
                Color.black.opacity(0.32 * clampedProgress)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .overlay {
                if drawerVisible {
                    Color.clear
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            setDrawerOpen(false)
                        }
                }
            }
            .overlay(alignment: .leading) {
                SideMenuDrawer(
                    onOpenAccounts: {
                        setDrawerOpen(false)
                        appState.tab = .accounts
                    },
                    onOpenDestination: { dest in
                        setDrawerOpen(false)
                        drawerDestination = dest
                    },
                    onOpenSettings: {
                        setDrawerOpen(false)
                        appState.showSettings = true
                    },
                    shadowProgress: clampedProgress
                )
                .offset(x: (clampedProgress - 1) * drawerWidth)
                .allowsHitTesting(drawerVisible)
                .accessibilityHidden(!drawerVisible)
            }
            .overlay {
                InteractiveDrawerGestureInstaller(
                    drawerWidth: drawerWidth,
                    isDrawerOpen: appState.showDrawer,
                    currentProgress: clampedProgress,
                    isBlocked: appState.showNotifications,
                    onDragChanged: { progress in
                        isDraggingDrawer = true
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            drawerProgress = progress
                        }
                    },
                    onDragEnded: { shouldOpen in
                        isDraggingDrawer = false
                        setDrawerOpen(shouldOpen, animated: true)
                    }
                )
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }
            .overlay {
                if appState.showNotifications {
                    ZStack {
                        Color.black.opacity(0.12)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.snappy(duration: 0.22)) {
                                    appState.showNotifications = false
                                }
                            }
                            .transition(.opacity)

                        VStack {
                            NotificationsPopoverCard(
                                onOpenDestination: { dest in
                                    withAnimation(.snappy(duration: 0.22)) { appState.showNotifications = false }
                                    drawerDestination = dest
                                },
                                onClose: {
                                    withAnimation(.snappy(duration: 0.22)) { appState.showNotifications = false }
                                }
                            )
                            .padding(.horizontal, 12)
                            .padding(.top, 52)
                            Spacer()
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
        .onChange(of: appState.showDrawer) { _, open in
            guard !isDraggingDrawer, !isSyncingDrawerState else { return }
            let target: CGFloat = open ? 1 : 0
            if abs(drawerProgress - target) > 0.001 {
                withAnimation(.spring(duration: 0.28, bounce: 0)) {
                    drawerProgress = target
                }
            }
        }
        .animation(.snappy(duration: 0.22), value: appState.showNotifications)
        .onReceive(NotificationCenter.default.publisher(for: .budgetDataDidChange)) { _ in
            appState.dataVersion += 1
            alertRefreshTask?.cancel()
            alertRefreshTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                appState.refreshAlerts(context: context)
            }
        }
        .onChange(of: appState.showNotifications) { _, shown in
            if !shown {
                appState.refreshAlerts(context: context)
            }
        }
        .onChange(of: FinancialAlertStateStore.shared.readIDs) { _, _ in
            appState.refreshAlerts(context: context)
        }
        .onChange(of: FinancialAlertStateStore.shared.dismissedIDs) { _, _ in
            appState.refreshAlerts(context: context)
        }
        .sheet(isPresented: $state.showSettings) { ProfileView() }
        .sheet(item: $drawerDestination) { dest in
            switch dest {
            case .bills:
                NavigationStack { BillsView() }
            case .categories:
                NavigationStack { CategoriesView() }
            case .rules:
                NavigationStack { TransactionRulesListView() }
            case .importStatement:
                StatementImportSheet()
            case .exportStatement:
                StatementExportSheet()
            case .aiAssistant:
                NavigationStack { AdvisorChatView() }
            }
        }
    }
}

// MARK: - Isolated Tab Bar Host (Prevents Drawer/Popover State from Re-Diffing Tabs)

private struct MainTabBarHost: View {
    @Binding var tab: AppTab

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) { HomeView() }
            Tab("Transactions", systemImage: "list.bullet", value: AppTab.transactions) { TransactionsView() }
            Tab("Budgets", systemImage: "chart.bar.fill", value: AppTab.budgets) { BudgetsView() }
            Tab("Insights", image: "FalakTabIcon", value: AppTab.insights) { InsightsView() }
            Tab("Accounts", systemImage: "square.3.layers.3d", value: AppTab.accounts) {
                NavigationStack { NetWorthView(isRootTab: true) }
            }
        }
    }
}

// MARK: - Interactive UIKit Pan Gesture for Push-Aside Side Drawer

private struct InteractiveDrawerGestureInstaller: UIViewRepresentable {
    let drawerWidth: CGFloat
    let isDrawerOpen: Bool
    let currentProgress: CGFloat
    let isBlocked: Bool
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            drawerWidth: drawerWidth,
            isDrawerOpen: isDrawerOpen,
            currentProgress: currentProgress,
            isBlocked: isBlocked,
            onDragChanged: onDragChanged,
            onDragEnded: onDragEnded
        )
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.drawerWidth = drawerWidth
        context.coordinator.isDrawerOpen = isDrawerOpen
        context.coordinator.currentProgress = currentProgress
        context.coordinator.isBlocked = isBlocked
        context.coordinator.onDragChanged = onDragChanged
        context.coordinator.onDragEnded = onDragEnded
        uiView.coordinator = context.coordinator
        uiView.attachIfNeeded()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil {
                coordinator?.detach()
            }
        }

        func attachIfNeeded() {
            guard let window else { return }
            coordinator?.attach(to: window)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var drawerWidth: CGFloat
        var isDrawerOpen: Bool
        var currentProgress: CGFloat
        var isBlocked: Bool
        var onDragChanged: (CGFloat) -> Void
        var onDragEnded: (Bool) -> Void

        private weak var attachedWindow: UIWindow?
        private var panGesture: UIPanGestureRecognizer?
        private var startProgress: CGFloat = 0
        private var touchStartLocation: CGPoint?

        init(
            drawerWidth: CGFloat,
            isDrawerOpen: Bool,
            currentProgress: CGFloat,
            isBlocked: Bool,
            onDragChanged: @escaping (CGFloat) -> Void,
            onDragEnded: @escaping (Bool) -> Void
        ) {
            self.drawerWidth = drawerWidth
            self.isDrawerOpen = isDrawerOpen
            self.currentProgress = currentProgress
            self.isBlocked = isBlocked
            self.onDragChanged = onDragChanged
            self.onDragEnded = onDragEnded
        }

        func attach(to window: UIWindow) {
            if attachedWindow === window, panGesture != nil { return }
            detach()
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            window.addGestureRecognizer(pan)
            attachedWindow = window
            panGesture = pan
        }

        func detach() {
            if let pan = panGesture, let window = attachedWindow {
                window.removeGestureRecognizer(pan)
            }
            panGesture = nil
            attachedWindow = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window = attachedWindow, !isBlocked else { return false }
            let loc = touch.location(in: window)
            if !isDrawerOpen {
                // Only participate in touches starting on the leading screen edge so mid-screen
                // vertical scrolling and leading swipe actions never hesitate or conflict.
                guard loc.x <= 36 else {
                    touchStartLocation = nil
                    return false
                }
                if Self.hasActivePushedScreen(from: window.rootViewController) {
                    touchStartLocation = nil
                    return false
                }
                if let hit = touch.view {
                    if hit is UISlider {
                        touchStartLocation = nil
                        return false
                    }
                    if Self.isInsideScrollableHorizontalScrollView(hitView: hit, swipingRight: true) {
                        touchStartLocation = nil
                        return false
                    }
                }
            }
            touchStartLocation = loc
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard otherGestureRecognizer !== gestureRecognizer else { return false }
            // Prevent underlying ScrollView pans from pulling/moving the screen vertically
            // while an edge drawer swipe (or open drawer close-swipe) is being evaluated.
            return otherGestureRecognizer is UIPanGestureRecognizer
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let window = attachedWindow else { return false }
            if isBlocked { return false }

            let velocity = pan.velocity(in: window)
            guard abs(velocity.x) > abs(velocity.y) * 1.15, abs(velocity.x) > 10 else {
                return false
            }

            if !isDrawerOpen {
                // Only open on left-to-right swipe starting from the leading screen edge
                // so mid-screen leading swipe actions (e.g. Exclude/Include account, Approve/Keep) always work.
                guard velocity.x > 0 else { return false }
                let loc = touchStartLocation ?? pan.location(in: window)
                guard loc.x <= 36 else { return false }
                if Self.hasActivePushedScreen(from: window.rootViewController) {
                    return false
                }
                if let hit = window.hitTest(loc, with: nil) {
                    if hit is UISlider { return false }
                    if Self.isInsideScrollableHorizontalScrollView(hitView: hit, swipingRight: true) {
                        return false
                    }
                }
                return true
            } else {
                // When open, only close on right-to-left swipe
                return velocity.x < 0
            }
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let window = attachedWindow, drawerWidth > 0 else { return }
            switch pan.state {
            case .began:
                startProgress = currentProgress
            case .changed:
                let delta = pan.translation(in: window).x / drawerWidth
                let progress = min(1, max(0, startProgress + delta))
                onDragChanged(progress)
            case .ended, .cancelled, .failed:
                let delta = pan.translation(in: window).x / drawerWidth
                let progress = min(1, max(0, startProgress + delta))
                let vx = pan.velocity(in: window).x
                let shouldOpen: Bool
                if vx > 420 {
                    shouldOpen = true
                } else if vx < -420 {
                    shouldOpen = false
                } else {
                    shouldOpen = progress > 0.42
                }
                onDragEnded(shouldOpen)
            default:
                break
            }
        }

        private static func hasActivePushedScreen(from vc: UIViewController?) -> Bool {
            guard let vc else { return false }
            if let presented = vc.presentedViewController, !presented.isBeingDismissed {
                return true
            }
            if let nav = vc as? UINavigationController {
                if nav.viewControllers.count > 1 { return true }
                return hasActivePushedScreen(from: nav.topViewController)
            }
            if let tab = vc as? UITabBarController {
                return hasActivePushedScreen(from: tab.selectedViewController)
            }
            for child in vc.children {
                if hasActivePushedScreen(from: child) { return true }
            }
            return false
        }

        private static func isInsideScrollableHorizontalScrollView(hitView: UIView?, swipingRight: Bool) -> Bool {
            var current = hitView
            while let view = current {
                if let scroll = view as? UIScrollView, scroll.isScrollEnabled {
                    let maxOffsetX = scroll.contentSize.width - scroll.bounds.width + scroll.adjustedContentInset.right
                    if maxOffsetX > 4, swipingRight {
                        if scroll.contentOffset.x > -scroll.adjustedContentInset.left + 2 {
                            return true
                        }
                    }
                }
                current = view.superview
            }
            return false
        }
    }
}

private struct SideMenuDrawer: View {
    @AppStorage(Keys.userName) private var userName = ""
    let onOpenAccounts: () -> Void
    let onOpenDestination: (DrawerDestination) -> Void
    let onOpenSettings: () -> Void
    let shadowProgress: CGFloat

    private var initials: String {
        let parts = userName.split(separator: " ").prefix(2)
        let s = parts.compactMap(\.first).map(String.init).joined().uppercased()
        return s.isEmpty ? "F" : s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("FalakLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                Text("FALAK")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 18)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Money")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryInk)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 4)

                        drawerRow(title: "Accounts & Net Worth", symbol: "building.columns", action: onOpenAccounts)
                        drawerRow(title: "Bills & Subscriptions", symbol: "clock") { onOpenDestination(.bills) }
                        drawerRow(title: "Categories", symbol: "square.grid.2x2") { onOpenDestination(.categories) }
                        drawerRow(title: "Transaction Rules", symbol: "slider.horizontal.3") { onOpenDestination(.rules) }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Import & AI")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryInk)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 4)

                        drawerRow(title: "Import Bank Statement", symbol: "doc.text") { onOpenDestination(.importStatement) }
                        drawerRow(title: "Export Statement (Excel)", symbol: "arrow.up") { onOpenDestination(.exportStatement) }
                        drawerRow(title: "Gemini AI Assistant", symbol: "sparkles") { onOpenDestination(.aiAssistant) }
                    }
                }
                .padding(.vertical, 4)
            }

            Divider()
                .padding(.horizontal, 18)

            Button(action: onOpenSettings) {
                HStack(spacing: 12) {
                    Text(initials)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 32, height: 32)
                        .background(Theme.track, in: Circle())
                    Text(userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Settings" : userName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 292)
        .frame(maxHeight: .infinity)
        .background(Theme.canvas.ignoresSafeArea())
        .shadow(color: .black.opacity(0.18 * shadowProgress), radius: 18, x: 4)
    }

    private func drawerRow(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 22)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NotificationsPopoverCard: View {
    @Environment(AppState.self) private var appState
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \SavingsGoal.targetDate) private var goals: [SavingsGoal]
    @AppStorage(Keys.currency) private var currency = "BHD"

    private let stateStore = FinancialAlertStateStore.shared

    let onOpenDestination: (DrawerDestination) -> Void
    let onClose: () -> Void

    private var activeAlerts: [FinancialAlert] {
        let fullFinance = Finance(transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
        let selectedAssets = FinancialProjectionEngine.resolveTimeMachineAccounts(from: accounts)
        let scopedFinance = !selectedAssets.isEmpty
            ? FinancialProjectionEngine.scopedFinance(for: selectedAssets, transactions: transactions, accounts: accounts, budgets: budgets, goals: goals, bills: bills)
            : fullFinance
        let visaTxs = !selectedAssets.isEmpty
            ? FinancialProjectionEngine.scopedVisaTransactions(for: selectedAssets, transactions: transactions, accounts: accounts)
            : []
        let projection = FinancialProjectionEngine.project(finance: scopedFinance, period: .oneMonth, currency: currency, visaTransactions: visaTxs)
        return FinancialAlertsEngine.generate(
            finance: fullFinance,
            projection: projection,
            wishlistItems: WishlistStore.shared.items,
            currency: currency
        ).filter { !stateStore.isDismissed($0.id) }
    }

    private func handleAlertAction(_ action: FinancialAlertAction) {
        switch action {
        case .openTimeMachine, .openBuyNow, .openWishlist:
            onClose()
            appState.tab = .insights
        case .openBills:
            onOpenDestination(.bills)
        case .openBudgets:
            onClose()
            appState.tab = .budgets
        case .openTransactions:
            onClose()
            appState.openTransactions(filter: .all)
        case .openAccounts:
            onClose()
            appState.tab = .accounts
        }
    }

    private func priorityColor(_ priority: FinancialAlertPriority) -> Color {
        switch priority {
        case .critical: return Theme.negative
        case .high: return Theme.warning
        case .medium: return Theme.cobalt
        case .low: return Theme.positive
        }
    }

    var body: some View {
        let alerts = activeAlerts
        let hasUnread = alerts.contains { !stateStore.isRead($0.id) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notifications")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if hasUnread {
                    Button("Mark all read") {
                        appState.markAllAlertsRead(alerts)
                        onClose()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.cobalt)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            if alerts.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "bell.badge")
                        .foregroundStyle(Theme.secondaryInk)
                    Text("You're all caught up")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(alerts) { alert in
                            let isRead = stateStore.isRead(alert.id)
                            let tint = priorityColor(alert.priority)
                            Button {
                                stateStore.markRead(alert)
                                appState.hasUnreadAlerts = alerts.contains { $0.id != alert.id && !stateStore.isRead($0.id) }
                                handleAlertAction(alert.action)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        if !isRead {
                                            Circle()
                                                .fill(tint)
                                                .frame(width: 7, height: 7)
                                        }
                                        Text(alert.title)
                                            .font(.subheadline.weight(isRead ? .medium : .semibold))
                                            .foregroundStyle(isRead ? Theme.secondaryInk : Theme.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(alert.timeframe)
                                            .font(.caption)
                                            .foregroundStyle(Theme.secondaryInk)
                                    }
                                    Text(alert.explanation)
                                        .font(.caption)
                                        .foregroundStyle(Theme.secondaryInk)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Theme.track.opacity(isRead ? 0.35 : 0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 22, y: 8)
    }
}

struct LockView: View {
    let unlock: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 84, height: 84)
                .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            Text("FALAK is locked").font(.title2.bold()).foregroundStyle(Theme.ink)
            Text("Your finances stay private on this iPhone.").foregroundStyle(Theme.secondaryInk)
            Spacer()
            Button(action: unlock) {
                Label("Unlock", systemImage: "faceid").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas.ignoresSafeArea())
    }
}
