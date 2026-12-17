import CoreData
import Observation

struct VisitRepair: Identifiable {
    let id: UUID
    let source: Repair?
    var name: String
    var category: RepairCategory?

    init(_ repair: Repair? = nil) {
        source = repair
        id = repair?.id ?? UUID()
        name = repair?.name ?? ""
        category = repair?.category
    }
}

@Observable final class DraftVisit {
    var scheduling = false
    var date = Date.now
    var odometer: Int?
    var cost: Double?
    var note = ""
    var photos: [Photo] = [] {
        didSet { discardUnowned(oldValue.filter { !photos.contains($0) }) }
    }
    var documents: [AttachedDocument] = [] {
        didSet { discardUnowned(oldValue.filter { !documents.contains($0) }) }
    }

    // The attachment picker inserts objects before the visit is saved.
    var hasPendingAttachments: Bool {
        photos.contains { $0.serviceLog == nil && $0.repair == nil && $0.serviceRecord == nil }
            || documents.contains { $0.serviceLog == nil && $0.repair == nil && $0.serviceRecord == nil }
    }

    func discardPendingAttachments() {
        discardUnowned(photos)
        discardUnowned(documents)
    }

    private func discardUnowned(_ items: [NSManagedObject]) {
        for item in items where item.managedObjectContext != nil && !item.isDeleted {
            let relationships = item.entity.relationshipsByName.keys
            if relationships.allSatisfy({ item.value(forKey: $0) == nil }) {
                item.managedObjectContext?.delete(item)
            }
        }
    }
    var selectedServiceIDs: Set<UUID> = []
    var choices: [DraftService] = []
    var repairs: [VisitRepair] = []
    let record: ServiceRecord?
    let repair: Repair?

    init(vehicle: Vehicle? = nil, record: ServiceRecord? = nil, repair: Repair? = nil,
         preselectedServices: [Service] = [], startingRepair: Bool = false) {
        self.record = record
        self.repair = repair
        if let vehicle { choices = DraftService.options(for: vehicle) }
        let log = record?.serviceLog ?? repair?.serviceLog
        let services = log?.sortedServicesArray ?? record?.service.map { [$0] } ?? preselectedServices
        selectedServiceIDs = Set(choices.compactMap { choice in
            guard let source = choice.source, services.contains(source) else { return nil }
            return choice.id
        })
        repairs = (log?.sortedRepairs ?? []).filter { $0 != repair }.map { VisitRepair($0) }
        if startingRepair || repair != nil { repairs.insert(VisitRepair(repair), at: 0) }
        date = log?.date ?? record?.date ?? repair?.date ?? .now
        odometer = log?.odometer ?? record?.odometer ?? repair?.odometer
        cost = log?.cost ?? record?.cost ?? repair?.cost
        note = log?.note ?? record?.note ?? repair?.note ?? ""
        photos = log?.sortedPhotosArray ?? record?.sortedPhotosArray ?? repair?.sortedPhotosArray ?? []
        documents = log?.sortedDocumentsArray ?? record?.sortedDocumentsArray ?? repair?.sortedDocumentsArray ?? []
    }

    var selected: [DraftService] { choices.filter { selectedServiceIDs.contains($0.id) } }
    var schedules: [DraftService] { selected.filter(\.canSchedule) }
    var validSelection: Bool { selected.count == selectedServiceIDs.count && selected.allSatisfy(\.valid) }
    var canBeSaved: Bool {
        (odometer ?? -1) >= 0 && validSelection && (!selected.isEmpty || !repairs.isEmpty)
            && repairs.allSatisfy { !$0.name.isBlank }
    }
}
