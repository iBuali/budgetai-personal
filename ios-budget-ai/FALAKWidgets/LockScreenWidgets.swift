import Foundation
import SwiftUI
import WidgetKit

// MARK: - 9. Lock Screen Safe / Day Gauge (Circular / Rectangular / Inline)

struct LockSafeGaugeWidget: Widget {
    let kind = "FALAKLockSafeGaugeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    LockSafeGaugeWidgetView(entry: entry)
                } else {
                    Text("Open FALAK")
                }
            }
            .containerBackground(.clear, for: .widget)
            .widgetURL(FALAKWidgetRoute.timeMachine.url)
        }
        .configurationDisplayName("Safe / Day Gauge")
        .description("Daily safe spend and payday countdown on your Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct LockSafeGaugeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot
        let ratio = min(1, max(0, s.dailyProgress))
        let days = s.safeDaysLeft > 0 ? s.safeDaysLeft : s.daysUntilPayday

        switch family {
        case .accessoryCircular:
            Gauge(value: ratio) {
                Text("SPENT")
                    .font(.system(size: 6, weight: .bold))
            } currentValueLabel: {
                Text("\(Int(max(0, s.spentToday).rounded()))")
                    .font(.system(size: 12, weight: .bold).monospacedDigit())
            }
            .gaugeStyle(.accessoryCircular)

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Safe Today · \(days)d", systemImage: "clock.arrow.2.circlepath")
                    .font(.system(size: 11, weight: .semibold))
                Text(FALAKWidgetFormat.money(s.remainingToday, s.currency, decimals: 2))
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                Text("Spent \(FALAKWidgetFormat.compact(s.spentToday, s.currency)) of \(FALAKWidgetFormat.compact(s.dailyLimit, s.currency))")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        default:
            Text("Left \(FALAKWidgetFormat.compact(s.remainingToday, s.currency)) · \(days)d")
        }
    }
}

// MARK: - 10. Lock Screen Next Bill Due (Rectangular / Inline)

struct LockNextBillWidget: Widget {
    let kind = "FALAKLockNextBillWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    LockNextBillWidgetView(entry: entry)
                } else {
                    Text("Open FALAK")
                }
            }
            .containerBackground(.clear, for: .widget)
            .widgetURL(FALAKWidgetRoute.bills.url)
        }
        .configurationDisplayName("Next Bill Due")
        .description("Shows your nearest unpaid bill or credit card payment on the Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

private struct LockNextBillWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let bill = entry.snapshot.upcomingBills.first
        let cur = entry.snapshot.currency

        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Next Bill", systemImage: "calendar.badge.clock")
                    .font(.system(size: 11, weight: .semibold))
                if let bill {
                    Text("\(bill.title) · \(dueLabel(for: bill.dueDate))")
                        .font(.system(size: 12, weight: .bold))
                        .lineLimit(1)
                    Text(FALAKWidgetFormat.money(bill.amount, cur, decimals: 2))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                } else {
                    Text("No bills due")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        default:
            if let bill {
                Text("\(bill.title) \(FALAKWidgetFormat.compact(bill.amount, cur)) · \(dueLabel(for: bill.dueDate))")
            } else {
                Text("No bills due")
            }
        }
    }
}

// MARK: - 11. Lock Screen Net Worth (Rectangular / Inline)

struct LockNetWorthWidget: Widget {
    let kind = "FALAKLockNetWorthWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FALAKTimelineProvider()) { entry in
            Group {
                if entry.snapshot.isSynced {
                    LockNetWorthWidgetView(entry: entry)
                } else {
                    Text("Open FALAK")
                }
            }
            .containerBackground(.clear, for: .widget)
            .widgetURL(FALAKWidgetRoute.accounts.url)
        }
        .configurationDisplayName("Net Worth (Lock)")
        .description("Compact Net Worth readout on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

private struct LockNetWorthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FALAKWidgetEntry

    var body: some View {
        let s = entry.snapshot

        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Net Worth", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 11, weight: .semibold))
                Text(FALAKWidgetFormat.money(s.netWorth, s.currency, decimals: abs(s.netWorth) >= 1000 ? 0 : 2))
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                Text("A \(FALAKWidgetFormat.compact(s.totalAssets, s.currency)) · L \(FALAKWidgetFormat.compact(s.totalLiabilities, s.currency))")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        default:
            Text("NW \(FALAKWidgetFormat.money(s.netWorth, s.currency, decimals: 0))")
        }
    }
}
