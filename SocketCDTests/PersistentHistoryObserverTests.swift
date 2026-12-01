import CoreData
import Foundation
import Testing
@testable import SocketCD

@MainActor
struct PersistentHistoryObserverTests {
    @Test func mergesBackgroundDeletionWithoutDiscardingDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let container = NSPersistentContainer(name: "SocketDataModel")
        let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("Test.sqlite"))
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }

        let viewContext = container.viewContext
        let vehicle = Vehicle(context: viewContext)
        vehicle.id = UUID()
        vehicle.name = "Original"
        let draft = Vehicle(context: viewContext)
        draft.id = UUID()
        draft.name = "Saved"
        try viewContext.save()
        let deletedID = vehicle.objectID
        draft.name = "Unsaved edit"

        let observer = PersistentHistoryObserver(container: container)
        let writer = container.newBackgroundContext()
        try await writer.perform {
            let object = try writer.existingObject(with: deletedID)
            writer.delete(object)
            try writer.save()
        }
        observer.processHistory()

        for _ in 0..<100 where !vehicle.isDeleted {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(vehicle.isDeleted)
        #expect(draft.name == "Unsaved edit")
        #expect(viewContext.hasChanges)
        withExtendedLifetime(observer) {}
    }
}
