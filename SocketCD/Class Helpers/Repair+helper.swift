//
//  Repair+helper.swift
//  SocketCD
//
//  Created by Justin Risner on 3/14/24.
//

import CoreData

extension Repair {
    var distanceUnit: DistanceUnits {
        vehicle?.distanceUnit ?? AppSettingsStore.shared.distanceUnit
    }

    
    var date: Date {
        get { serviceLog?.date ?? date_ ?? Date() }
        set { date_ = newValue }
    }
    
    var name: String {
        get { name_ ?? "" }
        set { name_ = newValue }
    }

    var odometer: Int {
        get { serviceLog?.odometer ?? Int(odometer_) }
        set { odometer_ = Int64(newValue) }
    }

    var cost: Double? {
        get { serviceLog?.cost ?? cost_ }
        set { cost_ = newValue ?? 0 }
    }
    
    var note: String {
        get { serviceLog?.note ?? note_ ?? "" }
        set { note_ = newValue }
    }
    
    var sortedPhotosArray: [Photo] {
        if let serviceLog { return serviceLog.sortedPhotosArray }
        let set = photos as? Set<Photo> ?? []
        
        return set.sorted {
            $0.timeStamp < $1.timeStamp
        }
    }

    var sortedDocumentsArray: [AttachedDocument] {
        if let serviceLog { return serviceLog.sortedDocumentsArray }
        let set = documents as? Set<AttachedDocument> ?? []
        return set.sorted { $0.timeStamp < $1.timeStamp }
    }
    
}

extension RepairCategory {
    var name: String {
        get { name_ ?? "" }
        set { name_ = newValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
