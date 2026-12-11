import SwiftUI
import CoreData
import CloudKit

@MainActor
final class CloudKitSyncMonitor: ObservableObject {
    static let shared = CloudKitSyncMonitor(
        container: DataController.shared.container,
        storeLoadStartedAt: DataController.shared.storeLoadStartedAt
    )

    @Published private(set) var isSyncing = false
    @Published private(set) var isCheckingForVehicles = false
    @Published private(set) var accountStatus: CKAccountStatus?
    @Published private(set) var lastImport: Date?
    @Published private(set) var lastExport: Date?
    @Published private(set) var hasRecentError = false

    private let container: NSPersistentCloudKitContainer
    private let storeLoadStartedAt: Date
    private var activeEvents: [UUID: NSPersistentCloudKitContainer.EventType] = [:]
    private var completedEvents: [NSPersistentCloudKitContainer.EventType: (date: Date, succeeded: Bool)] = [:]
    private var observationTask: Task<Void, Never>?
    private var accountObservationTask: Task<Void, Never>?

    init(container: NSPersistentCloudKitContainer, storeLoadStartedAt: Date) {
        self.container = container
        self.storeLoadStartedAt = storeLoadStartedAt
        observationTask = Task { [weak self, container] in
            for await notification in NotificationCenter.default.notifications(
                named: NSPersistentCloudKitContainer.eventChangedNotification,
                object: container
            ) {
                guard let event = notification.userInfo?[
                    NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                ] as? NSPersistentCloudKitContainer.Event else { continue }
                self?.receive(event)
            }
        }
        accountObservationTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged) {
                await self?.refreshAccountStatus()
            }
        }
        refreshHistory()
        Task { await refreshAccountStatus() }
    }

    deinit {
        observationTask?.cancel()
        accountObservationTask?.cancel()
    }

    func refreshAccountStatus() async {
        do {
            accountStatus = try await CKContainer(identifier: "iCloud.risner.justin.SocketCD").accountStatus()
        } catch {
            accountStatus = .couldNotDetermine
        }
    }

    func refreshHistory() {
        let request = NSPersistentCloudKitContainerEventRequest.fetchEvents(after: Date.distantPast)
        do {
            let result = try container.viewContext.execute(request) as? NSPersistentCloudKitContainerEventResult
            let events = result?.result as? [NSPersistentCloudKitContainer.Event] ?? []
            // Recover events that began before observation, skipping unfinished events from earlier launches.
            for event in events where event.endDate != nil || event.startDate >= storeLoadStartedAt {
                receive(event)
            }
        } catch {
            // Event history may not be available; dates remain unknown.
        }
    }

    private func receive(_ event: NSPersistentCloudKitContainer.Event) {
        if event.endDate == nil {
            activeEvents[event.identifier] = event.type
        } else {
            activeEvents.removeValue(forKey: event.identifier)
        }

        let syncing = !activeEvents.isEmpty
        if isSyncing != syncing { isSyncing = syncing }

        let checkingForVehicles = activeEvents.values.contains(.setup) || activeEvents.values.contains(.import)
        if isCheckingForVehicles != checkingForVehicles { isCheckingForVehicles = checkingForVehicles }

        guard let endDate = event.endDate else { return }

        if completedEvents[event.type].map({ endDate > $0.date }) ?? true {
            completedEvents[event.type] = (endDate, event.succeeded)
            hasRecentError = completedEvents.values.contains { !$0.succeeded }
        }
        guard event.succeeded else { return }
        switch event.type {
        case .import:
            if lastImport.map({ endDate > $0 }) ?? true { lastImport = endDate }
        case .export:
            if lastExport.map({ endDate > $0 }) ?? true { lastExport = endDate }
        default:
            break
        }
    }
}
