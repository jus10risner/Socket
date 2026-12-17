//
//  VehicleHistoryView.swift
//  SocketCD
//
//  Created by Justin Risner on 10/21/26.
//

import CoreData
import SwiftUI

struct VehicleHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var years: [VehicleHistoryYear] = []
    @State private var searchText = ""
    @State private var hasShownHistory = false
    @State private var selectedTypes = Set(VehicleHistoryRecordType.allCases)

    let vehicle: Vehicle

    var body: some View {
        VehicleHistoryTimelineList(years: searchResults, vehicle: vehicle)
            .searchableWhenRecordsExist(hasEvents, text: $searchText, prompt: "Search History")
            .overlay {
                if years.isEmpty && hasEvents {
                    ContentUnavailableView(
                        "No Matching Records",
                        systemImage: "line.3.horizontal.decrease",
                        description: Text("Choose a different record type or show all records.")
                    )
                } else if years.isEmpty {
                    ContentUnavailableView(
                        "No Records Yet",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Log maintenance, repairs, and fill-ups to build your vehicle's history.")
                    )
                } else if searchResults.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        .onAppear {
            refreshHistory()
        }
        .onChange(of: selectedTypes) {
            years = VehicleHistoryData.years(for: vehicle, selectedTypes: selectedTypes)
        }
        .sectionNavigationTitle("Vehicle History", vehicleName: vehicle.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                filterMenu
            }
        }
    }

    private var hasEvents: Bool {
        !vehicle.serviceAndRepairTimeline.isEmpty || !vehicle.sortedFillupsArray.isEmpty
    }

    private var searchResults: [VehicleHistoryYear] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return years }

        return years.compactMap { year in
            let events = year.events.filter { $0.matches(query) }
            return events.isEmpty ? nil : VehicleHistoryYear(year: year.year, events: events)
        }
    }

    private var filterMenu: some View {
        Menu {
            Toggle("All", isOn: Binding(
                get: { !isFiltering },
                set: { _ in selectedTypes = Set(VehicleHistoryRecordType.allCases) }
            ))

            Divider()

            ForEach(VehicleHistoryRecordType.allCases) { type in
                Toggle(isOn: Binding(
                    get: { isFiltering && selectedTypes.contains(type) },
                    set: { isSelected in
                        if !isFiltering {
                            selectedTypes = [type]
                        } else if isSelected {
                            selectedTypes.insert(type)
                        } else {
                            selectedTypes.remove(type)
                            if selectedTypes.isEmpty {
                                selectedTypes = Set(VehicleHistoryRecordType.allCases)
                            }
                        }
                    }
                )) {
                    Text(type.title)
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(isFiltering ? Color(.secondarySystemBackground) : .primary)
                .background {
                  Circle()
                    .fill(isFiltering ? Color.accentColor : Color.clear)
                    .frame(width: 36, height: 36)
                }
                .dynamicTypeSize(.medium)
        }
        .buttonBorderShape(.circle)
        .menuActionDismissBehavior(.disabled)
        .accessibilityLabel("Filter vehicle history")
        .accessibilityValue(filterDescription)
    }

    private var isFiltering: Bool {
        selectedTypes.count != VehicleHistoryRecordType.allCases.count
    }

    private var filterDescription: Text {
        if !isFiltering {
            Text("All record types")
        } else {
            Text(VehicleHistoryRecordType.allCases
                .filter { selectedTypes.contains($0) }
                .map { String(localized: $0.title) }
                .formatted(.list(type: .and)))
        }
    }

    private func refreshHistory() {
        // Refresh only after returning, keeping the active navigation links stable during deletion.
        years = VehicleHistoryData.years(for: vehicle, selectedTypes: selectedTypes)
        if hasShownHistory && !hasEvents {
            dismiss()
        }
        hasShownHistory = hasShownHistory || hasEvents
    }
}

private enum VehicleHistoryData {
    static func years(for vehicle: Vehicle, selectedTypes: Set<VehicleHistoryRecordType>) -> [VehicleHistoryYear] {
        let records = filteredRecords(for: vehicle, selectedTypes: selectedTypes)
        let fillups = selectedTypes.contains(.fillups) ? vehicle.sortedFillupsArray : []
        let events = records.map(VehicleHistoryEvent.record) + fillups.map(VehicleHistoryEvent.fillup)
        let eventsByYear = Dictionary(grouping: events) {
            Calendar.current.component(.year, from: $0.date)
        }

        return eventsByYear.map { year, events in
            VehicleHistoryYear(
                year: year,
                events: events.sorted(by: VehicleHistoryEvent.isOrderedBefore)
            )
        }
        .sorted { $0.year > $1.year }
    }

    private static func filteredRecords(for vehicle: Vehicle, selectedTypes: Set<VehicleHistoryRecordType>) -> [VehicleExportRecord] {
        vehicle.serviceAndRepairTimeline.filter { record in
            switch record.type {
            case .serviceLog(let log):
                (selectedTypes.contains(.maintenance) && !log.sortedServicesArray.isEmpty)
                    || (selectedTypes.contains(.repairs) && !log.sortedRepairs.isEmpty)
            case .serviceRecord:
                selectedTypes.contains(.maintenance)
            case .repair:
                selectedTypes.contains(.repairs)
            }
        }
    }

}

private enum VehicleHistoryRecordType: String, CaseIterable, Identifiable {
    case fillups
    case maintenance
    case repairs

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .fillups: AppSection.fillups.title
        case .maintenance: AppSection.maintenance.title
        case .repairs: AppSection.repairs.title
        }
    }
}

private struct VehicleHistoryYear: Identifiable {
    let year: Int
    let events: [VehicleHistoryEvent]

    var id: Int { year }
}

private struct VehicleHistoryTimelineList: View {
    let years: [VehicleHistoryYear]
    let vehicle: Vehicle

    var body: some View {
        List {
            ForEach(years) { year in
                HistoryListSection(year: year.year) {
                    ForEach(year.events) { event in
                        NavigationLink {
                            VehicleHistoryEventDestination(event: event, vehicle: vehicle)
                        } label: {
                            VehicleHistoryEventRow(event: event, vehicle: vehicle)
                        }
                    }
                }
            }
        }
    }
}

private enum VehicleHistoryEvent: Identifiable {
    case record(VehicleExportRecord)
    case fillup(Fillup)

    static func isOrderedBefore(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.date != rhs.date { return lhs.date > rhs.date }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }

    enum ID: Hashable {
        case record(NSManagedObjectID)
        case fillup(NSManagedObjectID)
    }

    var id: ID {
        switch self {
        case .record(let record):
            switch record.type {
            case .serviceRecord(let serviceRecord): .record(serviceRecord.objectID)
            case .serviceLog(let log): .record(log.objectID)
            case .repair(let repair): .record(repair.objectID)
            }
        case .fillup(let fillup):
            .fillup(fillup.objectID)
        }
    }

    var date: Date {
        switch self {
        case .record(let record): record.date
        case .fillup(let fillup): fillup.date
        }
    }

    var odometer: Int {
        switch self {
        case .record(let record): record.odometer
        case .fillup(let fillup): fillup.odometer
        }
    }

    var title: String {
        switch self {
        case .record(let record): record.displayName
        case .fillup: String(localized: "Fill-up")
        }
    }

    func matches(_ query: String) -> Bool {
        let displayedDate = date.formatted(.dateTime.month(.abbreviated).day().year())
        let numericDate = date.formatted(date: .numeric, time: .omitted)
        let fullDate = date.formatted(.dateTime.month(.wide).day().year())
        if case .record(let record) = self {
            let extra: [String]
            switch record.type {
            case .serviceLog(let log):
                extra = [log.note] + log.sortedRepairs.compactMap { $0.category?.name }
            case .repair(let repair):
                extra = [repair.note, repair.category?.name ?? ""]
            case .serviceRecord(let item):
                extra = [item.note]
            }
            if extra.contains(where: { $0.localizedStandardContains(query) }) { return true }
        }
        return [title, displayedDate, numericDate, fullDate, odometer.formatted(), String(odometer)]
            .contains { $0.localizedStandardContains(query) }
    }

    var section: AppSection {
        switch self {
        case .record(let record):
            if case .repair = record.type { .repairs }
            else if case .serviceLog(let log) = record.type, log.sortedServicesArray.isEmpty { .repairs }
            else { .maintenance }
        case .fillup:
            .fillups
        }
    }
}

private struct VehicleHistoryEventRow: View {
    let event: VehicleHistoryEvent
    let vehicle: Vehicle

    private var symbol: Image {
        switch event {
        case .fillup:
            Image(systemName: "fuelpump.circle.fill")
        case .record(let record):
            if case .serviceLog(let log) = record.type, !log.sortedRepairs.isEmpty, !log.sortedServicesArray.isEmpty {
                Image(systemName: "wrench.and.screwdriver.fill")
            } else if event.section == .repairs {
                Image("wrench.adjustable.circle.fill")
            } else {
                Image("book.and.wrench.circle.fill")
            }
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            symbol
                .font(.largeTitle)
                .dynamicTypeSize(.large)
                .symbolRenderingMode(.palette)
                .foregroundStyle(event.section.color, event.section.color.opacity(0.15))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.headline)

                Text(
                    "\(event.date, format: .dateTime.month(.abbreviated).day().year()) · \(event.odometer.formatted()) \(vehicle.distanceUnit.abbreviated)"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

private struct VehicleHistoryEventDestination: View {
    let event: VehicleHistoryEvent
    let vehicle: Vehicle

    var body: some View {
        switch event {
        case .fillup(let fillup):
            FillupDetailView(fillup: fillup)
        case .record(let record):
            switch record.type {
            case .repair(let repair):
                RepairDetailView(repair: repair)
            case .serviceRecord(let serviceRecord):
                if let service = serviceRecord.service {
                    RecordDetailView(record: serviceRecord, vehicle: vehicle, service: service)
                } else {
                    unavailableRecordView
                }
            case .serviceLog(let log):
                VisitDetailView(log: log, vehicle: vehicle)
            }
        }
    }

    private var unavailableRecordView: some View {
        ContentUnavailableView(
            "Record Unavailable",
            systemImage: "exclamationmark.triangle",
            description: Text("This item is no longer associated with a maintenance record.")
        )
    }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let vehicle = Vehicle(context: context)
    vehicle.name = "My Car"
    vehicle.odometer = 12345

    return NavigationStack {
        VehicleHistoryView(vehicle: vehicle)
    }
}
