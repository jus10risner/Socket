//
//  Vehicle+helper.swift
//  SocketCD
//
//  Created by Justin Risner on 3/13/24.
//

import CoreData
import SwiftUI

extension Vehicle {
    
    var name: String {
        get { name_ ?? "" }
        set { name_ = newValue }
    }
    
    var odometer: Int {
        get { Int(odometer_) }
        set { odometer_ = Int64(newValue) }
    }

    var lastOdometerLogAt: Date? {
        get { lastOdometerLogAt_ }
        set { lastOdometerLogAt_ = newValue }
    }

    func recordOdometerActivity(at date: Date = .now) {
        lastOdometerLogAt = date
    }

    var distanceUnit: DistanceUnits {
        get { DistanceUnits(rawValue: distanceUnit_ ?? "") ?? AppSettingsStore.shared.distanceUnit }
        set { distanceUnit_ = newValue.rawValue }
    }

    var volumeUnit: VolumeUnits {
        get { VolumeUnits(rawValue: volumeUnit_ ?? "") ?? AppSettingsStore.shared.volumeUnit }
        set { volumeUnit_ = newValue.rawValue }
    }

    var fuelEconomyUnit: FuelEconomyUnits {
        get { FuelEconomyUnits(rawValue: fuelEconomyUnit_ ?? "") ?? AppSettingsStore.shared.fuelEconomyUnit }
        set { fuelEconomyUnit_ = newValue.rawValue }
    }

    var colorComponents: [CGFloat]? {
        get {
            (colorComponents_ as? [NSNumber])?.map { CGFloat(truncating: $0) }
        }
        set {
            colorComponents_ = newValue?.map { NSNumber(value: Double($0)) } as NSArray?
        }
    }
    
    var backgroundColor: Color {
        if let colorComponents {
            return Color(.sRGB, red: colorComponents[0], green: colorComponents[1], blue: colorComponents[2], opacity: colorComponents[3])
        } else {
            return Color.socketPurple
        }
    }
    
    var sortedCustomInfoArray: [CustomInfo] {
        let set = customInfo as? Set<CustomInfo> ?? []
        
        return set.sorted {
            $0.label < $1.label
        }
    }
    
    var sortedRepairsArray: [Repair] {
        let set = repairs as? Set<Repair> ?? []
        
        return set.sorted {
            $0.date > $1.date
        }
    }
    
    var sortedFillupsArray: [Fillup] {
        let set = fillups as? Set<Fillup> ?? []
        
        return set.sorted {
            $0.date > $1.date
        }
    }
    
    // Returns an array of services, sorted by the order in which they are due (normalized by estimated days until due); uses name and id as fallbacks, if due dates are equal
    var sortedServicesArray: [Service] {
        let set = services as? Set<Service> ?? []
        
        return set.sorted { s1, s2 in
            switch (s1.estimatedDaysUntilDue(currentOdometer: odometer),
                    s2.estimatedDaysUntilDue(currentOdometer: odometer)) {
            case let (d1?, d2?):
                if d1 != d2 {
                    return d1 < d2
                } else if s1.name != s2.name {
                    return s1.name < s2.name
                } else {
                    return s1.id < s2.id
                }
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            case (nil, nil):
                if s1.name != s2.name {
                    return s1.name < s2.name
                } else {
                    return s1.id < s2.id
                }
            }
        }
    }

    
    // Returns all service records and repairs for this vehicle, sorted by date (most recent first)
    var serviceAndRepairTimeline: [VehicleExportRecord] {
        let servicesSet = services as? Set<Service> ?? []
        var entries: [VehicleExportRecord] = []

        // Collect all ServiceLogs from the service records
        let logsSet: Set<ServiceLog> = Set(
            servicesSet
                .flatMap(\.serviceHistoryRecordsArray)
                .compactMap { $0.serviceLog }
        )

        for log in logsSet.union(sortedRepairsArray.compactMap(\.serviceLog)) where !log.isBaseline {
            entries.append(
                VehicleExportRecord(
                    date: Calendar.current.startOfDay(for: log.date),
                    odometer: log.odometer,
                    type: .serviceLog(log)
                )
            )
        }

        // Add legacy ServiceRecords (not in a ServiceLog)
        let legacyRecords = servicesSet
            .flatMap(\.serviceHistoryRecordsArray)
            .filter { $0.serviceLog == nil }

        for record in legacyRecords {
            entries.append(
                VehicleExportRecord(
                    date: Calendar.current.startOfDay(for: record.date),
                    odometer: record.odometer,
                    type: .serviceRecord(record)
                )
            )
        }

        // Add Repairs
        let repairsSet = repairs as? Set<Repair> ?? []
        for repair in repairsSet where repair.serviceLog == nil {
            entries.append(
                VehicleExportRecord(
                    date: Calendar.current.startOfDay(for: repair.date),
                    odometer: repair.odometer,
                    type: .repair(repair)
                )
            )
        }

        // Sort by date descending, then odometer descending
        return entries.sorted {
            if $0.date != $1.date {
                return $0.date > $1.date
            } else {
                return $0.odometer > $1.odometer
            }
        }
    }
    
    // MARK: - CRUD Methods
    
    @discardableResult
    func updateAndSave(draftVehicle: DraftVehicle) -> Bool {
        guard let context = managedObjectContext else { return false }
        let colorComponents = UIColor(draftVehicle.selectedColor).cgColor.components
        let originalDisplayedOdometer = odometer
        let convertedOdometer = Int(MeasurementConverter.distance(
            fromKilometers: MeasurementConverter.kilometers(
                from: Double(originalDisplayedOdometer),
                unit: draftVehicle.legacyDistanceUnit
            ),
            unit: draftVehicle.distanceUnit
        ).rounded())
        let expectedUneditedOdometer = draftVehicle.convertDistanceValues ? convertedOdometer : originalDisplayedOdometer
        let odometerWasEdited = draftVehicle.odometer != expectedUneditedOdometer
        
        self.name = draftVehicle.name
        if draftVehicle.shouldMigrateMeasurements {
            convertMeasurements(
                from: draftVehicle.legacyDistanceUnit,
                volumeUnit: draftVehicle.legacyVolumeUnit,
                to: draftVehicle.convertDistanceValues ? draftVehicle.distanceUnit : draftVehicle.legacyDistanceUnit,
                targetVolumeUnit: draftVehicle.convertVolumeValues ? draftVehicle.volumeUnit : draftVehicle.legacyVolumeUnit
            )
            distanceUnit = draftVehicle.distanceUnit
            volumeUnit = draftVehicle.volumeUnit
            fuelEconomyUnit = draftVehicle.fuelEconomyUnit
        }
        if odometerWasEdited, let odometer = draftVehicle.odometer {
            self.odometer = odometer
            recordOdometerActivity()
        }
        self.colorComponents = colorComponents
        self.photo = draftVehicle.photo
        
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            print("⚠️ Failed to save vehicle: \(error.localizedDescription)")
            return false
        }
    }

    private func convertMeasurements(
        from sourceDistance: DistanceUnits,
        volumeUnit sourceVolume: VolumeUnits,
        to targetDistance: DistanceUnits,
        targetVolumeUnit targetVolume: VolumeUnits
    ) {
        func convertDistance(_ value: Int64) -> Int64 {
            let kilometers = MeasurementConverter.kilometers(from: Double(value), unit: sourceDistance)
            return Int64(MeasurementConverter.distance(fromKilometers: kilometers, unit: targetDistance).rounded())
        }

        if sourceDistance != targetDistance {
            odometer_ = convertDistance(odometer_)
            for fillup in fillups as? Set<Fillup> ?? [] {
                fillup.odometer_ = convertDistance(fillup.odometer_)
            }
            var convertedLogs = Set<NSManagedObjectID>()
            for repair in repairs as? Set<Repair> ?? [] {
                repair.odometer_ = convertDistance(repair.odometer_)
                if let log = repair.serviceLog, convertedLogs.insert(log.objectID).inserted {
                    log.odometer_ = convertDistance(log.odometer_)
                }
            }
            for service in services as? Set<Service> ?? [] {
                service.distanceInterval_ = convertDistance(service.distanceInterval_)
                if service.lastScheduledNotificationOdometer_ != 0 {
                    service.lastScheduledNotificationOdometer_ = convertDistance(service.lastScheduledNotificationOdometer_)
                }
                for record in service.serviceRecords as? Set<ServiceRecord> ?? [] {
                    let oldReading = record.odometer_
                    record.odometer_ = convertDistance(oldReading)
                    if let log = record.serviceLog, convertedLogs.insert(log.objectID).inserted {
                        let manual = log.isBaseline && log.odometer_ > oldReading
                        let converted = convertDistance(log.odometer_)
                        log.odometer_ = manual ? max(converted, record.odometer_ + 1) : converted
                    }
                }
            }
        }

        if sourceVolume != targetVolume {
            for fillup in fillups as? Set<Fillup> ?? [] {
                let liters = MeasurementConverter.liters(from: fillup.volume_, unit: sourceVolume)
                fillup.volume_ = MeasurementConverter.volume(fromLiters: liters, unit: targetVolume)
                let pricePerLiter = MeasurementConverter.pricePerLiter(from: fillup.pricePerUnit_, unit: sourceVolume)
                fillup.pricePerUnit_ = MeasurementConverter.pricePerDisplayedUnit(fromPricePerLiter: pricePerLiter, unit: targetVolume)
            }
        }
    }
    
    func addNewFillup(draftFillup: DraftFillup) {
        let context = DataController.shared.container.viewContext
        let newFillup = Fillup(context: context)
        newFillup.vehicle = self
        newFillup.id = UUID()
        newFillup.date = draftFillup.date
        newFillup.odometer = draftFillup.odometer ?? 0
        newFillup.volume = draftFillup.volume ?? 0
        newFillup.pricePerUnit = draftFillup.fillupCostPerUnit
        newFillup.fillType = draftFillup.fillType
        newFillup.note = draftFillup.note
        newFillup.photos = NSSet(array: draftFillup.photos)
        newFillup.documents = NSSet(array: draftFillup.documents)
        if draftFillup.odometer != nil {
            recordOdometerActivity()
        }
        
        if let odometer = draftFillup.odometer, odometer > self.odometer {
            self.odometer = odometer
//            self.updateAllServiceNotifications()
        }
        
        try? context.save()
    }
    
    func addNewInfo(draftCustomInfo: DraftCustomInfo) {
        let context = DataController.shared.container.viewContext
        let newCustomInfo = CustomInfo(context: context)
        newCustomInfo.vehicle = self
        newCustomInfo.id = UUID()
        newCustomInfo.label = draftCustomInfo.label
        newCustomInfo.detail = draftCustomInfo.detail
        newCustomInfo.note = draftCustomInfo.note
        newCustomInfo.photos = NSSet(array: draftCustomInfo.photos)
        newCustomInfo.documents = NSSet(array: draftCustomInfo.documents)
        
        try? context.save()
    }
}
