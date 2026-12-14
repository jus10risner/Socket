//
//  ContentView.swift
//  SocketCD
//
//  Created by Justin Risner on 3/12/24.
//

import CoreData
import DeclaredAgeRange
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @Environment(\.managedObjectContext) private var managedObjectContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Vehicle.displayOrder, ascending: true)]) var vehicles: FetchedResults<Vehicle>
    
    @AppStorage("lastSelectedVehicleID") var lastSelectedVehicleID: String = ""
    @State private var onboardingSheet: ActiveOnboardingSheet?
    @State private var selectedVehicle: Vehicle?
    @State private var columnVisibility: NavigationSplitViewVisibility = .doubleColumn
    @State private var isAgeRangeCheckReady = false
    @State private var showingLegacyFuelSetup = false
    @State private var offeredLegacyFuelSetup = false
    @State private var showingRestoredUnitsSetup = false
    @State private var isAssigningLegacyUnits = false
    
    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            VehicleListView(selectedVehicle: $selectedVehicle, usesExpandedNavigation: horizontalSizeClass == .regular)
                .onChange(of: notificationBadgeNumber, initial: true) {
                    // Sets the app icon's notification badge number
                    UNUserNotificationCenter.current().setBadgeCount(notificationBadgeNumber)
                }
        } detail: {
            if let vehicle = selectedVehicle {
                DashboardView(vehicle: vehicle, selectedVehicle: $selectedVehicle)
                    .id(vehicle.objectID)
            } else {
                emptyDetailListView
            }
        }
        .navigationSplitViewStyle(.balanced)
        .ageRangeComplianceCheck(isReady: isAgeRangeCheckReady) {
            requestNotificationPermission()
        }
        .onAppear {
            checkForOnboardingViewsToShow()

            if onboardingSheet == nil {
                isAgeRangeCheckReady = true
            }
            
            if let lastSelectedVehicle {
                selectedVehicle = lastSelectedVehicle
            } else if UIDevice.current.userInterfaceIdiom == .pad {
                selectedVehicle = vehicles.first
            }
        }
        .onChange(of: vehicles.count, initial: true) {
            offerLegacyFuelSetupIfNeeded()
        }
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: .NSManagedObjectContextObjectsDidChange,
                object: managedObjectContext
            ) {
                offerLegacyFuelSetupIfNeeded()
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: .NSManagedObjectContextDidSave,
                object: managedObjectContext
            ) {
                offerLegacyFuelSetupIfNeeded()
            }
        }
        .onChange(of: isAgeRangeCheckReady) {
            offerLegacyFuelSetupIfNeeded()
        }
        .onChange(of: selectedVehicle) { _ , value in
            lastSelectedVehicleID = value?.id?.uuidString ?? ""
        }
        .sheet(isPresented: $showingLegacyFuelSetup, onDismiss: offerLegacyFuelSetupIfNeeded) {
            LegacyVehicleUnitsView(vehicles: Array(vehicles), isUKConfirmation: true)
        }
        .sheet(isPresented: $showingRestoredUnitsSetup, onDismiss: offerLegacyFuelSetupIfNeeded) {
            LegacyVehicleUnitsView(vehicles: Array(vehicles), isUKConfirmation: false)
        }
        .sheet(item: $onboardingSheet, onDismiss: onboardingDidDismiss) { sheet in
            switch sheet {
            case .welcome:
                WelcomeView()
                    .onDisappear {
                        settings.welcomeViewShouldPresent = false
                        settings.savedAppVersion = AppInfo().version
                        print("Welcome dismissed! App version updated!")
                    }
            case .whatsNew:
                WhatsNewView()
                    .onDisappear {
                        settings.savedAppVersion = AppInfo().version
                        print("What's New dismissed! App version updated!")
                    }
            }
        }
    }
    
    
    // MARK: - Views
    
    private var emptyDetailListView: some View {
        Group {
            if vehicles.isEmpty {
                ContentUnavailableView("Add a Vehicle", systemImage: "arrow.left", description: Text("To get started, add a vehicle to your list."))
                    .symbolEffect(.pulse)
            } else {
                ContentUnavailableView("No Vehicle Selected", systemImage: "car.2.fill", description: Text("Choose a vehicle to see details here."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(" ")
                    .opacity(0)
            }
        }
        .navigationBarTitleDisplayMode(.large)
    }
    
    
    // MARK: - Computed Properties
    
    private var lastSelectedVehicle: Vehicle? {
        guard let uuid = UUID(uuidString: lastSelectedVehicleID) else { return nil }
        return vehicles.first { $0.id == uuid }
    }
    
    // Badge number for the app icon
    private var notificationBadgeNumber: Int {
        guard settings.serviceReminderEnabled else { return 0 }
        let allServices = vehicles.flatMap { $0.sortedServicesArray }
        let servicesDue = allServices.filter { $0.serviceStatus == .due || $0.serviceStatus == .overDue }
        
        return servicesDue.count
    }

    // MARK: - Methods

    private func onboardingDidDismiss() {
        isAgeRangeCheckReady = true
        offerLegacyFuelSetupIfNeeded()
    }

    private func offerLegacyFuelSetupIfNeeded() {
        guard isAgeRangeCheckReady, onboardingSheet == nil, !showingLegacyFuelSetup,
              !showingRestoredUnitsSetup, !isAssigningLegacyUnits else { return }
        let legacyVehicles = vehicles.filter {
            $0.distanceUnit_ == nil || $0.volumeUnit_ == nil || $0.fuelEconomyUnit_ == nil
        }
        guard !legacyVehicles.isEmpty else { return }

        if let units = LegacyVehicleUnits.load() {
            // Do not save or roll back unrelated changes in the view context.
            guard !managedObjectContext.hasChanges else { return }
            isAssigningLegacyUnits = true
            do {
                try assignLegacyUnits(units, to: legacyVehicles, in: managedObjectContext)
            } catch {
                print("⚠️ Failed to assign existing vehicle units: \(error.localizedDescription)")
            }
            isAssigningLegacyUnits = false
        } else if !offeredLegacyFuelSetup {
            if UserDefaults.standard.bool(forKey: "legacyUnitsNeedUKConfirmation") {
                guard legacyVehicles.contains(where: { !$0.sortedFillupsArray.isEmpty }) else { return }
                showingLegacyFuelSetup = true
            } else {
                showingRestoredUnitsSetup = true
            }
            offeredLegacyFuelSetup = true
        }
    }
    
    // Splits the app version number into an array of Int (used in checkForOnboardingViewsToShow)
    private func parseVersion(_ version: String) -> [Int] {
        version.split(separator: ".").compactMap { Int($0) }
    }
    
    // Determines whether to display onboarding views and which to display
    private func checkForOnboardingViewsToShow() {
        let current = parseVersion(AppInfo().version)
        let previous = parseVersion(settings.savedAppVersion)
        
        // Are the app versions different?
        let isDifferent = current != previous
        
        // Do the versions have the same major and minor versions (e.g. 2.1)?
        let sameMajorMinor: Bool = {
            guard current.count >= 2, previous.count >= 2 else { return false }
            return current[0] == previous[0] && current[1] == previous[1]
        }()
        
        // Are the versions different, but with the same major and minor versions (e.g. 2.1.1 vs 2.1.2)?
        let isPatchUpdate = isDifferent && sameMajorMinor
        
        if settings.welcomeViewShouldPresent {
            onboardingSheet = .welcome
            print("Showing Welcome view")
        } else if isDifferent && !isPatchUpdate {
            onboardingSheet = .whatsNew
            print("Showing What's New view")
        } else {
            print("No onboarding sheet necessary")
        }
    }
    
    // Asks the user for permission to display notifications
    private func requestNotificationPermission() {
        let center = UNUserNotificationCenter.current()
        
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .badge, .sound]) { success, error in
                    if success {
                        print("Notification permission granted.")
                        Task {
                            await NotificationManager.shared.refreshAllNotifications()
                        }
                    } else if let error = error {
                        print("Notification permission error: \(error.localizedDescription)")
                    } else {
                        print("Notification permission not granted.")
                    }
                }
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func ageRangeComplianceCheck(
        isReady: Bool,
        onCompletion: @escaping () -> Void
    ) -> some View {
        if #available(iOS 26.2, *) {
            modifier(AgeRangeComplianceModifier(isReady: isReady, onCompletion: onCompletion))
        } else {
            self.onChange(of: isReady) { _, ready in
                if ready {
                    onCompletion()
                }
            }
        }
    }
}

@available(iOS 26.2, *)
private struct AgeRangeComplianceModifier: ViewModifier {
    @Environment(\.requestAgeRange) private var requestAgeRange

    let isReady: Bool
    let onCompletion: () -> Void

    @State private var didCheckAgeRange = false

    func body(content: Content) -> some View {
        content
            .task(id: isReady) {
                guard isReady, !didCheckAgeRange else { return }
                didCheckAgeRange = true

                defer { onCompletion() }

                do {
                    let isEligible = try await AgeRangeService.shared.isEligibleForAgeFeatures

#if DEBUG
                    print("[Age Assurance] Eligible for age features: \(isEligible)")
#endif

                    guard isEligible else { return }

                    if #available(iOS 26.4, *) {
                        let requiredFeatures = try await AgeRangeService.shared.requiredRegulatoryFeatures

#if DEBUG
                        print("[Age Assurance] Required regulatory features: \(requiredFeatures)")
#endif

                        guard requiredFeatures.contains(.declaredAgeRangeRequired) else { return }
                    }

                    let response = try await requestAgeRange(ageGates: 13, 16, 18)

#if DEBUG
                    print("[Age Assurance] Age-range response: \(response)")
#endif
                } catch {
#if DEBUG
                    print("[Age Assurance] Request failed: \(error.localizedDescription)")
#endif
                }
            }
    }
}

// Only unit attributes change here; the measurements retain their original values.
func assignLegacyUnits(_ units: LegacyVehicleUnits, to vehicles: [Vehicle], in context: NSManagedObjectContext) throws {
    guard !context.hasChanges else { throw LegacyUnitsSaveError.pendingChanges }
    for vehicle in vehicles {
        if vehicle.distanceUnit_ == nil { vehicle.distanceUnit = units.distance }
        if vehicle.volumeUnit_ == nil { vehicle.volumeUnit = units.volume }
        if vehicle.fuelEconomyUnit_ == nil { vehicle.fuelEconomyUnit = units.economy }
    }
    do {
        if context.hasChanges { try context.save() }
    } catch {
        context.rollback()
        throw error
    }
}

private enum LegacyUnitsSaveError: Error {
    case pendingChanges
}

private struct LegacyVehicleUnitsView: View {
    let vehicles: [Vehicle]
    let isUKConfirmation: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var distance: DistanceUnits
    @State private var volume: VolumeUnits
    @State private var economy: FuelEconomyUnits
    @State private var showingSaveError = false
    @State private var hasBottomSafeArea = true

    init(vehicles: [Vehicle], isUKConfirmation: Bool) {
        self.vehicles = vehicles
        self.isUKConfirmation = isUKConfirmation
        let settings = AppSettingsStore.shared
        _distance = State(initialValue: settings.distanceUnit)
        _volume = State(initialValue: isUKConfirmation ? .imperialGallons : settings.volumeUnit)
        _economy = State(initialValue: isUKConfirmation ? .mpgImperial : settings.fuelEconomyUnit)
    }

    var body: some View {
        NavigationStack {
            Form {
                ContentUnavailableView {
                    Label {
                        Text("Check Your Units")
                    } icon: {
                        Image(systemName: "ruler")
                            .foregroundStyle(.accent)
                    }
                } description: {
                    Text("Confirm the units you used when saving your existing records so your calculations stay accurate.")
                }
                .padding(.top, 40)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                
                Section {
                    if !isUKConfirmation {
                        Picker("Distance", selection: $distance) {
                            ForEach(DistanceUnits.allCases, id: \.self) { unit in
                                Text(unit.rawValue.capitalized).tag(unit)
                            }
                        }
                    }
                    
                    Picker("Fuel Volume", selection: $volume) {
                        ForEach(VolumeUnits.allCases, id: \.self) { unit in
                            Text(unit.settingsName).tag(unit)
                        }
                    }
                    
                    Picker("Fuel Economy", selection: $economy) {
                        ForEach(FuelEconomyUnits.allCases, id: \.self) { unit in
                            Text(unit.settingsName).tag(unit)
                        }
                    }
                } footer: {
                    Text("Your saved numbers won't be changed—this only labels your existing records. You can change units anytime when editing a vehicle.")
                }
            }
            .listSectionSpacing(0)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(true)
            .safeAreaInset(edge: .bottom) {
                BottomButtonBar {
                    BottomButton("Confirm") {
                        save()
                    }
                    .tint(.prominentButtonTint)
                }
            }
            .alert("Unable to Save Changes", isPresented: $showingSaveError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Your changes were not saved. Please try again.")
            }
        }
    }

    private func save() {
        let units = LegacyVehicleUnits(distance: distance, volume: volume, economy: economy)
        do {
            try assignLegacyUnits(units, to: vehicles, in: context)
            units.save()
            UserDefaults.standard.set(false, forKey: "legacyUnitsNeedUKConfirmation")
            dismiss()
        } catch {
            showingSaveError = true
        }
    }
}

private enum ActiveOnboardingSheet: String, Identifiable {
    case welcome, whatsNew
    
    var id: String { rawValue }
}

#Preview {
    ContentView()
        .environmentObject(AppSettingsStore())
}
