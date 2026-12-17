//
//  VehicleTests.swift
//  SocketCDTests
//
//  Created by Justin Risner on 2/23/26.
//

import CoreData
import PDFKit
import Testing
@testable import SocketCD

@Suite("Vehicle Tests")
@MainActor
struct VehicleTests {
    @Test func `Empty store has no vehicles by default` () throws {
        // Given
        let controller = TestDataController()
        let context = controller.container.viewContext
        
        // When
        let vehicles = try context.fetch(Vehicle.fetchRequest())
        
        // Then
        #expect(vehicles.count == 0, "Expected zero vehicles in a fresh in-memory store, found \(vehicles.count)")
    }
    
    @Test func `Saving a Vehicle persists it to the context` () {
        // Given
        let controller = TestDataController()
        let context = controller.container.viewContext
        
        // When
        let vehicle = Vehicle(context: context)
        vehicle.name = "Test"
        vehicle.odometer = 12345
        
        do {
            try context.save()
        } catch let error {
            print( "Error saving context: \(error)")
        }
        
        // Then
        do {
            let vehicles = try context.fetch(Vehicle.fetchRequest())
            #expect(vehicles.count == 1)
        } catch let error {
            print("Error fetching vehicles: \(error)")
        }
    }

    @Test func `Recording odometer activity stores the actual log time`() throws {
        let controller = TestDataController()
        let context = controller.container.viewContext
        let vehicle = Vehicle(context: context)
        let logTime = Date(timeIntervalSinceReferenceDate: 123_456)

        vehicle.recordOdometerActivity(at: logTime)
        try context.save()

        let savedVehicle = try #require(
            context.fetch(Vehicle.fetchRequest()).first
        )
        #expect(savedVehicle.lastOdometerLogAt == logTime)
    }

    @Test func `Baseline is excluded without hiding later service records or exports`() {
        let controller = TestDataController()
        let context = controller.container.viewContext
        let vehicle = Vehicle(context: context)
        let service = Service(context: context)
        service.vehicle = vehicle

        let baselineLog = ServiceLog(context: context)
        baselineLog.id = UUID()
        baselineLog.date = Date(timeIntervalSinceReferenceDate: 100)
        baselineLog.isBaseline = true

        let baselineRecord = ServiceRecord(context: context)
        baselineRecord.id = UUID()
        baselineRecord.date = baselineLog.date
        baselineRecord.service = service
        baselineRecord.serviceLog = baselineLog

        let firstVisibleLog = ServiceLog(context: context)
        firstVisibleLog.id = UUID()
        firstVisibleLog.date = Date(timeIntervalSinceReferenceDate: 200)

        let firstVisibleRecord = ServiceRecord(context: context)
        firstVisibleRecord.id = UUID()
        firstVisibleRecord.date = firstVisibleLog.date
        firstVisibleRecord.service = service
        firstVisibleRecord.serviceLog = firstVisibleLog

        let secondVisibleLog = ServiceLog(context: context)
        secondVisibleLog.id = UUID()
        secondVisibleLog.date = Date(timeIntervalSinceReferenceDate: 300)

        let secondVisibleRecord = ServiceRecord(context: context)
        secondVisibleRecord.id = UUID()
        secondVisibleRecord.date = secondVisibleLog.date
        secondVisibleRecord.service = service
        secondVisibleRecord.serviceLog = secondVisibleLog

        #expect(service.serviceHistoryRecordsArray == [secondVisibleRecord, firstVisibleRecord])
        #expect(vehicle.serviceAndRepairTimeline.count == 2)
        #expect(Set(vehicle.serviceAndRepairTimeline.map(\.id)) == Set([firstVisibleLog, secondVisibleLog].compactMap(\.id)))
    }
}

@Suite("Service visits", .serialized)
@MainActor
struct VisitTests {
    @Test func failedSavePreservesPendingWork() throws {
        final class FailingContext: NSManagedObjectContext, @unchecked Sendable {
            override func save() throws { throw CocoaError(.fileWriteOutOfSpace) }
        }

        let controller = TestDataController()
        let context = FailingContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = controller.container.persistentStoreCoordinator
        let vehicle = Vehicle(context: context)
        vehicle.name = "Unsaved change"
        vehicle.odometer = 100
        let draft = DraftVisit(vehicle: vehicle, startingRepair: true)
        draft.repairs[0].name = "Wheel"
        draft.odometer = 500
        let photo = Photo(context: context)
        draft.photos = [photo]

        #expect(throws: CocoaError.self) {
            try VisitWriter.save(draft, for: vehicle, in: context)
        }
        #expect(vehicle.name == "Unsaved change")
        #expect(vehicle.odometer == 100)
        #expect(vehicle.sortedRepairsArray.isEmpty)
        #expect(photo.serviceLog == nil)
        #expect(photo.managedObjectContext === context)
        #expect(draft.photos == [photo])
        #expect(context.undoManager == nil)
    }

    @Test func mixedVisitRoundTrip() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.id = UUID()
        let draft = DraftVisit(vehicle: vehicle)
        let choice = try #require(draft.choices.first)
        draft.selectedServiceIDs.insert(choice.id)
        draft.odometer = 12000
        draft.cost = 321
        draft.note = "One receipt"
        var first = VisitRepair()
        first.name = "Bearing"
        var second = VisitRepair()
        second.name = "Window"
        draft.repairs = [first, second]
        try VisitWriter.save(draft, for: vehicle, in: context)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)
        #expect(vehicle.odometer == 12000)
        let repair = try #require(vehicle.sortedRepairsArray.first)
        let log = try #require(repair.serviceLog)
        #expect(log.itemCount == 3)
        #expect(repair.note == "One receipt")
        let report = try #require(PDFExporter.export(vehicle: vehicle, options: PDFExportOptions()))
        let text = try #require(PDFDocument(url: report)?.string)
        #expect(text.contains(choice.name))
        #expect(text.contains("Bearing"))
        #expect(text.contains("Window"))
        #expect(text.components(separatedBy: "One receipt").count == 2)
        #expect(text.components(separatedBy: 321.0.asCurrency()).count == 2)
        #expect(log.vehicle == vehicle)
        let id = try #require(log.id)
        let documents = try CSVExporter.documents(vehicle: vehicle, options: CSVExportOptions())
        let csv = documents.map(\.contents).joined()
        #expect(csv.components(separatedBy: id.uuidString).count == 4)
        #expect(csv.components(separatedBy: 321.0.asCurrency()).count == 2)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)

        let edit = DraftVisit(vehicle: vehicle, repair: repair)
        #expect(edit.odometer == 12000)
        edit.cost = 400
        edit.repairs.removeLast()
        try VisitWriter.save(edit, for: vehicle, in: context)
        #expect(log.itemCount == 2)
        #expect(repair.cost == 400)
        #expect(repair.serviceLog?.id == id)
        let conversion = DraftVehicle(vehicle: vehicle)
        conversion.setDistanceUnit(vehicle.distanceUnit == .miles ? .kilometers : .miles)
        vehicle.updateAndSave(draftVehicle: conversion)
        #expect(log.odometer != 12000)
        #expect(log.odometer == vehicle.odometer)
        #expect(log.odometer == repair.odometer)
        let service = try #require(vehicle.sortedServicesArray.first)
        context.deleteWithVisitCleanup(service)
        try context.save()
        #expect(log.itemCount == 1)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)
        context.deleteWithVisitCleanup(repair)
        try context.save()
        #expect(try context.count(for: ServiceLog.fetchRequest()) == 0)
    }

    @Test(arguments: [true, false])
    func setupAndFirstCompletion(baseline: Bool) throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        let draft = DraftVisit(vehicle: vehicle)
        var choice = try #require(draft.choices.first)
        if baseline {
            choice.firstOdometer = 5000
            choice.setDueIn(6, unit: .month, from: .now)
            try VisitWriter.setup([choice], for: vehicle)
        } else {
            // Legacy services without a first completion are still selectable.
            let old = Service(context: context)
            old.vehicle = vehicle
            old.name = choice.name
            old.applyIntervals(choice)
        }
        #expect(vehicle.serviceAndRepairTimeline.isEmpty)
        let service = try #require(vehicle.sortedServicesArray.first)
        #expect(service.hasStartingRecord == baseline)
        let completion = DraftVisit(vehicle: vehicle, preselectedServices: [service])
        completion.odometer = 6000
        try VisitWriter.save(completion, for: vehicle, in: context)
        #expect(service.sortedServiceRecordsArray.count == 1)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)
        #expect(try context.count(for: ServiceLog.fetchRequest()) == 1)
    }

    @Test func standaloneRepairAndLegacyPromotion() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        let draft = DraftVisit(vehicle: vehicle, startingRepair: true)
        draft.odometer = 1000
        draft.repairs[0].name = "Window"
        try VisitWriter.save(draft, for: vehicle, in: context)
        #expect(vehicle.sortedServicesArray.isEmpty)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)
        let legacy = Repair(context: context)
        legacy.vehicle = vehicle
        legacy.name = "Latch"
        legacy.odometer = 1000
        legacy.date = draft.date
        let photo = Photo(context: context)
        photo.repair = legacy
        try context.save()
        let edit = DraftVisit(vehicle: vehicle, repair: legacy)
        try VisitWriter.save(edit, for: vehicle, in: context)
        #expect(legacy.id != nil)
        #expect(legacy.serviceLog?.sortedPhotosArray == [photo])
        #expect(photo.repair == nil)
        #expect(vehicle.serviceAndRepairTimeline.count == 2)
    }
}

extension VisitTests {
    @Test func migrateV2Store() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("vehicle.sqlite")
        let bundle = Bundle(for: Vehicle.self)
        let modelURL = try #require(bundle.url(forResource: "SocketDataModel", withExtension: "momd"))
        let old = try #require(NSManagedObjectModel(contentsOf: modelURL.appendingPathComponent("SocketDataModel_V2.mom")))
        let source = NSPersistentStoreCoordinator(managedObjectModel: old)
        let store = try source.addPersistentStore(type: .sqlite, at: url)
        let original = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        original.persistentStoreCoordinator = source
        try original.performAndWait {
            let vehicle = NSEntityDescription.insertNewObject(forEntityName: "Vehicle", into: original)
            let repair = NSEntityDescription.insertNewObject(forEntityName: "Repair", into: original)
            repair.setValue("Strut", forKey: "name_")
            repair.setValue(vehicle, forKey: "vehicle")
            let service = NSEntityDescription.insertNewObject(forEntityName: "Service", into: original)
            service.setValue("Oil", forKey: "name_")
            service.setValue(vehicle, forKey: "vehicle")
            let record = NSEntityDescription.insertNewObject(forEntityName: "ServiceRecord", into: original)
            record.setValue(service, forKey: "service")
            let log = NSEntityDescription.insertNewObject(forEntityName: "ServiceLog", into: original)
            record.setValue(log, forKey: "serviceLog")
            try original.save()
            original.reset()
        }
        try source.remove(store)
        let current = try #require(NSManagedObjectModel(contentsOf: modelURL))
        let destination = NSPersistentStoreCoordinator(managedObjectModel: current)
        let migrated = try destination.addPersistentStore(type: .sqlite, at: url, options: [
            NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true
        ])
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = destination
        try context.performAndWait {
            let vehicle = try #require(context.fetch(Vehicle.fetchRequest()).first)
            #expect(Set(vehicle.serviceAndRepairTimeline.map(\.displayName)) == ["Oil", "Strut"])
            context.reset()
        }
        try destination.remove(migrated)
    }
}

extension VisitTests {
    @Test func discardDraftAndRemoveWholeVisit() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        let service = Service(context: context)
        service.vehicle = vehicle
        service.name = "Oil"
        service.distanceInterval = 3000
        try context.save()
        let draft = DraftVisit(vehicle: vehicle, preselectedServices: [service])
        draft.choices[0].distance = 5000
        draft.photos = [Photo(context: context)]
        draft.documents = [AttachedDocument(context: context)]
        draft.discardPendingAttachments()
        try context.save()
        #expect(service.distanceInterval == 3000)
        #expect(try context.count(for: Photo.fetchRequest()) == 0)
        #expect(try context.count(for: AttachedDocument.fetchRequest()) == 0)

        let work = DraftVisit(vehicle: vehicle, preselectedServices: [service], startingRepair: true)
        work.repairs[0].name = "Wheel"
        work.odometer = 2000
        work.photos = [Photo(context: context)]
        try VisitWriter.save(work, for: vehicle, in: context)
        work.discardPendingAttachments()
        #expect(service.id != nil)
        let log = try #require(vehicle.sortedRepairsArray.first?.serviceLog)
        #expect(log.sortedPhotosArray.count == 1)
        context.deleteWithVisitCleanup(log)
        try context.save()
        #expect(vehicle.serviceAndRepairTimeline.isEmpty)
        #expect(vehicle.sortedServicesArray.count == 1)
        #expect(try context.count(for: Photo.fetchRequest()) == 0)
    }
}

extension VisitTests {
    @Test func scheduleManualTargetsAndComplete() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.odometer = 9000
        let calendar = Calendar.current
        let start = try #require(calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        let target = try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: 31)))
        var manual = DraftService("Oil", distance: 5000, time: 1)
        manual.firstDate = target
        manual.firstOdometer = 10000
        var automatic = DraftService("Rotation", distance: 7500, time: 6)
        automatic.firstOdometer = 16500
        automatic.setDueIn(6, unit: .month, from: start)
        try VisitWriter.setup([manual, automatic], for: vehicle, startingOn: start)
        let oil = try #require(vehicle.sortedServicesArray.first { $0.id == manual.id })
        let rotation = try #require(vehicle.sortedServicesArray.first { $0.id == automatic.id })
        #expect(vehicle.odometer == 9000)
        #expect(vehicle.serviceAndRepairTimeline.isEmpty)
        #expect(oil.dateDue == target)
        #expect(oil.odometerDue == 10000)
        #expect(rotation.odometerDue == 16500)
        #expect(rotation.dateDue == calendar.date(byAdding: .month, value: 6, to: start))

        var edited = DraftService(oil)
        edited.distance = 4000
        edited.time = 2
        oil.updateAndSave(draftService: edited)
        #expect(oil.dateDue == target)
        #expect(oil.odometerDue == 10000)
        let completion = DraftVisit(vehicle: vehicle, preselectedServices: [oil])
        #expect(completion.odometer == nil)
        #expect(!completion.canBeSaved)
        completion.date = target
        completion.odometer = 10500
        try VisitWriter.save(completion, for: vehicle, in: context)
        #expect(oil.dateDue == calendar.date(byAdding: .month, value: 2, to: target))
        #expect(oil.odometerDue == 14500)
        #expect(oil.sortedServiceRecordsArray.count == 1)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)
    }

    @Test func scheduleExistingAndReconcileIntervals() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        let service = Service(context: context)
        service.name = "Existing"
        service.vehicle = vehicle
        service.distanceInterval = 1000
        let draft = DraftVisit(vehicle: vehicle, preselectedServices: [service])
        #expect(draft.schedules.count == 1)
        draft.choices[0].firstOdometer = 1000
        try VisitWriter.setup(draft.schedules, for: vehicle)
        #expect(vehicle.sortedServicesArray.count == 1)
        #expect(draft.schedules.isEmpty)
        #expect(service.dateDue == nil)
        let record = try #require(service.sortedServiceRecordsArray.first)
        let oldKey = NotificationManager.maintenanceCycleID(for: record)
        var edit = DraftService(service)
        edit.distance = 2500
        service.updateAndSave(draftService: edit)
        #expect(service.odometerDue == 1000)
        #expect(NotificationManager.maintenanceCycleID(for: record) == oldKey)
        // Older automatic baselines store identical readings on the record and log.
        record.serviceLog?.odometer = record.odometer
        #expect(service.odometerDue == 2500)
        #expect(NotificationManager.maintenanceCycleID(for: record) != oldKey)
        #expect(throws: CocoaError.self) { try VisitWriter.setup([edit], for: vehicle) }
    }

    @Test func validateAndConvertFirstTargets() throws {
        let controller = TestDataController()
        let vehicle = Vehicle(context: controller.context)
        vehicle.distanceUnit = .kilometers
        vehicle.odometer = 1
        let start = Date.now
        var draft = DraftService("Coolant", distance: 5000, time: 6)
        draft.firstDate = start
        #expect(!draft.canStart(date: start, odometer: 1))
        draft.setDueIn(6, unit: .month, from: start)
        draft.firstOdometer = 1
        #expect(!draft.canStart(date: start, odometer: 1))
        draft.firstOdometer = 2
        try VisitWriter.setup([draft], for: vehicle, startingOn: start)
        let service = try #require(vehicle.sortedServicesArray.first)
        let conversion = DraftVehicle(vehicle: vehicle)
        conversion.setDistanceUnit(.miles)
        vehicle.updateAndSave(draftVehicle: conversion)
        #expect(service.odometerDue == vehicle.odometer + 1)
        var edit = DraftService(service)
        edit.distance = nil
        service.updateAndSave(draftService: edit)
        #expect(service.odometerDue == nil)
        edit.distance = 500
        service.updateAndSave(draftService: edit)
        #expect(service.odometerDue == vehicle.odometer + 500)
    }

    @Test func customDraftAndCategoryPersistence() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        let draft = DraftVisit(vehicle: vehicle, startingRepair: true)
        let custom = DraftService("Custom", time: 1, months: false)
        draft.choices.append(custom)
        draft.selectedServiceIDs.insert(custom.id)
        draft.repairs[0].name = "Wheel"
        let category = try RepairCategoryMaintenance.add(" Wheel ", in: context)
        draft.repairs[0].category = category
        #expect(try RepairCategoryMaintenance.add("wheel", in: context) == category)
        draft.scheduling = true
        #expect(draft.schedules.count == 1)
        draft.scheduling = false
        #expect(draft.repairs.first?.category == category)
        #expect(vehicle.sortedServicesArray.isEmpty)
        #expect(try context.count(for: RepairCategory.fetchRequest()) == 1)
        #expect(draft.odometer == nil)
        #expect(!draft.canBeSaved)
        draft.odometer = 1000
        try VisitWriter.save(draft, for: vehicle, in: context)
        #expect(vehicle.sortedServicesArray.first?.odometerDue == nil)
        #expect(vehicle.sortedRepairsArray.first?.category == category)
        #expect(vehicle.serviceAndRepairTimeline.count == 1)
    }
}

extension VisitTests {
    @Test func scheduleOffsetsFollowExactTargets() throws {
        var service = DraftService("Oil", distance: 5000, time: 6)
        let calendar = Calendar.current
        let start = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        service.prepareSchedule(from: start, odometer: 83000)
        service.setDistanceOffset(4000, from: 83000)
        #expect(service.firstOdometer == 87000)
        service.selectReading(82000)
        #expect(service.distanceOffset(from: 83000) == 0)
        service.setDistanceOffset(nil, from: 83000)
        #expect(service.firstOdometer == nil)
        service.setDueIn(1, unit: .month, from: start)
        let february = try #require(calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        #expect(service.firstDate == february)
        service.selectDate(february, from: start)
        #expect(service.dueUnit == .month && service.dueIn == 1)
        let anniversary = try #require(calendar.date(byAdding: .year, value: 2, to: start))
        service.selectDate(anniversary, from: start)
        #expect(service.dueUnit == .year && service.dueIn == 2)
        service.setDueIn(10, unit: .day, from: start)
        #expect(service.firstDate == calendar.date(byAdding: .day, value: 10, to: start))
        service.setDueIn(nil, unit: .day, from: start)
        #expect(service.firstDate == nil)
    }

    @Test func firstTargetsUseIntervalOrRelativeDistance() {
        let start = Date.now
        var belt = DraftService("Timing Belt", distance: 105000, time: 10, months: false)
        belt.prepareSchedule(from: start, odometer: 83000)
        #expect(belt.firstOdometer == 105000)
        #expect(belt.distanceOffset(from: 83000) == 22000)
        #expect(belt.firstDate == Calendar.current.date(byAdding: .year, value: 10, to: start))
        #expect(belt.dueIn == 10 && belt.dueUnit == .year)

        var rotation = DraftService("Rotation", distance: 7500, time: 12)
        rotation.prepareSchedule(from: start, odometer: 7500)
        #expect(rotation.firstOdometer == 15000)
        #expect(rotation.distanceOffset(from: 7500) == 7500)
        rotation.prepareSchedule(from: start, odometer: 83000)
        #expect(rotation.firstOdometer == 90500)
        rotation.setDistanceOffset(3000, from: 83000)
        rotation.setDistanceOffset(1234, from: 83000)
        #expect(rotation.firstOdometer == 84234)
        rotation.selectReading(89000)
        rotation.selectDate(start.addingTimeInterval(86400), from: start)
        rotation.prepareSchedule(from: start, odometer: 83000)
        #expect(rotation.firstOdometer == 89000)
        #expect(rotation.distanceOffset(from: 83000) == 6000)
        #expect(rotation.dueIn == 1 && rotation.dueUnit == .day)
        #expect(rotation.firstDate == start.addingTimeInterval(86400))
    }

    @Test func firstDueShortcutIsIndependentOfRecurrence() throws {
        let calendar = Calendar.current
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17)))
        var draft = DraftService("Timing Belt", distance: 105000, time: 10, months: false)
        #expect(draft.firstDate == nil)
        #expect(draft.firstOdometer == nil)
        draft.firstOdometer = 105000
        #expect(!draft.canStart(date: start, odometer: 83000))
        draft.setDueIn(5, unit: .month, from: start)
        #expect(draft.firstDate == calendar.date(byAdding: .month, value: 5, to: start))
        draft.setDueIn(5, unit: .year, from: start)
        #expect(draft.firstDate == calendar.date(byAdding: .year, value: 5, to: start))
        let adjusted = try #require(calendar.date(from: DateComponents(year: 2031, month: 12, day: 20)))
        draft.selectDate(adjusted, from: start)
        #expect(draft.dueUnit == .day && draft.dueIn == calendar.dateComponents([.day], from: start, to: adjusted).day)
        #expect(draft.firstDate == adjusted)
        #expect(draft.canStart(date: start, odometer: 83000))
        #expect(draft.time == 10 && !draft.months)
        draft.firstOdometer = nil
        #expect(!draft.canStart(date: start, odometer: 83000))
    }
}
