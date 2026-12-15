//
//  DashboardView.swift
//  SocketCD
//
//  Created by Justin Risner on 7/10/25.
//

import CoreData
import SwiftUI
import TipKit

struct DashboardView: View {
    private enum ExportRequest {
        case pdf(PDFExportOptions)
        case csv(CSVExportOptions)

        var progressTitle: LocalizedStringKey {
            switch self {
            case .pdf: "Preparing PDF…"
            case .csv: "Preparing CSV…"
            }
        }
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject var draftVehicle = DraftVehicle()
    @ObservedObject var vehicle: Vehicle
    @Binding var selectedVehicle: Vehicle? // Used primarily to dismiss this view if the vehicle is deleted
    let settings = AppSettingsStore.shared
    
    init(vehicle: Vehicle, selectedVehicle: Binding<Vehicle?>) {
        _draftVehicle = StateObject(wrappedValue: DraftVehicle(vehicle: vehicle))
        self.vehicle = vehicle
        self._selectedVehicle = selectedVehicle
        _dashboardSections = State(initialValue: DashboardLayoutStore().load(for: vehicle.id))
    }
    
    @State private var selectedSection: AppSection?
    @State private var activeSheet: ActiveSheet?
    @State private var servicesForNewLog: [Service] = []
    @State private var showingUpdateOdometer = false
    @State private var newOdometerValue = ""
    @State private var showingInvalidOdometer = false
    @State private var pendingOdometer: Int?
    @State private var odometerWarning: OdometerWarning?
    @State private var isVehicleNameInToolbar = false
    @State private var dashboardSections: [DashboardSectionPreference] = .dashboardDefaults
    @State private var showingDashboardCustomization = false
    @State private var showingVehicleHistory = false

    @State private var shareItem: ShareItem?
    @State private var showingExportOptions = false
    @State private var showingExportError = false
    @State private var showingCSVExportOptions = false
    @State private var pendingShareItem: ShareItem?
    @State private var activeExport: ExportRequest?
    @State private var showingExportProgress = false

    private let minimumColumnWidth: CGFloat = 325
    private let maximumGridWidth: CGFloat = 800
    private let gridSpacing: CGFloat = 5
    
    private var columns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            [GridItem(.flexible(), alignment: .top)]
        } else {
            [GridItem(.adaptive(minimum: minimumColumnWidth), spacing: gridSpacing, alignment: .top)]
        }
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                TipView(DashboardTip())
                    .tipBackground(Color(.tertiarySystemBackground))
                
                VStack(alignment: .leading) {
                    DashboardHeader(vehicle: vehicle) {
                        newOdometerValue = ""
                        pendingOdometer = nil
                        showingUpdateOdometer = true
                    }
                    .padding(.top, horizontalSizeClass == .compact ? 8 : 0)

                    DashboardCardGrid(
                        sections: dashboardSections,
                        columns: columns,
                        spacing: gridSpacing,
                        vehicle: vehicle,
                        activeSheet: $activeSheet,
                        selectedSection: $selectedSection,
                        servicesForNewLog: $servicesForNewLog
                    )
                    
                    Divider()
                        .padding(.vertical, 5)
                    
                    bottomButtons
                }
                .frame(maxWidth: maximumGridWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Overview")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $selectedSection) { section in
                destinationView(for: section, vehicle: vehicle)
            }
            .navigationDestination(isPresented: $showingDashboardCustomization) {
                DashboardCustomizationView(
                    preferences: $dashboardSections,
                    vehicleID: vehicle.id
                )
            }
            .navigationDestination(isPresented: $showingVehicleHistory, destination: {
                VehicleHistoryView(vehicle: vehicle)
            })
            .sheet(item: $activeSheet, onDismiss: refreshDashboard) { sheet in
                switch sheet {
                case .logService:
                    AddEditRecordView(services: servicesForNewLog, vehicle: vehicle)
                case .addRepair:
                    AddEditRepairView(vehicle: vehicle)
                case .addFillup:
                    AddEditFillupView(vehicle: vehicle)
                case .addCustomInfo:
                    AddEditCustomInfoView(vehicle: vehicle)
                case .editVehicle:
                    AddEditVehicleView(vehicle: vehicle, onDelete: { selectedVehicle = nil })
                }
            }
            .sensoryFeedback(trigger: activeSheet) { _, newSheet in
                switch newSheet {
                case .logService, .addRepair, .addFillup, .addCustomInfo:
                    return .impact(weight: .light)
                case .editVehicle, nil:
                    return nil
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityView(activityItems: [item.url])
            }
            .sheet(isPresented: $showingExportOptions, onDismiss: sharePreparedExport) {
                exportOptionsSheet {
                    PDFExportOptionsView { export(.pdf($0)) }
                }
            }
            .sheet(isPresented: $showingCSVExportOptions, onDismiss: sharePreparedExport) {
                exportOptionsSheet {
                    CSVExportOptionsView { export(.csv($0)) }
                }
            }
            .alert("Update Odometer", isPresented: $showingUpdateOdometer) {
                TextField("\(vehicle.odometer)", text: $newOdometerValue)
                    .keyboardType(.numberPad)

                Button("Cancel", role: .cancel) {
                    newOdometerValue = ""
                }
                .keyboardShortcut(.cancelAction)

                Button("Update") {
                    validateEnteredOdometer()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newOdometerValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert("Invalid Odometer", isPresented: $showingInvalidOdometer) {
                Button("Try Again") {
                    DispatchQueue.main.async {
                        showingUpdateOdometer = true
                    }
                }
                Button("Cancel", role: .cancel) {
                    newOdometerValue = ""
                }
            } message: {
                Text("Enter a whole number, such as 500.")
            }
            .odometerWarningAlert(
                warning: $odometerWarning,
                entered: pendingOdometer,
                current: vehicle.odometer,
                distanceUnit: vehicle.distanceUnit.abbreviated,
                confirmationTitle: "Update Anyway",
                cancellationTitle: "Cancel",
                onConfirm: commitPendingOdometer,
                onCancel: { pendingOdometer = nil }
            )
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Overview")
                        .opacity(0) // Hides the "Overview" header, but keeps it available for back buttons on child views
                }
                
                ToolbarItem {
                    Menu("Vehicle Options", systemImage: "ellipsis") {
                        exportMenu
                        
                        Divider()
                        
                        Button("Edit Vehicle", systemImage: "pencil") { activeSheet = .editVehicle }
                    }
                    .adaptiveTint()
                }
            }
            .onChange(of: vehicle.objectID) {
                isVehicleNameInToolbar = false
                dashboardSections = DashboardLayoutStore().load(for: vehicle.id)
            }
        }
        .tint(nil)
        .onAppear {
            dashboardSections = DashboardLayoutStore().load(for: vehicle.id)
        }
    }
    
    private var bottomButtons: some View {
        LazyVGrid(columns: columns, spacing: gridSpacing) {
            Button("View Vehicle History") {
                showingVehicleHistory = true
            }
            
            Button("Edit Dashboard") {
                showingDashboardCustomization = true
            }
        }
        .buttonStyle(DashboardFooterButtonStyle())
        .fontWeight(.medium)
        .controlSize(.large)
    }

    private func validateEnteredOdometer() {
        let input = newOdometerValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.allSatisfy({ "0123456789".contains($0) }),
              let enteredOdometer = Int(input) else {
            DispatchQueue.main.async {
                showingInvalidOdometer = true
            }
            return
        }
        pendingOdometer = enteredOdometer
        newOdometerValue = ""

        if let warning = OdometerValidator.warning(
            entered: enteredOdometer,
            current: vehicle.odometer,
            context: .currentVehicle
        ) {
            DispatchQueue.main.async {
                odometerWarning = warning
            }
        } else {
            commitPendingOdometer()
        }
    }

    private func commitPendingOdometer() {
        guard let pendingOdometer else { return }

        draftVehicle.odometer = pendingOdometer
        vehicle.updateAndSave(draftVehicle: draftVehicle)
        self.pendingOdometer = nil
    }

    private func refreshDashboard() {
        withAnimation {
            vehicle.objectWillChange.send()
        }
    }
    
    private func exportOptionsSheet<Options: View>(
        @ViewBuilder content: () -> Options
    ) -> some View {
        content()
            .disabled(activeExport != nil)
            .overlay {
                if showingExportProgress, let activeExport {
                    ProgressView(activeExport.progressTitle)
                        .multilineTextAlignment(.center)
                        .padding()
                        .background {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(.regularMaterial)
                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                        }
                }
            }
            .task(id: activeExport != nil) {
                guard activeExport != nil else { return }
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, activeExport != nil else { return }
                showingExportProgress = true
            }
            .interactiveDismissDisabled(activeExport != nil)
            .alert("Couldn’t Export Records", isPresented: $showingExportError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("The document couldn’t be created. Please try again.")
            }
            .presentationBackground(Color(.systemBackground))
    }

    private func sharePreparedExport() {
        shareItem = pendingShareItem
        pendingShareItem = nil
    }

    private func export(_ request: ExportRequest) {
        guard activeExport == nil else { return }
        guard let coordinator = vehicle.managedObjectContext?.persistentStoreCoordinator,
              !vehicle.objectID.isTemporaryID else {
            showingExportError = true
            return
        }

        let vehicleID = vehicle.objectID
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        activeExport = request

        Task {
            defer {
                showingExportProgress = false
                activeExport = nil
            }

            do {
#if DEBUG
                // Simulate a slow export to preview the progress indicator.
                try await Task.sleep(for: .seconds(2))
#endif
                let url = try await context.perform { () -> URL? in
                    guard let vehicle = try context.existingObject(with: vehicleID) as? Vehicle,
                          !vehicle.isDeleted else { return nil }
                    switch request {
                    case .pdf(let options):
                        return PDFExporter.export(vehicle: vehicle, options: options)
                    case .csv(let options):
                        return try CSVExporter.export(vehicle: vehicle, options: options)
                    }
                }
                if let url {
                    pendingShareItem = ShareItem(url: url)
                    switch request {
                    case .pdf: showingExportOptions = false
                    case .csv: showingCSVExportOptions = false
                    }
                } else {
                    showingExportError = true
                }
            } catch {
                showingExportError = true
            }
        }
    }

    // Menu, including buttons for exporting/sharing vehicle records.
    private var exportMenu: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            Button {
                showingExportOptions = true
            } label: {
                Label("Vehicle History", systemImage: "document")
                Text("PDF Report")
            }
            
            Button {
                showingCSVExportOptions = true
            } label: {
                Label("Raw Data", systemImage: "tablecells")
                Text("CSV Spreadsheets")
            }
        }
        .disabled(activeExport != nil)
        .accessibilityHint("Save or share records for this vehicle")
    }

    @ViewBuilder
    private func destinationView(for section: AppSection, vehicle: Vehicle) -> some View {
        switch section {
        case .maintenance:
            MaintenanceListView(vehicle: vehicle)
        case .repairs:
            RepairsListView(vehicle: vehicle)
        case .fillups:
            FillupsDashboardView(vehicle: vehicle)
        case .customInfo:
            CustomInfoListView(vehicle: vehicle)
        }
    }
}

private struct DashboardFooterButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

private struct DashboardCardGrid: View {
    let sections: [DashboardSectionPreference]
    let columns: [GridItem]
    let spacing: CGFloat
    @ObservedObject var vehicle: Vehicle
    @Binding var activeSheet: ActiveSheet?
    @Binding var selectedSection: AppSection?
    @Binding var servicesForNewLog: [Service]

    private var visibleSections: [DashboardSectionPreference] {
        sections.filter(\.isVisible)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(visibleSections) { preference in
                switch preference.section {
                case .maintenance:
                    MaintenanceCard(
                        vehicle: vehicle,
                        activeSheet: $activeSheet,
                        selectedSection: $selectedSection,
                        servicesForNewLog: $servicesForNewLog
                    )
                case .repairs:
                    RepairsCard(
                        vehicle: vehicle,
                        activeSheet: $activeSheet,
                        selectedSection: $selectedSection
                    )
                case .fillups:
                    FillupsCard(
                        vehicle: vehicle,
                        activesheet: $activeSheet,
                        selectedSection: $selectedSection
                    )
                case .customInfo:
                    CustomInfoCard(
                        vehicle: vehicle,
                        activeSheet: $activeSheet,
                        selectedSection: $selectedSection
                    )
                }
            }
        }
    }
}

// Sheet options for DashboardView
enum ActiveSheet: String, Identifiable {
    case logService, addRepair, addFillup, addCustomInfo, editVehicle
    
    var id: String { rawValue }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let vehicle = Vehicle(context: context)
    vehicle.name = "My Car"
    vehicle.odometer = 12345
    
    return DashboardView(vehicle: vehicle, selectedVehicle: .constant(vehicle))
}
