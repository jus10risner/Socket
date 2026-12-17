import Foundation

struct DraftService: Identifiable {
    let id: UUID
    var name: String
    var distance: Int?
    var time: Int?
    var months: Bool
    var note: String
    let source: Service?
    var suggested = false
    var firstDate: Date?
    private(set) var dueIn: Int?
    private(set) var dueUnit: Calendar.Component = .month
    var firstOdometer: Int?
    private var editedReading = false
    private var editedDate = false
    var canSchedule: Bool { source?.hasStartingRecord != true }

    func intervalDescription(unit: DistanceUnits) -> String {
        var parts: [String] = []
        if let distance, distance > 0 {
            parts.append("\(distance.formatted()) \(unit.abbreviated)")
        }
        if let time, time > 0 {
            let components = months ? DateComponents(month: time) : DateComponents(year: time)
            if let duration = DateComponentsFormatter.localizedString(from: components, unitsStyle: .full) {
                parts.append(duration)
            }
        }
        guard !parts.isEmpty else { return String(localized: "Set an interval") }
        return String(localized: "Due every \(parts.formatted(.list(type: .or)))")
    }

    func matches(_ query: String) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(query.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }

    // Recompute only untouched defaults if the interval changed back in the picker.
    mutating func prepareSchedule(from start: Date, odometer: Int) {
        if !editedDate, let time, time > 0 {
            setDueIn(time, unit: months ? .month : .year, from: start)
            editedDate = false
        }
        if !editedReading, let distance, distance > 0 {
            firstOdometer = odometer < distance ? distance : reading(after: distance, from: odometer)
        }
    }

    // Derive the offset from the exact target so editing either field keeps both in sync.
    func distanceOffset(from odometer: Int) -> Int? {
        firstOdometer.map { max(0, $0 - odometer) }
    }

    private func reading(after offset: Int, from odometer: Int) -> Int? {
        let (reading, overflow) = odometer.addingReportingOverflow(offset)
        return overflow ? nil : reading
    }

    mutating func setDistanceOffset(_ offset: Int?, from odometer: Int) {
        selectReading(offset.flatMap { reading(after: $0, from: odometer) })
    }

    mutating func selectReading(_ reading: Int?) {
        editedReading = true
        firstOdometer = reading
    }

    mutating func setDueIn(_ amount: Int?, unit: Calendar.Component, from start: Date) {
        editedDate = true
        dueUnit = unit
        dueIn = amount
        firstDate = amount.flatMap { Calendar.current.date(byAdding: unit, value: $0, to: start) }
    }

    mutating func selectDate(_ date: Date, from start: Date) {
        editedDate = true
        firstDate = date
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: start)
        let target = calendar.startOfDay(for: date)

        // Count whole calendar periods, then round-trip to handle leap days and short months.
        for unit in [Calendar.Component.year, .month] {
            guard let origin = calendar.dateInterval(of: unit, for: today)?.start,
                  let end = calendar.dateInterval(of: unit, for: target)?.start,
                  let count = calendar.dateComponents([unit], from: origin, to: end).value(for: unit),
                  count > 0,
                  let candidate = calendar.date(byAdding: unit, value: count, to: today),
                  calendar.isDate(candidate, inSameDayAs: target) else { continue }
            dueUnit = unit
            dueIn = count
            return
        }
        dueUnit = .day
        dueIn = calendar.dateComponents([.day], from: today, to: target).day
    }

    func canStart(date: Date, odometer: Int) -> Bool {
        guard valid, canSchedule else { return false }
        if (time ?? 0) > 0 && Calendar.current.compare(firstDate ?? date, to: date, toGranularity: .day) != .orderedDescending { return false }
        if (distance ?? 0) > 0 && (firstOdometer ?? 0) <= odometer { return false }
        return true
    }

    var isNew: Bool { source == nil }

    init(_ name: String = "", distance: Int? = nil, time: Int? = nil, months: Bool = true) {
        id = UUID()
        self.name = name
        self.distance = distance
        self.time = time
        self.months = months
        note = ""
        source = nil
    }

    init(_ service: Service) {
        id = service.id ?? UUID()
        name = service.name
        distance = service.distanceInterval == 0 ? nil : service.distanceInterval
        time = service.timeInterval == 0 ? nil : service.timeInterval
        months = service.monthsInterval
        note = service.note
        source = service
    }

    var valid: Bool {
        let length = distance ?? 0
        let duration = time ?? 0
        return !name.isBlank && length >= 0 && duration >= 0 && (length > 0 || duration > 0)
    }

    static func options(for vehicle: Vehicle) -> [Self] {
        let miles = vehicle.distanceUnit == .miles
        let existing = vehicle.sortedServicesArray.map(Self.init)
        let suggestions = [
            Self(String(localized: "Oil Change"), distance: miles ? 5000 : 8000, time: 6),
            Self(String(localized: "Tire Rotation"), distance: miles ? 7500 : 12000, time: 12),
            Self(String(localized: "Engine Air Filter"), distance: miles ? 15000 : 24000, time: 12),
            Self(String(localized: "Cabin Air Filter"), distance: miles ? 15000 : 24000, time: 12),
            Self(String(localized: "Brake Fluid"), time: 2, months: false),
            Self(String(localized: "Coolant"), distance: miles ? 50000 : 80000, time: 5, months: false),
            Self(String(localized: "Spark Plugs"), distance: miles ? 60000 : 96000)
        ]
        return existing + suggestions.filter { suggestion in
            !existing.contains { $0.matches(suggestion.name) }
        }.map { suggestion in
            var choice = suggestion
            choice.suggested = true
            return choice
        }
    }
}
