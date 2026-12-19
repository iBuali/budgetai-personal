import SwiftUI
import WidgetKit

@main
struct FALAKWidgetsBundle: WidgetBundle {
    var body: some Widget {
        // Home Screen Widgets (1–8)
        SafeToSpendWidget()
        NetWorthWidget()
        UpcomingBillsWidget()
        BudgetsWidget()
        BuyNowWidget()
        WishlistWidget()
        AlertsWidget()
        QuickActionsWidget()

        // Lock Screen Widgets (9–11)
        LockSafeGaugeWidget()
        LockNextBillWidget()
        LockNetWorthWidget()
    }
}
