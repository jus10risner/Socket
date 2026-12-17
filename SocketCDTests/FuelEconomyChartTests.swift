//
//  FuelEconomyChartTests.swift
//  SocketCDTests
//

import CoreData
import Testing
@testable import SocketCD

@Suite("Fuel Economy Chart Tests")
@MainActor
struct FuelEconomyChartTests {
    @Test func assigningLegacyUnitsPreservesValuesAndExistingVehicleUnits() throws {
        let controller = TestDataController()
        let context = controller.context
        let legacy = Vehicle(context: context)
        legacy.odometer = 123_456
        let fillup = Fillup(context: context)
        fillup.vehicle = legacy
        fillup.odometer = 123_400
        fillup.volume = 9.283
        fillup.pricePerUnit = 3.71
        let configured = Vehicle(context: context)
        configured.distanceUnit = .kilometers
        configured.volumeUnit = .liters
        configured.fuelEconomyUnit = .L100km
        try context.save()

        let units = LegacyVehicleUnits(distance: .miles, volume: .usGallons, economy: .mpg)
        try assignLegacyUnits(units, to: [legacy, configured], in: context)

        #expect(legacy.distanceUnit == .miles)
        #expect(legacy.volumeUnit == .usGallons)
        #expect(legacy.fuelEconomyUnit == .mpg)
        #expect(legacy.odometer == 123_456)
        #expect(fillup.odometer == 123_400)
        #expect(fillup.volume == 9.283)
        #expect(fillup.pricePerUnit == 3.71)
        #expect(configured.distanceUnit == .kilometers)
        #expect(configured.volumeUnit == .liters)
        #expect(configured.fuelEconomyUnit == .L100km)

        let arrivingLater = Vehicle(context: context)
        arrivingLater.odometer = 42_000
        try context.save()
        try assignLegacyUnits(units, to: [arrivingLater], in: context)
        #expect(arrivingLater.distanceUnit == .miles)
        #expect(arrivingLater.volumeUnit == .usGallons)
        #expect(arrivingLater.odometer == 42_000)
    }

    @Test func consecutiveFullTanksProduceOnePoint() {
        let fixture = makeFillups([
            (100, 10, .fullTank),
            (200, 10, .fullTank)
        ])

        let points = ChartPoint.make(from: fixture.fillups, unit: .kmL)

        #expect(points.count == 1)
        #expect(points[0].value == 10)
    }

    @Test func partialFillsAreCombinedWithTheNextFullTank() {
        let fixture = makeFillups([
            (100, 10, .fullTank),
            (150, 5, .partialFill),
            (220, 7, .fullTank)
        ])

        let points = ChartPoint.make(from: fixture.fillups, unit: .kmL)

        #expect(points.count == 1)
        #expect(points[0].value == 10)
    }

    @Test func missedFillStartsANewBaselineForTheNextFullTank() {
        let fixture = makeFillups([
            (100, 10, .fullTank),
            (150, 5, .missedFill),
            (200, 10, .fullTank),
            (300, 10, .fullTank)
        ])

        let points = ChartPoint.make(from: fixture.fillups, unit: .kmL)

        #expect(points.count == 2)
        #expect(points[0].value == 5)
        #expect(points[1].value == 10)
    }

    @Test func litersPerHundredKilometersUsesInverseFormula() {
        let fixture = makeFillups([
            (100, 10, .fullTank),
            (300, 16, .fullTank)
        ])

        let points = ChartPoint.make(from: fixture.fillups, unit: .L100km)

        #expect(points.count == 1)
        #expect(points[0].value == 8)
    }

    @Test func invalidVolumeDoesNotProduceAChartPoint() {
        let fixture = makeFillups([
            (100, 10, .fullTank),
            (200, 0, .fullTank)
        ])

        let points = ChartPoint.make(from: fixture.fillups, unit: .kmL)

        #expect(points.isEmpty)
    }

    @Test func aggregateUsesTotalDistanceAndVolume() {
        let fixture = makeFillups([
            (100, 10, .fullTank),
            (200, 10, .fullTank),
            (500, 20, .fullTank)
        ])
        let points = ChartPoint.make(from: fixture.fillups, unit: .kmL)

        let average = ChartPoint.aggregateFuelEconomy(
            from: points,
            unit: .kmL
        )

        #expect(average != nil)
        #expect(abs((average ?? 0) - 13.333) < 0.001)
    }

    @Test func imperialMPGUsesImperialGallons() {
        let value = MeasurementConverter.fuelEconomy(
            distanceKilometers: 100,
            volumeLiters: 10,
            unit: .mpgImperial
        )

        #expect(abs(value - 28.248) < 0.001)
    }

    @Test func volumeAndPriceConversionPreservesTotalCost() {
        let gallons = 10.0
        let pricePerGallon = 3.50
        let liters = MeasurementConverter.liters(from: gallons, unit: .usGallons)
        let pricePerLiter = MeasurementConverter.pricePerLiter(from: pricePerGallon, unit: .usGallons)

        #expect(abs(liters * pricePerLiter - gallons * pricePerGallon) < 0.000_001)
    }

    @Test func allFuelEconomyConversionsUseCanonicalMeasurements() {
        let distance = 160.9344
        let volume = 37.85411784

        #expect(abs(MeasurementConverter.fuelEconomy(distanceKilometers: distance, volumeLiters: volume, unit: .mpg) - 10) < 0.000_001)
        #expect(abs(MeasurementConverter.fuelEconomy(distanceKilometers: distance, volumeLiters: volume, unit: .mpgImperial) - 12.009_49) < 0.000_01)
        #expect(abs(MeasurementConverter.fuelEconomy(distanceKilometers: distance, volumeLiters: volume, unit: .kmL) - 4.251_44) < 0.000_01)
        #expect(abs(MeasurementConverter.fuelEconomy(distanceKilometers: distance, volumeLiters: volume, unit: .L100km) - 23.521_46) < 0.000_01)
        #expect(abs(MeasurementConverter.fuelEconomy(distanceKilometers: distance, volumeLiters: volume, unit: .kmGal) - 16.093_44) < 0.000_01)
    }

    @Test func distanceAndVolumeConversionsRoundTrip() {
        for unit in DistanceUnits.allCases {
            let displayed = MeasurementConverter.distance(fromKilometers: 12_345.678, unit: unit)
            let restored = MeasurementConverter.kilometers(from: displayed, unit: unit)
            #expect(abs(restored - 12_345.678) < 0.000_001)
        }

        for unit in VolumeUnits.allCases {
            let displayed = MeasurementConverter.volume(fromLiters: 45.678, unit: unit)
            let restored = MeasurementConverter.liters(from: displayed, unit: unit)
            #expect(abs(restored - 45.678) < 0.000_001)
        }
    }

    @Test func editingVehicleAndChangingDistanceUnitConvertsWholeDistances() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.distanceUnit = .kilometers
        vehicle.volumeUnit = .liters
        vehicle.fuelEconomyUnit = .L100km
        vehicle.odometer = 102

        let draft = DraftVehicle(vehicle: vehicle)
        draft.name = "Updated Name"
        vehicle.updateAndSave(draftVehicle: draft)

        #expect(vehicle.odometer == 102)

        let milesDraft = DraftVehicle(vehicle: vehicle)
        milesDraft.setDistanceUnit(.miles)
        vehicle.updateAndSave(draftVehicle: milesDraft)

        #expect(vehicle.distanceUnit == .miles)

        #expect(vehicle.odometer == 63)
        let kilometersDraft = DraftVehicle(vehicle: vehicle)
        kilometersDraft.setDistanceUnit(.kilometers)
        vehicle.updateAndSave(draftVehicle: kilometersDraft)
        #expect(vehicle.odometer == 101)
    }

    @Test func legacyUSMeasurementsAreNormalizedForCalculations() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .usGallons
        vehicle.fuelEconomyUnit = .mpg

        let first = Fillup(context: context)
        first.vehicle = vehicle
        first.date = Date(timeIntervalSince1970: 0)
        first.odometer = 100
        first.volume = 10
        first.fillType = .fullTank

        let second = Fillup(context: context)
        second.vehicle = vehicle
        second.date = Date(timeIntervalSince1970: 1)
        second.odometer = 200
        second.volume = 10
        second.fillType = .fullTank

        let points = ChartPoint.make(from: [first, second], unit: .mpg)

        #expect(points.count == 1)
        #expect(abs(points[0].value - 10) < 0.000_001)
    }

    @Test func changingALegacyVehicleToUKMigratesOnlyThatVehicle() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Legacy Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .usGallons
        vehicle.fuelEconomyUnit = .mpg
        vehicle.odometer = 200

        let untouchedVehicle = Vehicle(context: context)
        untouchedVehicle.distanceUnit = .miles
        untouchedVehicle.volumeUnit = .usGallons
        untouchedVehicle.fuelEconomyUnit = .mpg
        untouchedVehicle.odometer = 500

        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 200
        fillup.volume = 10
        fillup.pricePerUnit = 3.50

        let draft = DraftVehicle(vehicle: vehicle)
        draft.volumeUnit = .liters
        draft.fuelEconomyUnit = .mpgImperial
        vehicle.updateAndSave(draftVehicle: draft)

        #expect(vehicle.distanceUnit == .miles)
        #expect(vehicle.volumeUnit == .liters)
        #expect(vehicle.fuelEconomyUnit == .mpgImperial)
        #expect(vehicle.odometer == 200)
        #expect(abs(fillup.volume - 37.854_117_84) < 0.000_001)
        #expect(abs((fillup.totalCost ?? 0) - 35) < 0.000_001)
        #expect(untouchedVehicle.odometer == 500)
    }

    @Test func confirmedLegacyLitersAreNotTreatedAsGallons() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "UK Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .usGallons
        vehicle.fuelEconomyUnit = .mpg
        vehicle.odometer = 200

        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 200
        fillup.volume = 10

        let draft = DraftVehicle(vehicle: vehicle)
        draft.volumeUnit = .liters
        draft.fuelEconomyUnit = .mpgImperial
        draft.legacyVolumeUnit = .liters
        vehicle.updateAndSave(draftVehicle: draft)

        #expect(abs(fillup.volume - 10) < 0.000_001)
    }

    @Test func productionModelStoreUpgradePreservesMeasurements() throws {
        let modelBundle = Bundle(for: Vehicle.self)
        let modelDirectory = try #require(modelBundle.url(forResource: "SocketDataModel", withExtension: "momd"))
        let legacyModel = try #require(NSManagedObjectModel(contentsOf: modelDirectory.appendingPathComponent("SocketDataModel_V2.mom")))
        let currentModel = try #require(NSManagedObjectModel(contentsOf: modelDirectory))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("Vehicle.sqlite")

        let legacyCoordinator = NSPersistentStoreCoordinator(managedObjectModel: legacyModel)
        let legacyStore = try legacyCoordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: storeURL)
        let legacyContext = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        legacyContext.persistentStoreCoordinator = legacyCoordinator
        let vehicle = NSEntityDescription.insertNewObject(forEntityName: "Vehicle", into: legacyContext)
        vehicle.setValue(UUID(), forKey: "id")
        vehicle.setValue("Legacy", forKey: "name_")
        vehicle.setValue(Int64(123_456), forKey: "odometer_")
        let fillup = NSEntityDescription.insertNewObject(forEntityName: "Fillup", into: legacyContext)
        fillup.setValue(UUID(), forKey: "id")
        fillup.setValue(Int64(123_400), forKey: "odometer_")
        fillup.setValue(9.283, forKey: "volume_")
        fillup.setValue(3.499, forKey: "pricePerUnit_")
        fillup.setValue(vehicle, forKey: "vehicle")
        try legacyContext.save()
        legacyContext.reset()
        try legacyCoordinator.remove(legacyStore)

        let currentCoordinator = NSPersistentStoreCoordinator(managedObjectModel: currentModel)
        let currentStore = try currentCoordinator.addPersistentStore(
            ofType: NSSQLiteStoreType,
            configurationName: nil,
            at: storeURL,
            options: [
                NSMigratePersistentStoresAutomaticallyOption: true,
                NSInferMappingModelAutomaticallyOption: true
            ]
        )
        defer { try? currentCoordinator.remove(currentStore) }
        let currentContext = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        currentContext.persistentStoreCoordinator = currentCoordinator
        let vehicles = try currentContext.fetch(Vehicle.fetchRequest())
        let upgraded = try #require(vehicles.first)
        let upgradedFillup = try #require(upgraded.sortedFillupsArray.first)
        #expect(upgraded.odometer_ == 123_456)
        #expect(upgradedFillup.odometer_ == 123_400)
        #expect(upgradedFillup.volume_ == 9.283)
        #expect(upgradedFillup.pricePerUnit_ == 3.499)
        #expect(upgraded.distanceUnit_ == nil)
        #expect(upgraded.volumeUnit_ == nil)
    }

    @Test func correctingLegacyDistanceUnitKeepsTheDraftOdometerConsistent() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .kilometers
        vehicle.volumeUnit = .liters
        vehicle.odometer = 100

        let draft = DraftVehicle(vehicle: vehicle)
        draft.setLegacyDistanceUnit(.miles)
        #expect(draft.odometer == 161)
        #expect(vehicle.odometer_ == 100)
        #expect(vehicle.updateAndSave(draftVehicle: draft))
        #expect(vehicle.odometer_ == 161)
    }

    @Test func changingEconomyOnlyLeavesStoredMeasurementsUntouched() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .liters
        vehicle.fuelEconomyUnit = .L100km
        vehicle.odometer = 200

        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 200
        fillup.volume = 9.283
        fillup.pricePerUnit = 1.529

        let draft = DraftVehicle(vehicle: vehicle)
        draft.fuelEconomyUnit = .mpgImperial
        #expect(vehicle.updateAndSave(draftVehicle: draft))
        #expect(vehicle.odometer_ == 200)
        #expect(fillup.odometer_ == 200)
        #expect(fillup.volume_ == 9.283)
        #expect(fillup.pricePerUnit_ == 1.529)
        #expect(vehicle.fuelEconomyUnit == .mpgImperial)
    }

    @Test func changingUnitsConvertsRelatedValuesAndPreservesTotalCost() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .imperialGallons
        vehicle.fuelEconomyUnit = .mpgImperial
        vehicle.odometer = 200

        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 100
        fillup.volume = 9.283
        fillup.pricePerUnit = 5.5
        let originalCost = try #require(fillup.totalCost)

        let repair = Repair(context: context)
        repair.vehicle = vehicle
        repair.odometer = 120

        let service = Service(context: context)
        service.vehicle = vehicle
        service.distanceInterval = 1_000
        service.lastScheduledNotificationOdometer = 130
        let record = ServiceRecord(context: context)
        record.service = service
        record.odometer = 150
        let log = ServiceLog(context: context)
        record.serviceLog = log
        log.odometer = 150

        let draft = DraftVehicle(vehicle: vehicle)
        draft.setDistanceUnit(.kilometers)
        draft.volumeUnit = .liters
        #expect(vehicle.updateAndSave(draftVehicle: draft))
        #expect(vehicle.odometer == 322)
        #expect(fillup.odometer == 161)
        #expect(repair.odometer == 193)
        #expect(service.distanceInterval == 1_609)
        #expect(service.lastScheduledNotificationOdometer == 209)
        #expect(record.odometer == 241)
        #expect(log.odometer == 241)
        #expect(abs(fillup.volume - 9.283 * 4.54609) < 0.000_001)
        #expect(abs((fillup.totalCost ?? 0) - originalCost) < 0.000_001)
    }

    @Test func litersCanBeUsedWithEitherGallonsBasedFuelEconomy() {
        let controller = TestDataController()
        let vehicle = Vehicle(context: controller.context)
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .liters
        vehicle.fuelEconomyUnit = .mpg
        let first = Fillup(context: controller.context)
        first.vehicle = vehicle
        first.date = Date(timeIntervalSince1970: 1)
        first.odometer = 100
        first.volume = 10
        first.fillType = .fullTank
        let second = Fillup(context: controller.context)
        second.vehicle = vehicle
        second.date = Date(timeIntervalSince1970: 2)
        second.odometer = 200
        second.volume = 10
        second.fillType = .fullTank

        #expect(abs(second.fuelEconomy() - 37.85411784) < 0.000_001)
        vehicle.fuelEconomyUnit = .mpgImperial
        #expect(abs(second.fuelEconomy() - 45.4609) < 0.000_001)
        #expect(second.volume == 10)
    }

    @Test func correctingUnitsCanKeepDistancesAndConvertFuelIndependently() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .usGallons
        vehicle.fuelEconomyUnit = .mpg
        vehicle.odometer = 100
        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 90
        fillup.volume = 10
        fillup.pricePerUnit = 4
        let service = Service(context: context)
        service.vehicle = vehicle
        service.distanceInterval = 5_000

        let draft = DraftVehicle(vehicle: vehicle)
        draft.setDistanceUnit(.kilometers)
        #expect(draft.odometer == 161)
        draft.setConvertDistanceValues(false)
        #expect(draft.odometer == 100)
        draft.volumeUnit = .liters
        #expect(vehicle.updateAndSave(draftVehicle: draft))

        #expect(vehicle.distanceUnit == .kilometers)
        #expect(vehicle.odometer == 100)
        #expect(fillup.odometer == 90)
        #expect(service.distanceInterval == 5_000)
        #expect(vehicle.volumeUnit == .liters)
        #expect(abs(fillup.volume - 37.85411784) < 0.000_001)
        #expect(abs((fillup.totalCost ?? 0) - 40) < 0.000_001)
    }

    @Test func correctingVolumeKeepsFuelAndPriceWhileConvertingDistance() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .usGallons
        vehicle.fuelEconomyUnit = .mpg
        vehicle.odometer = 100
        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 90
        fillup.volume = 9.283
        fillup.pricePerUnit = 1.53

        let draft = DraftVehicle(vehicle: vehicle)
        draft.setDistanceUnit(.kilometers)
        draft.volumeUnit = .liters
        draft.convertVolumeValues = false
        #expect(vehicle.updateAndSave(draftVehicle: draft))

        #expect(vehicle.odometer == 161)
        #expect(fillup.odometer == 145)
        #expect(fillup.volume == 9.283)
        #expect(fillup.pricePerUnit == 1.53)
        #expect(vehicle.volumeUnit == .liters)
    }

    @Test func changingConversionChoicePreservesAnEditedOdometer() {
        let controller = TestDataController()
        let vehicle = Vehicle(context: controller.context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.odometer = 100
        let draft = DraftVehicle(vehicle: vehicle)
        draft.setDistanceUnit(.kilometers)
        draft.odometer = 170
        draft.setConvertDistanceValues(false)
        #expect(draft.odometer == 170)
        #expect(vehicle.updateAndSave(draftVehicle: draft))
        #expect(vehicle.odometer == 170)
    }

    @Test func fuelVolumeRoundTripRetainsEnteredValueForDetailAndEditing() {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .usGallons
        vehicle.fuelEconomyUnit = .mpg
        vehicle.odometer = 100
        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.volume = 9.283
        fillup.pricePerUnit = 3.499

        let liters = DraftVehicle(vehicle: vehicle)
        liters.volumeUnit = .liters
        #expect(vehicle.updateAndSave(draftVehicle: liters))
        let gallons = DraftVehicle(vehicle: vehicle)
        gallons.volumeUnit = .usGallons
        #expect(vehicle.updateAndSave(draftVehicle: gallons))

        let locale = Locale(identifier: "en_US")
        #expect(fillup.volume.formatted(.number.precision(.fractionLength(0...3)).locale(locale)) == "9.283")
        #expect(fillup.volume.inputText(locale: locale) == "9.283")
    }

    @Test func failedUnitChangeRollsBackConvertedValues() throws {
        let controller = TestDataController()
        let parent = controller.context
        let vehicle = Vehicle(context: parent)
        vehicle.name = "Car"
        vehicle.distanceUnit = .miles
        vehicle.volumeUnit = .imperialGallons
        vehicle.fuelEconomyUnit = .mpgImperial
        vehicle.odometer = 100
        let fillup = Fillup(context: parent)
        fillup.vehicle = vehicle
        fillup.odometer = 90
        fillup.volume = 9.283
        fillup.pricePerUnit = 5.5
        try parent.save()

        let child = FailingSaveContext(concurrencyType: .mainQueueConcurrencyType)
        child.parent = parent
        let childVehicle = try #require(try child.existingObject(with: vehicle.objectID) as? Vehicle)
        let draft = DraftVehicle(vehicle: childVehicle)
        draft.setDistanceUnit(.kilometers)
        draft.volumeUnit = .liters
        #expect(!childVehicle.updateAndSave(draftVehicle: draft))
        #expect(vehicle.odometer == 100)
        #expect(vehicle.distanceUnit == .miles)
        #expect(fillup.volume == 9.283)
        #expect(fillup.pricePerUnit == 5.5)
        #expect(childVehicle.odometer == 100)
        #expect(childVehicle.volumeUnit == .imperialGallons)
    }

    @Test func confirmingUKGallonsWithoutChangingVolumePreservesValues() throws {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.distanceUnit = .miles
        let fillup = Fillup(context: context)
        fillup.vehicle = vehicle
        fillup.odometer = 200
        fillup.volume = 8.293
        fillup.pricePerUnit = 5.50

        try context.save()
        try assignLegacyUnits(
            LegacyVehicleUnits(distance: .miles, volume: .imperialGallons, economy: .mpgImperial),
            to: [vehicle], in: context
        )
        #expect(fillup.odometer_ == 200)
        #expect(fillup.volume_ == 8.293)
        #expect(fillup.pricePerUnit_ == 5.50)
        #expect(vehicle.volumeUnit == .imperialGallons)
        #expect(vehicle.fuelEconomyUnit == .mpgImperial)
    }

    private func makeFillups(
        _ values: [(odometer: Int, volume: Double, type: FillType)]
    ) -> FillupFixture {
        let controller = TestDataController()
        let context = controller.context
        let vehicle = Vehicle(context: context)
        vehicle.distanceUnit = .kilometers
        vehicle.volumeUnit = .liters
        vehicle.fuelEconomyUnit = .kmL

        let fillups = values.enumerated().map { index, value in
            let fillup = Fillup(context: context)
            fillup.vehicle = vehicle
            fillup.date = Date(timeIntervalSince1970: Double(index))
            fillup.odometer = value.odometer
            fillup.volume = value.volume
            fillup.fillType = value.type
            return fillup
        }

        return FillupFixture(controller: controller, fillups: fillups)
    }
}

private final class FailingSaveContext: NSManagedObjectContext, @unchecked Sendable {
    override func save() throws {
        throw NSError(domain: "FuelEconomyChartTests", code: 1)
    }
}

private struct FillupFixture {
    // Retains the in-memory Core Data stack while its managed objects are in use.
    let controller: TestDataController
    let fillups: [Fillup]
}
