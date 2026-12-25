import AppIntents
import Foundation
import SwiftData

// MARK: - Durable FIFO Queue for Rapid Back-to-Back SMS & Notifications

struct PendingBankCaptureItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case sms
        case notification
    }

    let id: UUID
    let kind: Kind
    let body: String
    let title: String?
    let sourceAppIdentifier: String?
    let sender: String?
    let receivedDate: Date?
    let location: String?
    let latitude: Double?
    let longitude: Double?
    let enqueuedAt: Date
    var attempts: Int

    init(
        id: UUID = UUID(),
        kind: Kind,
        body: String,
        title: String? = nil,
        sourceAppIdentifier: String? = nil,
        sender: String? = nil,
        receivedDate: Date? = nil,
        location: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        enqueuedAt: Date = Date(),
        attempts: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.body = body
        self.title = title
        self.sourceAppIdentifier = sourceAppIdentifier
        self.sender = sender
        self.receivedDate = receivedDate
        self.location = location
        self.latitude = latitude
        self.longitude = longitude
        self.enqueuedAt = enqueuedAt
        self.attempts = attempts
    }
}

/// Persists every incoming Shortcut SMS/notification to UserDefaults *before* any async work,
/// then drains them strictly one-by-one (FIFO) on MainActor so rapid back-to-back alerts
/// never interleave on SwiftData's ModelContext or get lost if iOS interrupts a background intent.
@MainActor
final class BankSMSInboxQueue {
    static let shared = BankSMSInboxQueue()

    private let storageKey = "falak.pendingBankCaptureQueue.v1"
    private let defaults = UserDefaults.standard
    private let maxAttempts = 3

    private var isDraining = false
    private var completedOutcomes: [UUID: SMSImportOutcome] = [:]
    private var completedOrder: [UUID] = []
    private var waiters: [UUID: [CheckedContinuation<Void, Never>]] = [:]

    private init() {}

    var pendingCount: Int {
        loadQueue().count
    }

    func enqueue(_ item: PendingBankCaptureItem) {
        var queue = loadQueue()
        let trimmedBody = item.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return }

        // Only skip if the exact same message is *already waiting* in the queue right now
        // (never skip distinct bill payments even if they have the same amount and timestamp).
        let isAlreadyQueued = queue.contains { existing in
            existing.kind == item.kind
                && existing.body.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedBody
                && (existing.sender ?? "") == (item.sender ?? "")
                && (existing.title ?? "") == (item.title ?? "")
        }
        guard !isAlreadyQueued else { return }

        queue.append(item)
        saveQueue(queue)
    }

    @discardableResult
    func drain(context: ModelContext, waitForItemID: UUID? = nil) async -> SMSImportOutcome? {
        if isDraining {
            if let waitForItemID {
                if let ready = completedOutcomes[waitForItemID] {
                    return ready
                }
                if loadQueue().contains(where: { $0.id == waitForItemID }) {
                    await withCheckedContinuation { cont in
                        waiters[waitForItemID, default: []].append(cont)
                    }
                    return completedOutcomes[waitForItemID]
                }
            }
            return nil
        }

        isDraining = true
        defer {
            isDraining = false
            // Safety: resume any remaining waiters so no caller ever hangs
            let leftover = waiters
            waiters.removeAll()
            for (_, conts) in leftover {
                for cont in conts { cont.resume() }
            }
        }

        while true {
            var queue = loadQueue()
            guard let next = queue.first else { break }

            // Increment attempt count on disk before running so a crash/kill can never loop forever.
            queue[0].attempts += 1
            saveQueue(queue)

            let outcome: SMSImportOutcome
            switch next.kind {
            case .sms:
                outcome = await SMSImporter.importText(
                    next.body,
                    context: context,
                    forceApprove: false,
                    accountID: nil,
                    sender: next.sender,
                    manualBank: nil,
                    location: next.location,
                    latitude: next.latitude,
                    longitude: next.longitude,
                    autoCaptureLocation: true,
                    fastBackgroundMode: true
                )
            case .notification:
                let hasExplicitLocation = (next.location?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    || next.latitude != nil
                    || next.longitude != nil
                let input = TransactionCaptureInput(
                    source: .bankNotification,
                    title: next.title,
                    body: next.body,
                    sourceAppIdentifier: next.sourceAppIdentifier,
                    receivedDate: next.receivedDate ?? next.enqueuedAt,
                    location: next.location,
                    latitude: next.latitude,
                    longitude: next.longitude,
                    autoCaptureLocation: hasExplicitLocation,
                    fastBackgroundMode: true
                )
                outcome = await SMSImporter.importCapture(input, context: context)
            }

            // Re-load queue to preserve any new SMS enqueued while this item was importing.
            var updatedQueue = loadQueue()
            if let idx = updatedQueue.firstIndex(where: { $0.id == next.id }) {
                if outcome.transaction != nil || updatedQueue[idx].attempts >= maxAttempts || isFinalNonTransaction(outcome) {
                    updatedQueue.remove(at: idx)
                    saveQueue(updatedQueue)
                }
            }

            recordOutcome(outcome, for: next.id)
            if let itemWaiters = waiters.removeValue(forKey: next.id) {
                for cont in itemWaiters { cont.resume() }
            }

            // Let SwiftData and UI settle cleanly between rapid back-to-back messages.
            await Task.yield()
        }

        if let waitForItemID {
            return completedOutcomes[waitForItemID]
        }
        return nil
    }

    private func isFinalNonTransaction(_ outcome: SMSImportOutcome) -> Bool {
        let lower = outcome.message.lowercased()
        return lower.contains("skipped")
            || lower.contains("ignored")
            || lower.contains("no transaction found")
            || lower.contains("empty")
            || lower.contains("statement")
            || lower.contains("promotional")
            || lower.contains("advertisement")
            || lower.contains("otp")
    }

    private func recordOutcome(_ outcome: SMSImportOutcome, for id: UUID) {
        completedOutcomes[id] = outcome
        completedOrder.append(id)
        if completedOrder.count > 25 {
            let old = completedOrder.removeFirst()
            completedOutcomes.removeValue(forKey: old)
        }
    }

    private func loadQueue() -> [PendingBankCaptureItem] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([PendingBankCaptureItem].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveQueue(_ queue: [PendingBankCaptureItem]) {
        if queue.isEmpty {
            defaults.removeObject(forKey: storageKey)
        } else if let data = try? JSONEncoder().encode(queue) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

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
        let item = PendingBankCaptureItem(
            kind: .sms,
            body: message,
            sender: resolvedSender,
            location: location,
            latitude: latitude,
            longitude: longitude
        )
        BankSMSInboxQueue.shared.enqueue(item)
        let outcome = await BankSMSInboxQueue.shared.drain(context: DataStore.shared.mainContext, waitForItemID: item.id)
        return .result(dialog: IntentDialog(stringLiteral: outcome?.message ?? "Queued bank SMS for import."))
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
        let item = PendingBankCaptureItem(
            kind: .notification,
            body: notificationBody,
            title: notificationTitle,
            sourceAppIdentifier: sourceAppIdentifier,
            receivedDate: receivedDate,
            location: location,
            latitude: latitude,
            longitude: longitude
        )
        BankSMSInboxQueue.shared.enqueue(item)
        let outcome = await BankSMSInboxQueue.shared.drain(context: DataStore.shared.mainContext, waitForItemID: item.id)
        return .result(dialog: IntentDialog(stringLiteral: outcome?.message ?? "Queued bank notification for import."))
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
