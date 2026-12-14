//
//  AppSettingsStore.swift
//  SocketCD
//
//  Created by Justin Risner on 3/13/24.
//

import SwiftUI

struct LegacyVehicleUnits {
    let distance: DistanceUnits
    let volume: VolumeUnits
    let economy: FuelEconomyUnits

    static func load(from defaults: UserDefaults = .standard) -> LegacyVehicleUnits? {
        guard let distance = defaults.string(forKey: "legacyVehicleDistance").flatMap(DistanceUnits.init(rawValue:)),
              let volume = defaults.string(forKey: "legacyVehicleVolume").flatMap(VolumeUnits.init(rawValue:)),
              let economy = defaults.string(forKey: "legacyVehicleEconomy").flatMap(FuelEconomyUnits.init(rawValue:)) else { return nil }
        return LegacyVehicleUnits(distance: distance, volume: volume, economy: economy)
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(distance.rawValue, forKey: "legacyVehicleDistance")
        defaults.set(volume.rawValue, forKey: "legacyVehicleVolume")
        defaults.set(economy.rawValue, forKey: "legacyVehicleEconomy")
    }
}

class AppSettingsStore: ObservableObject {
    
    static let shared = AppSettingsStore()

    // MARK: - AppSettingsView
    
    @AppStorage("distanceUnit") var distanceUnit: DistanceUnits = .miles {
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("fuelEconomyUnit") var fuelEconomyUnit: FuelEconomyUnits = .mpg {
        willSet { objectWillChange.send() }
    }

    @AppStorage("volumeUnit") var volumeUnit: VolumeUnits = .usGallons {
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("fillupCostType") var fillupCostType: FillupCostTypes = .total {
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("showCalculatedCost") var showCalculatedCost: Bool = true { // Determines whether to show total or per-unit cost alongside the fillupCostType preference
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("serviceReminderEnabled") var serviceReminderEnabled: Bool = true {
        willSet { objectWillChange.send() }
    }

    @AppStorage("distanceBeforeMaintenance") var distanceBeforeMaintenance: Int = 500 {
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("daysBeforeMaintenance") var daysBeforeMaintenance: Int = 14 {
        willSet { objectWillChange.send() }
    }

    @AppStorage("odometerReminderEnabled") var odometerReminderEnabled: Bool = false {
        willSet { objectWillChange.send() }
    }

    @AppStorage("odometerReminderIntervalDays") var odometerReminderIntervalDays: Int = 14 {
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("appAppearance") var appAppearance: AppearanceOptions = .automatic {
        willSet { objectWillChange.send() }
    }
    
    @AppStorage("vehicleListIsCompact") var vehicleListIsCompact: Bool = false {
        willSet { objectWillChange.send() }
    }

    init() {
        let defaults = UserDefaults.standard
        preserveLegacyFuelCostDefaultIfNeeded(in: defaults)

        let hasExistingUnitPreferences = defaults.object(forKey: "distanceUnit") != nil
            || defaults.object(forKey: "fuelEconomyUnit") != nil
            || defaults.object(forKey: "volumeUnit") != nil

        let hasExistingInstallation = defaults.string(forKey: "savedAppVersion")?.isEmpty == false
            || (defaults.object(forKey: "welcomeViewPresented") != nil
                && !defaults.bool(forKey: "welcomeViewPresented"))

        if defaults.object(forKey: "odometerReminderEnabled") == nil {
            odometerReminderEnabled = !hasExistingInstallation && !hasExistingUnitPreferences
        }

        // Record this before new-install regional defaults are written. A missing
        // preference on an older installation means the old app's default.
        if defaults.object(forKey: "legacyUnitsSetupInitialized") == nil {
            if hasExistingInstallation {
                let oldDistance = distanceUnit
                let oldEconomy = fuelEconomyUnit
                let oldVolume: VolumeUnits = switch oldEconomy {
                case .mpg, .kmGal: .usGallons
                case .mpgImperial: .imperialGallons
                case .kmL, .L100km: .liters
                }
                let needsUKConfirmation = Locale.current.region?.identifier == "GB" && oldEconomy == .mpg
                if !needsUKConfirmation {
                    LegacyVehicleUnits(distance: oldDistance, volume: oldVolume, economy: oldEconomy).save()
                }
                defaults.set(needsUKConfirmation, forKey: "legacyUnitsNeedUKConfirmation")
            }
            defaults.set(true, forKey: "legacyUnitsSetupInitialized")
        }

        if !hasExistingUnitPreferences && !hasExistingInstallation {
            applyRegionalUnitDefaults()
        } else if defaults.object(forKey: "volumeUnit") == nil {
            switch fuelEconomyUnit {
            case .mpg, .kmGal:
                volumeUnit = .usGallons
            case .mpgImperial:
                volumeUnit = .imperialGallons
            case .kmL, .L100km:
                volumeUnit = .liters
            }
        }
    }

    private func preserveLegacyFuelCostDefaultIfNeeded(in defaults: UserDefaults) {
        guard defaults.object(forKey: "fillupCostType") == nil else { return }

        let completedOnboarding = defaults.bool(forKey: "welcomeViewPresented") == false
            && defaults.object(forKey: "welcomeViewPresented") != nil
        let hasSavedAppVersion = defaults.string(forKey: "savedAppVersion")?.isEmpty == false

        if completedOnboarding || hasSavedAppVersion {
            defaults.set(FillupCostTypes.perUnit.rawValue, forKey: "fillupCostType")
        }
    }

    private func applyRegionalUnitDefaults(locale: Locale = .current) {
        switch locale.region?.identifier {
        case "US":
            distanceUnit = .miles
            volumeUnit = .usGallons
            fuelEconomyUnit = .mpg
        case "GB", "UK":
            distanceUnit = .miles
            volumeUnit = .liters
            fuelEconomyUnit = .mpgImperial
        default:
            distanceUnit = .kilometers
            volumeUnit = .liters
            fuelEconomyUnit = .L100km
        }
    }
    
    
    // MARK: - Onboarding & What's New
    
    // Shows WelcomeView immediately on first launch of app; toggles to false on dismiss
    @AppStorage("welcomeViewPresented") var welcomeViewShouldPresent: Bool = true
    
    // Used to determine whether the user has agreed to the terms of use
    @AppStorage("termsOfUseAccepted") var termsOfUseAccepted: Bool = false
    
    // Used to determine whether the user has launched the app since the most recent update was released
    @AppStorage("savedAppVersion") var savedAppVersion: String = ""
    
    
    // MARK: - Helpers
    
    // Opens the Settings app and navigates to Socket's system settings (camera access, etc.)
    static func openSocketSettings() async {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            await UIApplication.shared.open(url)
        }
    }
}
