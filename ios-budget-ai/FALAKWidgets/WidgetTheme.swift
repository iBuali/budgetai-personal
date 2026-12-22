import AppIntents
import Foundation
import SwiftUI
import WidgetKit

// MARK: - Widget Timeline Entry & Provider

struct FALAKWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: FALAKWidgetSnapshot
    let buyNowTestAmount: Double
}

struct FALAKTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> FALAKWidgetEntry {
        FALAKWidgetEntry(date: Date(), snapshot: .placeholder, buyNowTestAmount: 25)
    }

    func getSnapshot(in context: Context, completion: @escaping (FALAKWidgetEntry) -> Void) {
        let snap = context.isPreview ? .placeholder : (FALAKWidgetSnapshot.load() ?? .empty)
        let testAmount = FALAKWidgetGroup.defaults.double(forKey: FALAKWidgetGroup.buyNowTestAmountKey)
        completion(FALAKWidgetEntry(date: Date(), snapshot: snap, buyNowTestAmount: testAmount))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FALAKWidgetEntry>) -> Void) {
        let now = Date()
        // Never show fake placeholder data on a real Home Screen / Lock Screen widget.
        let snap = FALAKWidgetSnapshot.load() ?? .empty
        let testAmount = FALAKWidgetGroup.defaults.double(forKey: FALAKWidgetGroup.buyNowTestAmountKey)
        let entry = FALAKWidgetEntry(date: now, snapshot: snap, buyNowTestAmount: testAmount)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

// MARK: - Interactive AppIntents for Buy Now? Quick Check Widget (#5)

struct AdjustBuyNowTestIntent: AppIntent {
    static var title: LocalizedStringResource = "Adjust Buy Now Test Amount"
    static var description = IntentDescription("Adds an amount to the quick Buy Now? widget calculator.")

    @Parameter(title: "Delta")
    var delta: Double

    init() {
        self.delta = 0
    }

    init(delta: Double) {
        self.delta = delta
    }

    func perform() async throws -> some IntentResult {
        let defaults = FALAKWidgetGroup.defaults
        let current = defaults.double(forKey: FALAKWidgetGroup.buyNowTestAmountKey)
        let next = max(0, current + delta)
        defaults.set(next, forKey: FALAKWidgetGroup.buyNowTestAmountKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "FALAKBuyNowWidget")
        return .result()
    }
}

struct ResetBuyNowTestIntent: AppIntent {
    static var title: LocalizedStringResource = "Reset Buy Now Test Amount"
    static var description = IntentDescription("Resets the Buy Now? widget test amount to zero.")

    init() {}

    func perform() async throws -> some IntentResult {
        FALAKWidgetGroup.defaults.set(0.0, forKey: FALAKWidgetGroup.buyNowTestAmountKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "FALAKBuyNowWidget")
        return .result()
    }
}

// MARK: - Palette & Shared UI Helpers

enum WTheme {
    static let cobalt = Color(red: 0.42, green: 0.34, blue: 0.96)
    static let positive = Color(red: 0.13, green: 0.72, blue: 0.45)
    static let warning = Color(red: 0.95, green: 0.62, blue: 0.12)
    static let negative = Color(red: 0.93, green: 0.28, blue: 0.31)
    static let teal = Color(red: 0.06, green: 0.65, blue: 0.64)

    static let bgDark = Color(red: 0.06, green: 0.06, blue: 0.10)
    static let bgLight = Color(red: 0.97, green: 0.97, blue: 0.99)
    static let cardDark = Color.white.opacity(0.08)
    static let cardLight = Color.black.opacity(0.05)

    static func statusColor(_ status: FALAKWidgetStatus) -> Color {
        switch status {
        case .safe: return positive
        case .caution: return warning
        case .risk: return negative
        }
    }

    static func statusSymbol(_ status: FALAKWidgetStatus) -> String {
        switch status {
        case .safe: return "checkmark.seal.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .risk: return "xmark.octagon.fill"
        }
    }
}

struct WidgetCardBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .containerBackground(for: .widget) {
                if colorScheme == .dark {
                    LinearGradient(
                        colors: [Color(red: 0.08, green: 0.08, blue: 0.14), Color(red: 0.05, green: 0.05, blue: 0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                } else {
                    LinearGradient(
                        colors: [Color.white, Color(red: 0.95, green: 0.96, blue: 0.99)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
    }
}

extension View {
    func falakWidgetBackground() -> some View {
        modifier(WidgetCardBackground())
    }
}

struct WidgetStatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct WidgetHeaderRow: View {
    let title: String
    let symbol: String
    let tint: Color
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

func dueLabel(for date: Date) -> String {
    let cal = Calendar.current
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 0
    if days < 0 { return "Overdue" }
    if days == 0 { return "Today" }
    if days == 1 { return "Tomorrow" }
    return "In \(days)d"
}

struct WidgetSyncEmptyView: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeaderRow(title: title, symbol: symbol, tint: WTheme.cobalt)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WTheme.cobalt)
                Text("Open FALAK to sync")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
            Text("Enable App Group in signer to share live data.")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }
}
