//
//  RepairDetailView.swift
//  SocketCD
//
//  Created by Justin Risner on 3/14/24.
//

import SwiftUI

struct RepairDetailView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var repair: Repair
    
    @State private var showingEditRepair = false
    
    var body: some View {
        if let log = repair.serviceLog, let vehicle = repair.vehicle {
            VisitDetailView(log: log, vehicle: vehicle, repair: repair)
        } else {
            legacyDetail
        }
    }

    private var legacyDetail: some View {
        List {
            VisitSummary(date: repair.date, odometer: repair.odometer, unit: repair.distanceUnit,
                         cost: repair.cost, repair: repair)
            FormFooterView(
                note: repair.note,
                photos: repair.sortedPhotosArray,
                documents: repair.sortedDocumentsArray
            )
        }
        .navigationTitle("Repair Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem {
                Button("Edit") {
                    showingEditRepair = true
                }
                .adaptiveTint()
            }
        }
        .sheet(isPresented: $showingEditRepair) {
            AddEditRepairView(repair: repair, onDelete: {
                dismiss()
            })
        }
    }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let repair = Repair(context: context)
    repair.name = "Tire Puncture Repaired"
    repair.odometer = 12345
    
    return RepairDetailView(repair: repair)
}
