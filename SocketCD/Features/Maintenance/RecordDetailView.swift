//
//  RecordDetailView.swift
//  SocketCD
//
//  Created by Justin Risner on 3/15/24.
//

import SwiftUI

struct RecordDetailView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var record: ServiceRecord
    let vehicle: Vehicle
    let service: Service
    
    @State private var showingEditRecord = false
    
    var body: some View {
        if let log = record.serviceLog {
            VisitDetailView(log: log, vehicle: vehicle, record: record)
        } else {
            legacyDetail
        }
    }

    private var legacyDetail: some View {
        List {
            VisitSummary(date: record.date, odometer: record.odometer, unit: vehicle.distanceUnit,
                         cost: record.cost, service: record.service ?? service)
            FormFooterView(
                note: record.note,
                photos: record.sortedPhotosArray,
                documents: record.sortedDocumentsArray
            )
        }
        .navigationTitle("Service Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem {
                Button("Edit") {
                    showingEditRecord = true
                }
                .adaptiveTint()
            }
        }
        .sheet(isPresented: $showingEditRecord) {
            AddEditRecordView(service: service, vehicle: vehicle, record: record) {
                dismiss()
            }
        }
    }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let vehicle = Vehicle(context: context)
    
    let service = Service(context: context)
    service.name = "Oil Change"
    
    let record = ServiceRecord(context: context)
    record.odometer = 12345
    
    return RecordDetailView(record: record, vehicle: vehicle, service: service)
}

struct VisitSummary: View {
    let date: Date
    let odometer: Int
    let unit: DistanceUnits
    let cost: Double?
    var service: Service? = nil
    var repair: Repair? = nil
    var shared = false

    var body: some View {
        Section {
            LabeledContent("Date", value: date.formatted(date: .numeric, time: .omitted))
            if let repair {
                LabeledContent("Name", value: repair.name)
                if shared { category }
            } else if let service {
                LabeledContent("Services Performed", value: service.name)
            }
            LabeledContent("Odometer", value: "\(odometer.formatted()) \(unit.abbreviated)")
            if let cost, cost != 0 {
                LabeledContent(shared ? "Visit Total" : "Cost", value: cost.asCurrency())
            }
            if !shared { category }
        }
    }

    @ViewBuilder private var category: some View {
        if let category = repair?.category, !category.name.isEmpty {
            LabeledContent("Category", value: category.name)
        }
    }
}

struct VisitDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var log: ServiceLog
    let vehicle: Vehicle
    var record: ServiceRecord? = nil
    var repair: Repair? = nil
    @State private var editing = false
    @State private var deleting = false

    private var records: [ServiceRecord] {
        (log.records as? Set<ServiceRecord> ?? []).sorted { ($0.service?.name ?? "") < ($1.service?.name ?? "") }
    }

    var body: some View {
        List {
            VisitSummary(
                date: log.date, odometer: log.odometer, unit: vehicle.distanceUnit, cost: log.cost,
                service: record?.service ?? (log.itemCount == 1 ? records.first?.service : nil),
                repair: repair ?? (log.itemCount == 1 ? log.sortedRepairs.first : nil),
                shared: log.itemCount > 1
            )
            if log.itemCount > 1 {
                Section(record == nil && repair == nil ? "Work Performed" : "Also Performed") {
                    ForEach(records.filter { $0 != record }) { item in
                        if let service = item.service {
                            NavigationLink {
                                ServiceDetailView(service: service, vehicle: vehicle)
                            } label: {
                                Label(service.name, systemImage: "checklist")
                            }
                        }
                    }
                    ForEach(log.sortedRepairs.filter { $0 != repair }) { item in
                        NavigationLink {
                            RepairDetailView(repair: item)
                        } label: {
                            Label(item.name, systemImage: "wrench.adjustable")
                        }
                    }
                }
            }
            FormFooterView(note: log.note, photos: log.sortedPhotosArray, documents: log.sortedDocumentsArray)
            if log.itemCount > 1 && record == nil && repair == nil {
                Button("Delete Visit", role: .destructive) { deleting = true }
            }
        }
        .navigationTitle(log.itemCount > 1 ? "Service Visit" : (records.isEmpty ? "Repair Details" : "Service Details"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true }.adaptiveTint() }
        .sheet(isPresented: $editing) {
            if let repair = repair ?? (records.isEmpty ? log.sortedRepairs.first : nil) {
                AddEditRepairView(repair: repair) { dismiss() }
            } else if let item = record ?? records.first {
                AddEditRecordView(service: item.service, vehicle: vehicle, record: item) { dismiss() }
            }
        }
        .alert("Delete Entire Visit?", isPresented: $deleting) {
            Button("Delete Visit", role: .destructive) {
                DataController.shared.delete(log)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Delete \(log.workDescription) and all shared attachments? This cannot be undone.")
        }
    }
}
