import AppIntents
import Charts
import Foundation
import SwiftUI
import WidgetKit

// MARK: - 1. Safe to Spend & Payday Countdown (Small / Medium with mini chart)

struct SafeToSpendWidget: Widget {
    let kind = "FALAKSafeToSpendWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            SafeToSpendWidgetView(entry: entry)
                .falakWidgetBackground()
                .widgetURL(FALAKWidgetRoute.timeMachine.url)
        }
        .configurationDisplayName("Safe to Spend")
        .description("Daily safe spend, payday countdown, and mini Balance Projection chart.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct WidgetDailySpendRing: View {
    let progress: Double
    let isOver: Bool
    var lineWidth: CGFloat = 8

    private var ringColor: Color {
        if isOver || progress >= 1.0 { return WTheme.negative }
        if progress >= 0.72 { return WTheme.warning }
        return WTheme.cobalt
    }

    private var ringGradient: AngularGradient {
        if isOver || progress >= 1.0 {
            return AngularGradient(
                gradient: Gradient(colors: [
                    Color(red: 1.0, green: 0.42, blue: 0.42),
                    WTheme.negative,
                    Color(red: 0.78, green: 0.12, blue: 0.12),
                    WTheme.negative
                ]),
                center: .center
            )
        }
        if progress >= 0.55 {
            // Keep location 1.0 cobalt when progress < 0.96 so the rounded 12 o'clock start cap never bleeds red.
            let redEnd = min(0.95, progress)
            var stops: [Gradient.Stop] = [
                .init(color: WTheme.cobalt, location: 0.0),
                .init(color: Color(red: 0.49, green: 0.36, blue: 1.0), location: max(0.08, progress * 0.42)),
                .init(color: WTheme.warning, location: max(0.22, progress * 0.72)),
                .init(color: WTheme.negative, location: redEnd)
            ]
            if progress < 0.96 {
                stops.append(.init(color: WTheme.negative, location: min(0.965, progress + 0.01)))
                stops.append(.init(color: WTheme.cobalt, location: 0.985))
                stops.append(.init(color: WTheme.cobalt, location: 1.0))
            } else {
                stops.append(.init(color: WTheme.negative, location: 1.0))
            }
            return AngularGradient(gradient: Gradient(stops: stops), center: .center)
        }
        return AngularGradient(
            gradient: Gradient(stops: [
                .init(color: WTheme.cobalt, location: 0.0),
                .init(color: Color(red: 0.43, green: 0.36, blue: 1.0), location: 0.55),
                .init(color: Color(red: 0.55, green: 0.49, blue: 1.0), location: 1.0)
            ]),
            center: .center
        )
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let track: Color = (isOver || progress >= 1.0)
            ? WTheme.negative.opacity(0.18)
            : (progress >= 0.55 ? WTheme.warning.opacity(0.16) : WTheme.cobalt.opacity(0.18))
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            if clamped > 0.004 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

private struct SafeToSpendWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot
        if !s.isSynced {
            WidgetSyncEmptyView(title: "Safe to spend", symbol: "clock.arrow.2.circlepath")
        } else {
        let progress = s.dailyProgress
        let isOver = s.remainingToday < -0.0005 || progress >= 1.0
        let isWarning = !isOver && progress >= 0.55
        let tint: Color = isOver ? WTheme.negative : (isWarning ? WTheme.warning : WTheme.cobalt)
        let spentDecimals = s.spentToday >= 1000 ? 0 : (s.spentToday >= 100 ? 1 : FALAKWidgetFormat.digits(for: s.currency))
        let spentFormatted: String = {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.minimumFractionDigits = spentDecimals
            f.maximumFractionDigits = spentDecimals
            return f.string(from: NSNumber(value: abs(s.spentToday))) ?? String(format: "%.\(spentDecimals)f", abs(s.spentToday))
        }()

        if family == .systemSmall {
            VStack(spacing: 5) {
                WidgetHeaderRow(title: "Safe Today", symbol: "clock.arrow.2.circlepath", tint: tint)
                ZStack {
                    WidgetDailySpendRing(progress: progress, isOver: isOver, lineWidth: 8.5)
                    VStack(spacing: 0) {
                        Text(isOver ? "OVER" : "SPENT")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(isOver ? WTheme.negative : .secondary)
                        Text(spentFormatted)
                            .font(.system(size: 13, weight: .bold).monospacedDigit())
                            .foregroundStyle(isOver ? WTheme.negative : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                        Text(FALAKWidgetFormat.symbol(for: s.currency))
                            .font(.system(size: 6.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                }
                .frame(width: 74, height: 74)
                Text(FALAKWidgetFormat.money(s.remainingToday, s.currency, decimals: FALAKWidgetFormat.digits(for: s.currency)))
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text("Today limit \(FALAKWidgetFormat.compact(s.dailyLimit, s.currency))")
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            let chartVals = s.projectionPoints.map(\.balance)
            let cMin = chartVals.min() ?? 0
            let cMax = chartVals.max() ?? 100
            let cSpan = max(10.0, cMax - cMin)
            let yLo = cMin - cSpan * 0.14
            let yHi = cMax + cSpan * 0.16

            HStack(spacing: 14) {
                ZStack {
                    WidgetDailySpendRing(progress: progress, isOver: isOver, lineWidth: 10)
                    VStack(spacing: 1) {
                        Text(isOver ? "OVER" : "SPENT")
                            .font(.system(size: 7.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(isOver ? WTheme.negative : .secondary)
                        Text(spentFormatted)
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(isOver ? WTheme.negative : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(FALAKWidgetFormat.symbol(for: s.currency))
                            .font(.system(size: 7.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                }
                .frame(width: 88, height: 88)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Safe to spend today")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(FALAKWidgetFormat.money(s.remainingToday, s.currency))
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("Today limit \(FALAKWidgetFormat.money(s.dailyLimit, s.currency))")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if s.hasData && s.projectionPoints.count >= 2 {
                        let actualPts = s.projectionPoints.filter(\.isActual)
                        let projPts = s.projectionPoints.filter { !$0.isActual }
                        let lineTint = WTheme.statusColor(s.cycleStatus)
                        Chart {
                            ForEach(actualPts) { pt in
                                AreaMark(
                                    x: .value("Date", pt.date),
                                    yStart: .value("Floor", yLo),
                                    yEnd: .value("Balance", pt.balance),
                                    series: .value("A", "ActualArea")
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [Color.primary.opacity(0.14), Color.primary.opacity(0.01)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .interpolationMethod(.monotone)

                                LineMark(
                                    x: .value("Date", pt.date),
                                    y: .value("Balance", pt.balance),
                                    series: .value("S", "Actual")
                                )
                                .foregroundStyle(Color.primary.opacity(0.82))
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                                .interpolationMethod(.monotone)
                            }
                            ForEach(projPts) { pt in
                                AreaMark(
                                    x: .value("Date", pt.date),
                                    yStart: .value("Floor", yLo),
                                    yEnd: .value("Balance", pt.balance),
                                    series: .value("A", "ExpArea")
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [lineTint.opacity(0.24), lineTint.opacity(0.01)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .interpolationMethod(.monotone)

                                LineMark(
                                    x: .value("Date", pt.date),
                                    y: .value("Balance", pt.balance),
                                    series: .value("S", "Expected")
                                )
                                .foregroundStyle(lineTint)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 2.5]))
                                .interpolationMethod(.monotone)
                            }
                            if let lastPt = projPts.last {
                                PointMark(x: .value("Date", lastPt.date), y: .value("Balance", lastPt.balance))
                                    .symbolSize(28)
                                    .foregroundStyle(lineTint)
                            }
                        }
                        .chartYScale(domain: yLo...yHi)
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .frame(height: 36)
                        .padding(.top, 2)
                    } else {
                        Text("Forecast needs 90 days of history")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        }
    }
}

// MARK: - 2. Net Worth & Accounts (Small / Medium)

struct NetWorthWidget: Widget {
    let kind = "FALAKNetWorthWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    NetWorthWidgetView(entry: entry)
                } else {
                    WidgetSyncEmptyView(title: "Net Worth", symbol: "chart.line.uptrend.xyaxis")
                }
            }
            .falakWidgetBackground()
            .widgetURL(FALAKWidgetRoute.accounts.url)
        }
        .configurationDisplayName("Net Worth")
        .description("Total Net Worth with assets, liabilities, and top account balances.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct NetWorthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot

        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeaderRow(title: "Net Worth", symbol: "chart.line.uptrend.xyaxis", tint: WTheme.cobalt)
                Spacer(minLength: 0)
                Text(FALAKWidgetFormat.money(s.netWorth, s.currency, decimals: abs(s.netWorth) >= 1000 ? 0 : 2))
                    .font(.system(size: 21, weight: .bold).monospacedDigit())
                    .foregroundStyle(s.netWorth < 0 ? WTheme.negative : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Circle().fill(WTheme.positive).frame(width: 5, height: 5)
                        Text(FALAKWidgetFormat.compact(s.totalAssets, s.currency))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    HStack {
                        Circle().fill(WTheme.negative).frame(width: 5, height: 5)
                        Text(FALAKWidgetFormat.compact(s.totalLiabilities, s.currency))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        } else {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeaderRow(title: "Net Worth", symbol: "chart.line.uptrend.xyaxis", tint: WTheme.cobalt)
                    Spacer(minLength: 0)
                    Text(FALAKWidgetFormat.money(s.netWorth, s.currency, decimals: abs(s.netWorth) >= 10000 ? 0 : 2))
                        .font(.system(size: 20, weight: .bold).monospacedDigit())
                        .foregroundStyle(s.netWorth < 0 ? WTheme.negative : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        Label(FALAKWidgetFormat.compact(s.totalAssets, s.currency), systemImage: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(WTheme.positive)
                            .lineLimit(1)
                        Label(FALAKWidgetFormat.compact(s.totalLiabilities, s.currency), systemImage: "arrow.down.right")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(WTheme.negative)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(s.topAccounts.prefix(3)) { acc in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(acc.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Text(acc.kindLabel)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Text(FALAKWidgetFormat.compact(acc.isLiability ? -acc.balance : acc.balance, s.currency))
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                .foregroundStyle(acc.isLiability ? WTheme.negative : .primary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 3. Upcoming Bills & Payments (Small / Medium)

struct UpcomingBillsWidget: Widget {
    let kind = "FALAKUpcomingBillsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    UpcomingBillsWidgetView(entry: entry)
                } else {
                    WidgetSyncEmptyView(title: "Upcoming Bills", symbol: "calendar.badge.clock")
                }
            }
            .falakWidgetBackground()
            .widgetURL(FALAKWidgetRoute.bills.url)
        }
        .configurationDisplayName("Upcoming Bills")
        .description("Next unpaid bills and credit card due dates with countdowns.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct UpcomingBillsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot
        let limit = family == .systemSmall ? 2 : 3

        VStack(alignment: .leading, spacing: 6) {
            WidgetHeaderRow(
                title: "Upcoming Bills",
                symbol: "calendar.badge.clock",
                tint: WTheme.warning,
                trailing: s.upcomingBills.isEmpty ? nil : "\(s.upcomingBills.count)"
            )

            if s.upcomingBills.isEmpty {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(WTheme.positive)
                    Text("All caught up")
                        .font(.system(size: 13, weight: .semibold))
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                ForEach(s.upcomingBills.prefix(limit)) { bill in
                    let label = dueLabel(for: bill.dueDate)
                    let urgent = label == "Overdue" || label == "Today" || label == "Tomorrow"
                    HStack(spacing: 6) {
                        Image(systemName: bill.isCard ? "creditcard.fill" : "doc.text.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(urgent ? WTheme.negative : WTheme.cobalt)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(bill.title)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            Text(label)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(urgent ? WTheme.negative : .secondary)
                        }
                        Spacer(minLength: 4)
                        Text(FALAKWidgetFormat.compact(bill.amount, s.currency))
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 4. Budget Progress (Small / Medium)

struct BudgetsWidget: Widget {
    let kind = "FALAKBudgetsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    BudgetsWidgetView(entry: entry)
                } else {
                    WidgetSyncEmptyView(title: "Budgets", symbol: "chart.bar.fill")
                }
            }
            .falakWidgetBackground()
            .widgetURL(FALAKWidgetRoute.budgets.url)
        }
        .configurationDisplayName("Budget Progress")
        .description("Monthly budget status ring and top category progress bars.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct BudgetsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    private func barColor(_ ratio: Double) -> Color {
        if ratio >= 1.0 { return WTheme.negative }
        if ratio >= 0.8 { return WTheme.warning }
        return WTheme.positive
    }

    var body: some View {
        let s = entry.snapshot
        let overallRatio = s.totalBudgetLimit > 0 ? s.totalBudgetSpent / s.totalBudgetLimit : 0
        let remaining = s.totalBudgetLimit - s.totalBudgetSpent

        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeaderRow(title: "Budgets", symbol: "chart.bar.fill", tint: WTheme.cobalt)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Gauge(value: min(1, max(0, overallRatio))) {
                        EmptyView()
                    } currentValueLabel: {
                        Text("\(Int((overallRatio * 100).rounded()))%")
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(barColor(overallRatio))
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(remaining >= 0 ? "Left" : "Over")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(FALAKWidgetFormat.compact(abs(remaining), s.currency))
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(remaining < 0 ? WTheme.negative : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 0)
                Text("\(FALAKWidgetFormat.compact(s.totalBudgetSpent, s.currency)) / \(FALAKWidgetFormat.compact(s.totalBudgetLimit, s.currency))")
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeaderRow(
                    title: "Budget Progress",
                    symbol: "chart.bar.fill",
                    tint: WTheme.cobalt,
                    trailing: remaining >= 0
                        ? "\(FALAKWidgetFormat.compact(remaining, s.currency)) left"
                        : "\(FALAKWidgetFormat.compact(abs(remaining), s.currency)) over"
                )
                if s.topBudgets.isEmpty {
                    Spacer(minLength: 0)
                    Text("No budgets configured yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                    ForEach(s.topBudgets.prefix(3)) { b in
                        let c = barColor(b.ratio)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(b.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Spacer()
                                Text("\(Int((b.ratio * 100).rounded()))%")
                                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                                    .foregroundStyle(c)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.10))
                                    Capsule()
                                        .fill(c)
                                        .frame(width: max(4, geo.size.width * min(1, max(0, b.ratio))))
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - 5. Buy Now? Quick Check (Interactive Small / Medium)

struct BuyNowWidget: Widget {
    let kind = "FALAKBuyNowWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    BuyNowWidgetView(entry: entry)
                } else {
                    WidgetSyncEmptyView(title: "Buy Now?", symbol: "cart.badge.questionmark")
                }
            }
            .falakWidgetBackground()
            .widgetURL(FALAKWidgetRoute.timeMachine.url)
        }
        .configurationDisplayName("Buy Now? Quick Check")
        .description("Interactive calculator to test a purchase against your cycle forecast.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct BuyNowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot
        let test = entry.buyNowTestAmount
        let result = s.evaluateBuyNow(amount: test)
        let tint = test > 0.005 ? WTheme.statusColor(result.status) : WTheme.positive

        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 5) {
                WidgetHeaderRow(title: "Buy Now?", symbol: "cart.badge.questionmark", tint: WTheme.cobalt)
                if test > 0.005 {
                    Text(FALAKWidgetFormat.compact(test, s.currency))
                        .font(.system(size: 18, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                    WidgetStatusPill(text: result.title, color: tint)
                } else {
                    Text("Max Safe")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Text(FALAKWidgetFormat.compact(s.maxSafePurchase, s.currency))
                        .font(.system(size: 19, weight: .bold).monospacedDigit())
                        .foregroundStyle(WTheme.positive)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button(intent: AdjustBuyNowTestIntent(delta: 10)) {
                        Text("+10")
                            .font(.system(size: 10, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(WTheme.cobalt.opacity(0.18), in: Capsule())
                            .foregroundStyle(WTheme.cobalt)
                    }
                    .buttonStyle(.plain)
                    Button(intent: ResetBuyNowTestIntent()) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                WidgetHeaderRow(
                    title: "Buy Now? Quick Check",
                    symbol: "cart.badge.questionmark",
                    tint: WTheme.cobalt,
                    trailing: "Max \(FALAKWidgetFormat.compact(s.maxSafePurchase, s.currency))"
                )

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(test > 0.005 ? "Testing purchase" : "Tap an amount to test")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(FALAKWidgetFormat.money(test, s.currency, decimals: 2))
                            .font(.system(size: 22, weight: .bold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Spacer()
                    if test > 0.005 {
                        VStack(alignment: .trailing, spacing: 2) {
                            WidgetStatusPill(text: result.title, color: tint)
                            Text("After: \(FALAKWidgetFormat.compact(result.expectedAfter, s.currency))")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(result.expectedAfter < 0 ? WTheme.negative : .secondary)
                        }
                    } else {
                        WidgetStatusPill(text: "\(s.daysUntilPayday)d left", color: WTheme.cobalt)
                    }
                }

                HStack(spacing: 6) {
                    ForEach([5.0, 10.0, 25.0], id: \.self) { step in
                        Button(intent: AdjustBuyNowTestIntent(delta: step)) {
                            Text("+\(Int(step))")
                                .font(.system(size: 11, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(WTheme.cobalt.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .foregroundStyle(WTheme.cobalt)
                        }
                        .buttonStyle(.plain)
                    }
                    Button(intent: ResetBuyNowTestIntent()) {
                        Text("Reset")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - 6. Wishlist Watch (Small / Medium)

struct WishlistWidget: Widget {
    let kind = "FALAKWishlistWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    WishlistWidgetView(entry: entry)
                } else {
                    WidgetSyncEmptyView(title: "Wishlist", symbol: "heart.text.square.fill")
                }
            }
            .falakWidgetBackground()
            .widgetURL(FALAKWidgetRoute.wishlist.url)
        }
        .configurationDisplayName("Wishlist Watch")
        .description("Top priority wishlist item with live price drop and Buy Now? verdict.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct WishlistWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot

        VStack(alignment: .leading, spacing: 6) {
            WidgetHeaderRow(title: "Wishlist", symbol: "heart.text.square.fill", tint: WTheme.teal)

            if let item = s.topWishlistItem {
                let tint = WTheme.statusColor(item.verdictStatus)
                Spacer(minLength: 0)
                Text(item.name)
                    .font(.system(size: family == .systemSmall ? 14 : 16, weight: .bold))
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(FALAKWidgetFormat.money(item.currentPrice, s.currency, decimals: 2))
                        .font(.system(size: family == .systemSmall ? 17 : 20, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if item.priceDropPercent >= 1 {
                        Text("−\(Int(item.priceDropPercent.rounded()))%")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(WTheme.positive)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    WidgetStatusPill(text: item.verdictTitle, color: tint)
                    if family == .systemMedium, let target = item.targetPrice, target > 0 {
                        Text("Target \(FALAKWidgetFormat.compact(target, s.currency))")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            } else {
                Spacer(minLength: 0)
                Text("Add a wishlist item")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 7. Insights & Alerts Summary (Small / Medium)

struct AlertsWidget: Widget {
    let kind = "FALAKAlertsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    AlertsWidgetView(entry: entry)
                } else {
                    WidgetSyncEmptyView(title: "Alerts", symbol: "bell.badge.fill")
                }
            }
            .falakWidgetBackground()
            .widgetURL(FALAKWidgetRoute.alerts.url)
        }
        .configurationDisplayName("Insights & Alerts")
        .description("Unread alert count and top urgent financial risk or reminder.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct AlertsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let a = entry.snapshot.alertSummary
        let tint = a.totalCount == 0 ? WTheme.positive : WTheme.statusColor(a.topStatus)

        VStack(alignment: .leading, spacing: 6) {
            WidgetHeaderRow(
                title: "Alerts",
                symbol: "bell.badge.fill",
                tint: tint,
                trailing: a.unreadCount > 0 ? "\(a.unreadCount) unread" : "Clear"
            )
            Spacer(minLength: 0)
            if let title = a.topTitle {
                HStack(spacing: 6) {
                    Image(systemName: WTheme.statusSymbol(a.topStatus))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: family == .systemSmall ? 13 : 15, weight: .bold))
                        .lineLimit(family == .systemSmall ? 2 : 1)
                }
                if let msg = a.topMessage {
                    Text(msg)
                        .font(.system(size: family == .systemSmall ? 10 : 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(family == .systemSmall ? 2 : 2)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(WTheme.positive)
                    Text("You're all caught up")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            Spacer(minLength: 0)
            if family == .systemMedium {
                HStack {
                    WidgetStatusPill(text: a.unreadCount > 0 ? "\(a.unreadCount) unread" : "All read", color: tint)
                    Spacer()
                    Text("\(a.totalCount) active")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - 8. Quick Actions (Small)

struct QuickActionsWidget: Widget {
    let kind = "FALAKQuickActionsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { _ in
            QuickActionsWidgetView()
                .falakWidgetBackground()
        }
        .configurationDisplayName("Quick Actions")
        .description("One-tap shortcuts to log transactions or open Time Machine.")
        .supportedFamilies([.systemSmall])
    }
}

private struct QuickActionsWidgetView: View {
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                actionTile("Expense", symbol: "minus.circle.fill", color: WTheme.negative, url: FALAKWidgetRoute.addExpense.url)
                actionTile("Income", symbol: "plus.circle.fill", color: WTheme.positive, url: FALAKWidgetRoute.addIncome.url)
            }
            HStack(spacing: 8) {
                actionTile("Forecast", symbol: "clock.arrow.2.circlepath", color: WTheme.cobalt, url: FALAKWidgetRoute.timeMachine.url)
                actionTile("Alerts", symbol: "bell.badge.fill", color: WTheme.warning, url: FALAKWidgetRoute.alerts.url)
            }
        }
    }

    private func actionTile(_ title: String, symbol: String, color: Color, url: URL?) -> some View {
        Link(destination: url ?? URL(string: "falak://home")!) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
