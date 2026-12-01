import CoreData
import Foundation

/// Merges store changes into the view context without resetting unsaved edits.
final class PersistentHistoryObserver {
    private let historyContext: NSManagedObjectContext
    private let viewContext: NSManagedObjectContext
    private let startDate = Date()
    private var lastToken: NSPersistentHistoryToken?
    private var observer: NSObjectProtocol?

    init(container: NSPersistentContainer) {
        historyContext = container.newBackgroundContext()
        viewContext = container.viewContext
        observer = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange,
            object: container.persistentStoreCoordinator,
            queue: nil
        ) { [weak self] _ in
            self?.processHistory()
        }
    }

    func processHistory() {
        historyContext.perform { [weak self] in
            guard let self else { return }
            let request: NSPersistentHistoryChangeRequest
            if let lastToken = self.lastToken {
                request = .fetchHistory(after: lastToken)
            } else {
                request = .fetchHistory(after: self.startDate)
            }

            do {
                let result = try self.historyContext.execute(request) as? NSPersistentHistoryResult
                guard let transactions = result?.result as? [NSPersistentHistoryTransaction],
                      !transactions.isEmpty else { return }

                self.viewContext.performAndWait {
                    for transaction in transactions {
                        self.viewContext.mergeChanges(fromContextDidSave: transaction.objectIDNotification())
                    }
                }
                self.lastToken = transactions.last?.token
            } catch {
                print("Unable to merge persistent history: \(error.localizedDescription)")
            }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
