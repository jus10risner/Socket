//
//  ServiceLog+helper.swift
//  SocketCD
//
//  Created by Justin Risner on 9/8/25.
//

import CoreData

extension ServiceLog {
    
    var date: Date {
        get { date_ ?? Date() }
        set { date_ = newValue }
    }
    
    var odometer: Int {
        get { Int(odometer_) }
        set { odometer_ = Int64(newValue) }
    }
    
    var cost: Double? {
        get { cost_ }
        set { cost_ = newValue ?? 0}
    }
    
    var note: String {
        get { note_ ?? "" }
        set { note_ = newValue }
    }
    
    var sortedPhotosArray: [Photo] {
        let set = photos as? Set<Photo> ?? []
        
        return set.sorted {
            $0.timeStamp < $1.timeStamp
        }
    }

    var sortedDocumentsArray: [AttachedDocument] {
        let set = documents as? Set<AttachedDocument> ?? []
        return set.sorted { $0.timeStamp < $1.timeStamp }
    }
    
    var sortedServicesArray: [Service] {
        let recordsSet = records as? Set<ServiceRecord> ?? []
        
        return recordsSet.compactMap { $0.service }.sorted { $0.name < $1.name }
    }
    
    var sortedRepairs: [Repair] {
        (repairs as? Set<Repair> ?? []).sorted { $0.name < $1.name }
    }

    var itemCount: Int { (records?.count ?? 0) + (repairs?.count ?? 0) }

    var workDescription: String {
        (sortedServicesArray.map(\.name) + sortedRepairs.map(\.name)).joined(separator: ", ")
    }
}

@MainActor
enum VisitWriter {
    static func setup(_ schedules: [DraftService], for vehicle: Vehicle, startingOn start: Date = .now) throws {
        guard let context = vehicle.managedObjectContext, !schedules.isEmpty,
              schedules.allSatisfy({ ($0.isNew || $0.source?.vehicle == vehicle)
                  && $0.canStart(date: start, odometer: vehicle.odometer) }) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        try context.saveVisitChanges {
            for draft in schedules {
                let service = schedule(draft, for: vehicle, in: context)
                let log = ServiceLog(context: context)
                log.id = UUID()
                log.vehicle = vehicle
                log.isBaseline = true
                log.date = start
                log.odometer = vehicle.odometer
                addRecord(service, to: log, in: context)

                // Only the baseline log holds explicit targets. Its record keeps the original start.
                if service.timeInterval > 0, let date = draft.firstDate { log.date = date }
                if service.distanceInterval > 0, let reading = draft.firstOdometer { log.odometer = reading }
            }
        }
    }

    static func save(_ draft: DraftVisit, for vehicle: Vehicle, in context: NSManagedObjectContext) throws {
        guard vehicle.managedObjectContext === context, draft.canBeSaved,
              draft.selected.allSatisfy({ $0.isNew || $0.source?.vehicle == vehicle }) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        guard draft.record?.service?.vehicle == nil || draft.record?.service?.vehicle == vehicle,
              draft.repair == nil || draft.repair?.vehicle == vehicle,
              draft.repairs.allSatisfy({ item in
                  (item.source == nil || item.source?.vehicle == vehicle) &&
                  (item.category == nil || item.category?.managedObjectContext === context)
              }) else { throw CocoaError(.validationRelationshipDeniedDelete) }
        try context.saveVisitChanges {
            let services = draft.selected.map { schedule($0, for: vehicle, in: context) }
            writeVisit(draft, vehicle: vehicle, services: services, context: context)
        }
    }

    private static func schedule(_ draft: DraftService, for vehicle: Vehicle, in context: NSManagedObjectContext) -> Service {
        let service = draft.source ?? Service(context: context)
        if service.id == nil { service.id = draft.id }
        if draft.isNew {
            service.vehicle = vehicle
            service.name = draft.name
            service.note = draft.note
            service.distanceBasedNotificationIdentifier = UUID().uuidString
            service.timeBasedNotificationIdentifier = UUID().uuidString
        }
        service.applyIntervals(draft)
        return service
    }

    private static func addRecord(_ service: Service, to log: ServiceLog, in context: NSManagedObjectContext) {
        let record = ServiceRecord(context: context)
        record.id = UUID()
        record.service = service
        record.serviceLog = log
        record.date = log.date
        record.odometer = log.odometer
    }

    private static func transferAttachments(from photos: [Photo], documents: [AttachedDocument], to log: ServiceLog) {
        log.photos = NSSet(array: photos)
        log.documents = NSSet(array: documents)
    }

    private static func writeVisit(_ draft: DraftVisit, vehicle: Vehicle, services: [Service],
                                   context: NSManagedObjectContext) {
        let log = draft.record?.serviceLog ?? draft.repair?.serviceLog ?? ServiceLog(context: context)
        if log.id == nil { log.id = UUID() }
        log.vehicle = vehicle
        log.date = draft.date
        log.odometer = draft.odometer ?? 0
        log.cost = draft.cost
        log.note = draft.note

        // Transfer legacy ownership before deleting or unlinking any work item.
        if let record = draft.record, record.serviceLog == nil {
            transferAttachments(from: record.sortedPhotosArray, documents: record.sortedDocumentsArray, to: log)
            record.photos = nil
            record.documents = nil
            record.serviceLog = log
        }
        if let repair = draft.repair, repair.serviceLog == nil {
            transferAttachments(from: repair.sortedPhotosArray, documents: repair.sortedDocumentsArray, to: log)
            repair.photos = nil
            repair.documents = nil
            repair.serviceLog = log
        }
        for photo in log.sortedPhotosArray where !draft.photos.contains(photo) { context.delete(photo) }
        for document in log.sortedDocumentsArray where !draft.documents.contains(document) { context.delete(document) }
        log.photos = NSSet(array: draft.photos)
        log.documents = NSSet(array: draft.documents)

        let records = log.records as? Set<ServiceRecord> ?? []
        for record in records {
            guard let service = record.service, services.contains(service) else {
                context.delete(record)
                continue
            }
            if record.id == nil { record.id = UUID() }
            record.date = log.date
            record.odometer = log.odometer
        }
        for service in services {
            for baseline in service.sortedServiceRecordsArray where baseline.serviceLog?.isBaseline == true {
                if let parent = baseline.serviceLog { context.delete(parent) }
                context.delete(baseline)
            }
            if !records.contains(where: { $0.service == service }) {
                addRecord(service, to: log, in: context)
            }
        }

        let existing = log.sortedRepairs
        for repair in existing where !draft.repairs.contains(where: { $0.source == repair }) {
            context.delete(repair)
        }
        for item in draft.repairs {
            let repair = item.source ?? Repair(context: context)
            repair.id = item.id
            repair.vehicle = vehicle
            repair.serviceLog = log
            repair.name = item.name
            repair.category = item.category?.isArchived == true ? nil : item.category
            // Preserve the repair list's Core Data sort key.
            repair.date = log.date
            repair.odometer = log.odometer
        }
        if log.odometer > vehicle.odometer { vehicle.odometer = log.odometer }
        vehicle.recordOdometerActivity()
    }
}

extension NSManagedObjectContext {
    @MainActor fileprivate func saveVisitChanges(_ changes: () -> Void) throws {
        // Keep pending attachments and unrelated view-context edits intact on failure.
        processPendingChanges()
        let previous = undoManager
        let undo = UndoManager()
        undo.groupsByEvent = false
        undoManager = undo
        defer { undoManager = previous }
        undo.beginUndoGrouping()
        changes()
        processPendingChanges()
        undo.endUndoGrouping()
        do {
            try save()
        } catch {
            undo.undo()
            throw error
        }
    }

    func deleteWithVisitCleanup(_ object: NSManagedObject) {
        var logs = Set<ServiceLog>()
        if let record = object as? ServiceRecord, let log = record.serviceLog { logs.insert(log) }
        if let repair = object as? Repair, let log = repair.serviceLog { logs.insert(log) }
        if let service = object as? Service {
            logs.formUnion(service.sortedServiceRecordsArray.compactMap(\.serviceLog))
        }
        if let vehicle = object as? Vehicle {
            logs.formUnion(vehicle.sortedServicesArray.flatMap(\.sortedServiceRecordsArray).compactMap(\.serviceLog))
        }
        if let log = object as? ServiceLog {
            (log.records as? Set<ServiceRecord> ?? []).forEach(delete)
            log.sortedRepairs.forEach(delete)
        }
        delete(object)
        processPendingChanges()
        for log in logs where !log.isDeleted && log.itemCount == 0 { delete(log) }
    }
}
