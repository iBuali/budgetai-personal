import AppIntents
import Foundation
import SwiftData

/// Run from a Shortcuts "Message received" automation to import bank SMS alerts automatically.
struct AddBankSMSIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Bank SMS"
    static let description = IntentDescription("Reads a bank SMS alert and adds the transaction to FALAK with an automatic category and real-time location.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Message", inputOptions: String.IntentInputOptions(multiline: true))
    var message: String

    @Parameter(
        title: "Sender (Optional)",
        description: "In Shortcuts, set this to Shortcut Input → Sender so the bank sender ID or phone number is fetched from the SMS."
    )
    var sender: String?

    @Parameter(
        title: "Location (Optional)",
        description: "In Shortcuts, pass 'Current Location' from a 'Get Current Location' action to automatically capture where the purchase occurred."
    )
    var location: String?

    @Parameter(
        title: "Latitude (Optional)",
        description: "GPS latitude from Shortcuts 'Get Current Location'."
    )
    var latitude: Double?

    @Parameter(
        title: "Longitude (Optional)",
        description: "GPS longitude from Shortcuts 'Get Current Location'."
    )
    var longitude: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$message) from \(\.$sender) at \(\.$location) to FALAK")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let resolvedSender = SMSParser.extractSenderOrPhone(in: message, explicitSender: sender)
        let outcome = await SMSImporter.importText(
            message,
            context: DataStore.shared.mainContext,
            forceApprove: false,
            accountID: nil,
            sender: resolvedSender,
            manualBank: nil,
            location: location,
            latitude: latitude,
            longitude: longitude,
            autoCaptureLocation: true,
            fastBackgroundMode: true
        )
        return .result(dialog: IntentDialog(stringLiteral: outcome.message))
    }
}

/// Run from an iOS Shortcuts automation or Shortcut workflow to import a bank app notification.
struct AddBankNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Bank Notification"
    static let description = IntentDescription("Reads a banking app notification and enriches or records the transaction in FALAK without duplicating SMS alerts.")
    static let openAppWhenRun: Bool = false

    @Parameter(
        title: "Notification Title (Optional)",
        description: "Title of the banking app notification (used to help identify bank name, card, or transaction type)."
    )
    var notificationTitle: String?

    @Parameter(title: "Notification Body", inputOptions: String.IntentInputOptions(multiline: true))
    var notificationBody: String

    @Parameter(
        title: "Source App Identifier (Optional)",
        description: "Bundle ID or app name of the banking app (e.g. BBK, BisB, NBB, BenefitPay)."
    )
    var sourceAppIdentifier: String?

    @Parameter(
        title: "Received Date (Optional)",
        description: "Timestamp when the notification arrived."
    )
    var receivedDate: Date?

    @Parameter(
        title: "Location (Optional)",
        description: "Optional place name from Shortcuts 'Get Current Location'."
    )
    var location: String?

    @Parameter(title: "Latitude (Optional)")
    var latitude: Double?

    @Parameter(title: "Longitude (Optional)")
    var longitude: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$notificationBody) (\(\.$notificationTitle)) from \(\.$sourceAppIdentifier) to FALAK")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let hasExplicitLocation = (location?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            || latitude != nil
            || longitude != nil
        let input = TransactionCaptureInput(
            source: .bankNotification,
            title: notificationTitle,
            body: notificationBody,
            sourceAppIdentifier: sourceAppIdentifier,
            receivedDate: receivedDate,
            location: location,
            latitude: latitude,
            longitude: longitude,
            autoCaptureLocation: hasExplicitLocation,
            fastBackgroundMode: true
        )
        let outcome = await SMSImporter.importCapture(input, context: DataStore.shared.mainContext)
        return .result(dialog: IntentDialog(stringLiteral: outcome.message))
    }
}

struct BudgetShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddBankSMSIntent(),
            phrases: [
                "Add bank SMS to \(.applicationName)",
                "Import bank message in \(.applicationName)",
                "Add bank transaction at current location in \(.applicationName)"
            ],
            shortTitle: "Add Bank SMS",
            systemImageName: "message.badge.filled.fill"
        )
        AppShortcut(
            intent: AddBankNotificationIntent(),
            phrases: [
                "Add bank notification to \(.applicationName)",
                "Import banking alert in \(.applicationName)"
            ],
            shortTitle: "Add Bank Notification",
            systemImageName: "app.badge.fill"
        )
    }
}
