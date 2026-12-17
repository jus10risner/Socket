//
//  ServiceRecord+helper.swift
//  SocketCD
//
//  Created by Justin Risner on 3/14/24.
//

import Foundation

extension ServiceRecord {
    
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
    
    // MARK: - Effective values (prefers serviceLog values, but falls back to serviceRecord values for older entries)
    var effectiveDate: Date {
        serviceLog?.date ?? date
    }
    
    var effectiveOdometer: Int {
        serviceLog?.odometer ?? odometer
    }
}
