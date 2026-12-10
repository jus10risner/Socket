//
//  DraftVehicle.swift
//  SocketCD
//
//  Created by Justin Risner on 4/5/24.
//

import SwiftUI

class DraftVehicle: ObservableObject {
    var id: UUID? = nil
    
    @Published var name: String = ""
    @Published var odometer: Int? = nil
    @Published var selectedColor: Color = Color(.socketPurple)
    @Published var photo: Photo?
    @Published var distanceUnit: DistanceUnits
    @Published var volumeUnit: VolumeUnits
    @Published var fuelEconomyUnit: FuelEconomyUnits
    @Published var legacyDistanceUnit: DistanceUnits
    @Published var legacyVolumeUnit: VolumeUnits
    @Published var convertDistanceValues = true
    @Published var convertVolumeValues = true

    let needsLegacyUnitConfirmation: Bool
    let isExistingVehicle: Bool

    private let originalDistanceUnit: DistanceUnits
    private let originalVolumeUnit: VolumeUnits
    private let originalFuelEconomyUnit: FuelEconomyUnits
    private let originalLegacyDistanceUnit: DistanceUnits
    private let originalLegacyVolumeUnit: VolumeUnits
    private let originalOdometer: Int?
    private var expectedUneditedOdometer: Int?
    
    // Initializes with an optional Vehicle, for use in add/edit context
    init(vehicle: Vehicle? = nil) {
        let settings = AppSettingsStore.shared

        if let vehicle {
            id = vehicle.id
            name = vehicle.name
            odometer = vehicle.odometer
            originalOdometer = vehicle.odometer
            expectedUneditedOdometer = vehicle.odometer
            selectedColor = vehicle.backgroundColor
            photo = vehicle.photo
            distanceUnit = vehicle.distanceUnit
            volumeUnit = vehicle.volumeUnit
            fuelEconomyUnit = vehicle.fuelEconomyUnit
            legacyDistanceUnit = vehicle.distanceUnit
            legacyVolumeUnit = vehicle.volumeUnit
            needsLegacyUnitConfirmation = vehicle.distanceUnit_ == nil || vehicle.volumeUnit_ == nil
            isExistingVehicle = true
            originalDistanceUnit = vehicle.distanceUnit
            originalVolumeUnit = vehicle.volumeUnit
            originalFuelEconomyUnit = vehicle.fuelEconomyUnit
            originalLegacyDistanceUnit = vehicle.distanceUnit
            originalLegacyVolumeUnit = vehicle.volumeUnit
        } else {
            originalOdometer = nil
            expectedUneditedOdometer = nil
            distanceUnit = settings.distanceUnit
            volumeUnit = settings.volumeUnit
            fuelEconomyUnit = settings.fuelEconomyUnit
            legacyDistanceUnit = settings.distanceUnit
            legacyVolumeUnit = settings.volumeUnit
            needsLegacyUnitConfirmation = false
            isExistingVehicle = false
            originalDistanceUnit = settings.distanceUnit
            originalVolumeUnit = settings.volumeUnit
            originalFuelEconomyUnit = settings.fuelEconomyUnit
            originalLegacyDistanceUnit = settings.distanceUnit
            originalLegacyVolumeUnit = settings.volumeUnit
        }
    }

    var shouldMigrateMeasurements: Bool {
        isExistingVehicle && (
            distanceUnit != originalDistanceUnit ||
            volumeUnit != originalVolumeUnit ||
            fuelEconomyUnit != originalFuelEconomyUnit ||
            legacyDistanceUnit != originalLegacyDistanceUnit ||
            legacyVolumeUnit != originalLegacyVolumeUnit
        )
    }

    private func convertedOriginalOdometer(source: DistanceUnits, target: DistanceUnits) -> Int? {
        guard let originalOdometer else { return nil }
        let kilometers = MeasurementConverter.kilometers(from: Double(originalOdometer), unit: source)
        return Int(MeasurementConverter.distance(fromKilometers: kilometers, unit: target).rounded())
    }

    func setDistanceUnit(_ newValue: DistanceUnits) {
        guard newValue != distanceUnit else { return }
        if convertDistanceValues, odometer == expectedUneditedOdometer, originalOdometer != nil {
            odometer = convertedOriginalOdometer(source: legacyDistanceUnit, target: newValue)
        } else if convertDistanceValues, let odometer {
            let kilometers = MeasurementConverter.kilometers(from: Double(odometer), unit: distanceUnit)
            self.odometer = Int(MeasurementConverter.distance(
                fromKilometers: kilometers,
                unit: newValue
            ).rounded())
        }
        expectedUneditedOdometer = convertDistanceValues
            ? convertedOriginalOdometer(source: legacyDistanceUnit, target: newValue)
            : originalOdometer
        distanceUnit = newValue
    }

    func setConvertDistanceValues(_ shouldConvert: Bool) {
        guard shouldConvert != convertDistanceValues else { return }
        let wasUnedited = odometer == expectedUneditedOdometer
        convertDistanceValues = shouldConvert
        expectedUneditedOdometer = shouldConvert
            ? convertedOriginalOdometer(source: legacyDistanceUnit, target: distanceUnit)
            : originalOdometer
        if wasUnedited {
            odometer = expectedUneditedOdometer
        }
    }

    func setLegacyDistanceUnit(_ newValue: DistanceUnits) {
        let wasUnedited = odometer == expectedUneditedOdometer
        legacyDistanceUnit = newValue
        expectedUneditedOdometer = convertDistanceValues
            ? convertedOriginalOdometer(source: newValue, target: distanceUnit)
            : originalOdometer
        if wasUnedited {
            odometer = expectedUneditedOdometer
        }
    }
    
    // Determines whether the required information is present
    var canBeSaved: Bool {
        !name.isBlank && odometer.hasValue
    }
}
