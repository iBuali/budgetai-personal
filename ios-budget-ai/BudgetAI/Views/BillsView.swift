import SwiftUI
import SwiftData

struct BillsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @AppStorage(Keys.currency) private var currency = "BHD"
    @State private var editing: Bill?
    @State private var showNew = false
    @State private var showAllCycles = false
    @State private var expandedCategories: Set<String> = []

    private var currentCycleEnd: Date { Cycle.interval(containing: .now).end }

    private func isVisibleInSelectedScope(_ bill: Bill) -> Bool {
        showAllCycles || bill.nextDueDate < currentCycleEnd
    }

    private var unpaidRegular: [Bill] {
        bills.filter { !$0.isSubscription && !$0.isPaidForCurrentCycle() && isVisibleInSelectedScope($0) }
    }
    private var unpaidSubscriptions: [Bill] {
        bills.filter { $0.isSubscription && !$0.isPaidForCurrentCycle() && isVisibleInSelectedScope($0) }
    }
    private var futureHiddenCount: Int {
        bills.filter { !$0.isPaidForCurrentCycle() && $0.nextDueDate >= currentCycleEnd }.count
    }
    private var paidThisMonth: [Bill] { bills.filter { $0.isPaidForCurrentCycle() } }

    private func groupedBills(_ items: [Bill], scope: String) -> [(id: String, category: SpendCategory, bills: [Bill])] {
        var order: [SpendCategory] = []
        var buckets: [SpendCategory: [Bill]] = [:]
        for b in items {
            if buckets[b.category] == nil { order.append(b.category) }
            buckets[b.category, default: []].append(b)
        }
        return order.map { cat in
            (id: "\(scope)-\(cat.rawValue)", category: cat, bills: (buckets[cat] ?? []).sorted { $0.nextDueDate < $1.nextDueDate })
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 0) {
                    summary("Bills", bills.reduce(0) { $0 + $1.monthlyCost })
                    Divider().frame(height: 40)
                    summary("Subscriptions", bills.filter(\.isSubscription).reduce(0) { $0 + $1.monthlyCost })
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Swipe right on a bill to mark it paid. When paid via SMS or manually, it remains marked as paid for this month.")
            }

            if !bills.isEmpty {
                Section {
                    Picker("Period", selection: $showAllCycles) {
                        Text("This Cycle").tag(false)
                        Text(futureHiddenCount > 0 ? "Show All (+\(futureHiddenCount))" : "Show All").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                }
            }

            if !unpaidRegular.isEmpty {
                Section("Due Bills") {
                    ForEach(groupedBills(unpaidRegular, scope: "regular"), id: \.id) { group in
                        categoryGroupRow(group)
                    }
                }
            }
            if !unpaidSubscriptions.isEmpty {
                Section("Due Subscriptions") {
                    ForEach(groupedBills(unpaidSubscriptions, scope: "subs"), id: \.id) { group in
                        categoryGroupRow(group)
                    }
                }
            }
            if unpaidRegular.isEmpty && unpaidSubscriptions.isEmpty && !showAllCycles && futureHiddenCount > 0 {
                Section {
                    Button {
                        withAnimation(.snappy) { showAllCycles = true }
                    } label: {
                        HStack(spacing: 12) {
                            IconBadge(symbol: "calendar.badge.clock", color: Theme.cobalt, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("No unpaid bills in this cycle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Theme.ink)
                                Text("Tap to show \(futureHiddenCount) upcoming bill\(futureHiddenCount == 1 ? "" : "s") in later months.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryInk)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
            if !paidThisMonth.isEmpty {
                Section {
                    ForEach(paidThisMonth) { bill in
                        Button { editing = bill } label: {
                            BillRow(bill: bill, currency: currency)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    Ledger.unpayBill(bill, context: context)
                                    appState.show("\(bill.name) marked as unpaid")
                                }
                            } label: { Label("Unmark", systemImage: "arrow.uturn.backward") }
                            .tint(Theme.warning)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    context.delete(bill)
                                    try? context.save()
                                    Notifier.rescheduleBills(bills.filter { $0.id != bill.id })
                                }
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                } header: {
                    HStack {
                        Text("Paid this month · \(paidThisMonth.count)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                    }
                    .textCase(nil)
                } footer: {
                    Text("Paid for this month. Next cycle's due dates will appear automatically next month.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .canvasBackground()
        .navigationTitle("Bills & Subscriptions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add bill", systemImage: "plus") { showNew = true }
            }
        }
        .overlay {
            if bills.isEmpty {
                ContentUnavailableView {
                    Label("No bills yet", systemImage: "calendar.badge.clock")
                } description: {
                    Text("Add rent, utilities and subscriptions to get reminders and a smarter Safe to Spend.")
                } actions: {
                    Button("Add bill") { showNew = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .sheet(item: $editing) { BillEditor(bill: $0) }
        .sheet(isPresented: $showNew) { BillEditor(bill: nil) }
    }

    private func summary(_ title: String, _ value: Double) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryInk)
            Text(Money.format(value, currency))
                .font(.headline.monospacedDigit())
                .foregroundStyle(Theme.ink)
                .animatedNumber(value)
            Text("per month").font(.caption2).foregroundStyle(Theme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func categoryGroupRow(_ group: (id: String, category: SpendCategory, bills: [Bill])) -> some View {
        if group.bills.count == 1, let single = group.bills.first {
            row(single)
        } else {
            let isExpanded = expandedCategories.contains(group.id)
            let total = group.bills.reduce(0.0) { $0 + $1.amount }
            let earliest = group.bills.min(by: { $0.nextDueDate < $1.nextDueDate })
            let hasOverdue = earliest.map { $0.nextDueDate < Calendar.current.startOfDay(for: .now) } ?? false

            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.80)) {
                    if isExpanded {
                        expandedCategories.remove(group.id)
                    } else {
                        expandedCategories.insert(group.id)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    CategoryIcon(category: group.category, size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(group.category.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Text("\(group.bills.count)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(Theme.secondaryInk)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Theme.track, in: Capsule())
                        }
                        if let earliest {
                            Text("\(group.bills.count) payments · next \(earliest.nextDueDate.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.caption)
                                .foregroundStyle(hasOverdue ? Theme.negative : Theme.secondaryInk)
                        }
                    }
                    Spacer()
                    Text(Money.format(total, currency))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isExpanded ? Theme.cobalt : Color(uiColor: .tertiaryLabel))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(group.bills) { bill in
                    row(bill)
                        .padding(.leading, 18)
                }
            }
        }
    }

    private func row(_ bill: Bill) -> some View {
        Button { editing = bill } label: {
            BillRow(bill: bill, currency: currency)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    Ledger.payBill(bill, accountID: Ledger.defaultAccountID(context: context), context: context)
                    Notifier.rescheduleBills(bills)
                    appState.show("\(bill.name) marked as paid")
                }
            } label: { Label("Paid", systemImage: "checkmark") }
            .tint(Theme.positive)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    context.delete(bill)
                    try? context.save()
                    Notifier.rescheduleBills(bills.filter { $0.id != bill.id })
                }
            } label: { Label("Delete", systemImage: "trash") }
        }
    }
}

struct BillEditor: View {
    let bill: Bill?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Keys.currency) private var currency = "BHD"
    @State private var name = ""
    @State private var providerName = ""
    @State private var keywordsText = ""
    @State private var amountText = ""
    @State private var category: SpendCategory = .bills
    @State private var showCategoryPicker = false
    @State private var due = Date()
    @State private var frequency: BillFrequency = .monthly
    @State private var isSubscription = false
    @State private var reminders = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Batelco Package 1)", text: $name)
                        .onChange(of: name) { _, v in
                            guard bill == nil, let g = Categorizer.guess(v), g != .income else { return }
                            category = g
                            isSubscription = g == .subscriptions
                        }
                    TextField("Provider (e.g. Batelco, Netflix)", text: $providerName)
                    TextField("SMS keywords (e.g. Fiber, Package 1)", text: $keywordsText)
                    HStack {
                        Text("Amount")
                        Spacer()
                        TextField(Money.format(0, currency), text: $amountText)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    }
                    Button {
                        showCategoryPicker = true
                    } label: {
                        HStack(spacing: 10) {
                            Text("Category")
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            HStack(spacing: 6) {
                                CategoryIcon(category: category, size: 22)
                                Text(category.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.secondaryInk)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.track.opacity(0.65), in: Capsule())
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showCategoryPicker) {
                        TransactionCategoryPickerSheet(
                            selected: category,
                            initialTab: category.isTransferCategory ? .transfers : .expenses,
                            allowedTabs: [.expenses, .transfers],
                            onSelect: { chosen in
                                category = chosen
                            }
                        )
                        .presentationDetents([.medium, .large])
                    }
                } footer: {
                    Text("Add keywords from your bank SMS (separated by commas). When an SMS arrives matching these keywords and the amount, the bill is automatically marked as paid.")
                }
                Section {
                    DatePicker("Next due", selection: $due, displayedComponents: .date)
                    SheetPickerRow(
                        title: "Repeats",
                        selection: $frequency,
                        options: BillFrequency.allCases.map {
                            SheetPickerOption(id: $0, title: $0.title, symbol: "repeat", color: Theme.cobalt)
                        }
                    )
                    Toggle("Subscription", isOn: $isSubscription)
                    Toggle("Remind me the day before", isOn: $reminders)
                }
                if let bill {
                    Section {
                        Button("Delete bill", role: .destructive) {
                            context.delete(bill)
                            try? context.save()
                            reschedule()
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .canvasBackground()
            .navigationTitle(bill == nil ? "New bill" : "Edit bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (Money.parse(amountText) ?? 0) <= 0)
                }
            }
            .onAppear {
                guard let bill else { return }
                name = bill.name
                providerName = bill.providerName
                keywordsText = bill.keywordsRaw
                amountText = Money.number(bill.amount, decimals: Money.digits(currency)).replacingOccurrences(of: ",", with: "")
                category = bill.category
                due = bill.nextDueDate
                frequency = bill.frequency
                isSubscription = bill.isSubscription
                reminders = bill.remindersOn
            }
        }
    }

    private func save() {
        let amount = Money.parse(amountText) ?? 0
        let target = bill ?? {
            let b = Bill(name: "", amount: 0, category: category, nextDueDate: due)
            context.insert(b)
            return b
        }()
        let dateChanged = bill != nil && !Calendar.current.isDate(due, inSameDayAs: target.nextDueDate)
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.providerName = providerName.trimmingCharacters(in: .whitespacesAndNewlines)
        target.keywordsRaw = keywordsText.trimmingCharacters(in: .whitespacesAndNewlines)
        target.amount = amount
        target.category = category
        target.nextDueDate = due
        target.frequency = frequency
        target.isSubscription = isSubscription
        target.remindersOn = reminders
        // If user manually moved a paid bill's due date back inside the current cycle, reopen it as unpaid.
        let currentCycle = Cycle.interval(containing: .now)
        if dateChanged && due < currentCycle.end && target.lastPaidAt != nil {
            target.previousDueDate = nil
            target.lastPaidAt = nil
            target.lastPaidMethodRaw = nil
            target.lastPaidAmount = nil
            target.lastPaidTxID = nil
        }

        // Sync category to any transaction linked to this bill
        let targetID = target.id
        let lastTxID = target.lastPaidTxID
        if let allTxs = try? context.fetch(FetchDescriptor<MoneyTransaction>()) {
            for tx in allTxs where tx.billID == targetID || (lastTxID != nil && tx.id == lastTxID) {
                tx.category = category
                tx.billID = targetID
            }
        }

        try? context.save()
        Ledger.notifyDataChanged()
        reschedule()
        if reminders { Task { await Notifier.requestAuthorization() } }
        dismiss()
    }

    private func reschedule() {
        let all = (try? context.fetch(FetchDescriptor<Bill>())) ?? []
        Notifier.rescheduleBills(all)
    }
}
