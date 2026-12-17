//
//  Service+helper.swift
//  SocketCD
//
//  Created by Justin Risner on 3/14/24.
//

import CoreData
import SwiftUI

extension Service {
    
    var name: String {
        get { name_ ?? "" }
        set { name_ = newValue }
    }
    
    var distanceInterval: Int {
        get { Int(distanceInterval_) }
        set { distanceInterval_ = Int64(newValue) }
    }

    var timeInterval: Int {
        get { Int(timeInterval_) }
        set { timeInterval_ = Int64(newValue) }
    }
    
    var monthsInterval: Bool {
        get { monthsInterval_ }
        set { monthsInterval_ = newValue }
    }
    
    var note: String {
        get { note_ ?? "" }
        set { note_ = newValue }
    }
    
    // No longer used, but keeping it here since it exists in CloudKit
    var notificationScheduled: Bool {
        get { notificationScheduled_ }
        set { notificationScheduled_ = newValue }
    }
    
    var distanceBasedNotificationIdentifier: String {
        get { distanceBasedNotificationIdentifier_ ?? "" }
        set { distanceBasedNotificationIdentifier_ = newValue }
    }
    
    var timeBasedNotificationIdentifier: String {
        get { timeBasedNotificationIdentifier_ ?? "" }
        set { timeBasedNotificationIdentifier_ = newValue }
    }
    
    var lastScheduledNotificationDate: Date? {
        get { lastScheduledNotificationDate_ }
        set { lastScheduledNotificationDate_ = newValue }
    }
    
    var lastScheduledNotificationOdometer: Int? {
        get { lastScheduledNotificationOdometer_ == 0 ? nil : Int(lastScheduledNotificationOdometer_) }
        set { lastScheduledNotificationOdometer_ = newValue.map { Int64($0) } ?? 0 }
    }

    var sortedServiceRecordsArray: [ServiceRecord] {
        let set = serviceRecords as? Set<ServiceRecord> ?? []
        
        return set.sorted {
            $0.date > $1.date
        }
    }

    /// Includes custom starting points, which establish due information without visible service history.
    var hasStartingRecord: Bool {
        (serviceRecords?.count ?? 0) > 0
    }

    /// Records that represent actual service history rather than a synthetic starting point.
    var serviceHistoryRecordsArray: [ServiceRecord] {
        sortedServiceRecordsArray.filter { $0.serviceLog?.isBaseline != true }
    }
    
    // Uses a milesPerDay value to estimate how long until a service is due; this helps normalize miles until due and days until due
    func estimatedDaysUntilDue(currentOdometer: Int, milesPerDay: Int = 30) -> Int? {
        let now = Date()
        
        let daysUntilDue = dateDue.map { Calendar.current.dateComponents([.day], from: now, to: $0).day } ?? nil

        let estimatedDaysUntilOdometerDue = odometerDue.map { max(0, $0 - currentOdometer) / milesPerDay }

        switch (daysUntilDue, estimatedDaysUntilOdometerDue) {
        case let (d?, e?): return min(d, e)
        case let (d?, nil): return d
        case let (nil, e?): return e
        default: return nil
        }
    }
    
    
    // MARK: - Computed Properties
    
    // Date next service is due (if a date interval is given)
    // Legacy baselines duplicate the starting values. Only a strictly later baseline
    // value represents a manual first target. Completed visits always use recurrence.
    var dateDue: Date? {
        guard timeInterval > 0, let record = sortedServiceRecordsArray.first else { return nil }
        if let log = record.serviceLog, log.isBaseline,
           Calendar.current.compare(log.date, to: record.date, toGranularity: .day) == .orderedDescending {
            return log.date
        }
        return Calendar.current.date(byAdding: monthsInterval ? .month : .year, value: timeInterval, to: record.date)
    }

    var odometerDue: Int? {
        guard distanceInterval > 0, let record = sortedServiceRecordsArray.first else { return nil }
        if let log = record.serviceLog, log.isBaseline, log.odometer > record.odometer { return log.odometer }
        let (target, overflow) = record.odometer.addingReportingOverflow(distanceInterval)
        return overflow ? nil : target
    }

    // Returns the service status of a service, and schedules a notification, when appropriate
    var serviceStatus: ServiceStatus {
        let settings = AppSettingsStore.shared
        
        var mileageStatus = ServiceStatus.notDue
        var dateStatus = ServiceStatus.notDue
        
        if let odometerDue = self.odometerDue {
            if let vehicleOdometer = self.vehicle?.odometer {
                let distanceToNextService = odometerDue - vehicleOdometer
                
                if distanceToNextService <= settings.distanceBeforeMaintenance && distanceToNextService >= 0 {
                    mileageStatus = .due
                } else if distanceToNextService < 0 {
                    mileageStatus = .overDue
                } else if distanceToNextService > settings.distanceBeforeMaintenance {
                    mileageStatus = .notDue
                }
            }
        }
        
        if let dateDue = self.dateDue {
            let calendar = Calendar.current
                
            // Normalize both dates to midnight
            let startOfToday = calendar.startOfDay(for: .now)
            let startOfDueDate = calendar.startOfDay(for: dateDue)
            
            let difference = calendar.dateComponents([.day], from: startOfToday, to: startOfDueDate)
            
            if let daysRemaining = difference.day {
                if daysRemaining <= settings.daysBeforeMaintenance && startOfDueDate >= startOfToday {
                    dateStatus = .due
                } else if startOfDueDate < startOfToday {
                    dateStatus = .overDue
                } else {
                    dateStatus = .notDue
                }
            }
        }
        
        if mileageStatus == .overDue || dateStatus == .overDue {
            return .overDue
        } else if mileageStatus == .due || dateStatus == .due {
            return .due
        } else {
            return .notDue
        }
    }
    
    // determine service status color
    var indicatorColor: Color {
        switch serviceStatus {
        case .overDue:
            return .red
        case .due:
            return .yellow
        case .notDue:
            return .green
        }
    }
    
    func daysUntilDue(from date: Date = .now) -> Int? {
        guard let dateDue else { return nil }
        return Calendar.current.dateComponents([.day], from: date, to: dateDue).day
    }

    func milesUntilDue(currentOdometer: Int) -> Int? {
        guard let odometerDue else { return nil }
        return odometerDue - currentOdometer
    }
    
    // Returns the remaining service interval as a value between 1 (just reset) and 0 (overdue)
    func progress(currentOdometer: Int) -> CGFloat {
        let now = Date()

        // --- Distance inputs ---
        let milesLeft = milesUntilDue(currentOdometer: currentOdometer)
        let distanceProgress: CGFloat = {
            guard let milesLeft, distanceInterval > 0 else { return 0 }

            return max(0, CGFloat(milesLeft) / CGFloat(distanceInterval))
        }()

        // --- Time inputs ---
        let daysUntilDateDue: Int? = dateDue.flatMap {
            Calendar.current.dateComponents([.day], from: now, to: $0).day
        }

        let totalDays: CGFloat = {
            monthsInterval
                ? CGFloat(timeInterval * 30)
                : CGFloat(timeInterval * 365)
        }()

        let timeProgress: CGFloat = {
            guard let daysLeft = daysUntilDateDue, totalDays > 0 else { return 0 }

            return max(0, CGFloat(daysLeft) / totalDays)
        }()

        // --- Decide which arrives first ---
        let estimatedMileageDays = milesLeft.map { max(0, $0 / 30) } // same assumption as estimator

        let useDistance: Bool = {
            switch (daysUntilDateDue, estimatedMileageDays) {
            case let (d?, e?): return e <= d
            case (nil, _?):    return true
            case (_?, nil):    return false
            default:           return true
            }
        }()

        let selectedProgress = useDistance ? distanceProgress : timeProgress

        return min(1, selectedProgress)
    }
    
    // Returns a string that describes when service is next due (or by how much service is overdue). Used on DashboardView and MaintenanceListView
    func nextDueDescription(currentOdometer: Int) -> String {
        let distanceUnit = vehicle?.distanceUnit ?? AppSettingsStore.shared.distanceUnit

        // Compute values once
        let days = daysUntilDue() ?? 0
        let miles = milesUntilDue(currentOdometer: currentOdometer) ?? 0

        // Check if both values exist
        let hasDays = daysUntilDue() != nil
        let hasMiles = milesUntilDue(currentOdometer: currentOdometer) != nil

        // Case 1: Both values missing
        guard hasDays || hasMiles else { return "No Service Logged" }

        // Case 2: Any overdue?
        if days < 0 && miles < 0 {
            // Both overdue → pick the larger overdue
            if abs(days) >= abs(miles) {
                return "Overdue by \(pluralize(abs(days), unit: "day"))"
            } else {
                return "Overdue by \(abs(miles).formatted()) \(distanceUnit.abbreviated)"
            }
        } else if days < 0 {
            return "Overdue by \(pluralize(abs(days), unit: "day"))"
        } else if miles < 0 {
            return "Overdue by \(abs(miles).formatted()) \(distanceUnit.abbreviated)"
        }

        // Case 3: Not overdue
        switch (hasDays, hasMiles) {
        case (true, true):
            return "Due in \(miles.formatted()) \(distanceUnit.abbreviated) or \(pluralize(days, unit: "day"))"
        case (true, false):
            return "Due in \(pluralize(days, unit: "day"))"
        case (false, true):
            return "Due in \(miles.formatted()) \(distanceUnit.abbreviated)"
        default:
            return "No Service Logged"
        }
    }
    
    // Accepts a singular unit type and appends an 's' to make it plural, when appropriate; formats the count, so it displays as users expect
    func pluralize(_ count: Int, unit: String) -> String {
        return count == 1 ? "\(count.formatted()) \(unit)" : "\(count.formatted()) \(unit)s"
    }
    
    // A String describing the service interval for a given service
    var intervalDescription: String {
        let distanceUnit = vehicle?.distanceUnit ?? AppSettingsStore.shared.distanceUnit
        var components: [String] = []

        if distanceInterval != 0 {
            let distance = "\(distanceInterval.formatted()) \(distanceUnit.abbreviated)"
            components.append(distance)
        }
        
        if timeInterval != 0 {
            if monthsInterval == true {
                components.append(pluralize(timeInterval, unit: "month"))
            } else {
                components.append(pluralize(timeInterval, unit: "year"))
            }
        }

        return components.joined(separator: " or ")
    }
    
    
    // MARK: - CRUD Methods
    
    func updateAndSave(draftService: DraftService) {
        name = draftService.name
        note = draftService.note
        applyIntervals(draftService)
        try? managedObjectContext?.save()
    }

    func applyIntervals(_ draft: DraftService) {
        distanceInterval = draft.distance ?? 0
        timeInterval = draft.time ?? 0
        monthsInterval = draft.months
        if let record = sortedServiceRecordsArray.first, let log = record.serviceLog, log.isBaseline {
            if distanceInterval == 0 { log.odometer = record.odometer }
            if timeInterval == 0 { log.date = record.date }
        }
    }
}
