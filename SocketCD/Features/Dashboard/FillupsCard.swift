//
//  FillupsCard.swift
//  SocketCD
//
//  Created by Justin Risner on 10/1/25.
//

import CoreData
import SwiftUI

struct FillupsCard: View {
    @ObservedObject var vehicle: Vehicle
    
    @Binding var activeSheet: ActiveSheet?
    @Binding var selectedSection: AppSection?
    
    @FetchRequest var fillups: FetchedResults<Fillup>
    
    init(vehicle: Vehicle, activesheet: Binding<ActiveSheet?>, selectedSection: Binding<AppSection?>) {
        self.vehicle = vehicle
        self._activeSheet = activesheet
        self._selectedSection = selectedSection
        self._fillups = FetchRequest(
            entity: Fillup.entity(),
            sortDescriptors: [NSSortDescriptor(keyPath: \Fillup.date_, ascending: false)],
            predicate: NSPredicate(format: "vehicle == %@", vehicle)
        )
    }
    
    var body: some View {
        DashboardCard(
            title: String(localized: AppSection.fillups.title),
            color: AppSection.fillups.color,
            quickActionTitle: "Log Fill-up",
            accessibilityValue: accessibilityValue,
            accessibilityHint: String(localized: "Opens fill-up history")
        ) {
            selectedSection = .fillups
        } quickAction: {
            activeSheet = .addFillup
        } visual: {
            if latestFuelEconomy != nil, previousFuelEconomy != nil {
                TrendArrowView(
                    latestFuelEconomy: latestFuelEconomy,
                    previousFuelEconomy: previousFuelEconomy
                )
            } else {
                CardSymbolView(symbolName: AppSection.fillups.symbol(filled: true))
            }
        } detail: {
            if let fillup = latestValidFillup {
                CardTextView(
                    headline: "\(fillup.fuelEconomy().formatted(.number.precision(.fractionLength(1)))) \(vehicle.fuelEconomyUnit.displayName)",
                    subheadline: fuelEconomySubheadline(for: fillup)
                )
            } else {
                CardTextView(
                    headline: fillups.isEmpty ? "Track fuel economy" : "More fill-ups needed",
                    subheadline: fillups.isEmpty
                        ? "Log fill-ups to see trends over time"
                        : "Keep logging to see fuel economy trends"
                )
            }
        }
    }
    
    // Returns month/day if the latest fuel economy calculation was less than one year ago; otherwise returns month/day/year
    private func formattedFuelEconomyDate(_ date: Date) -> String {
        if Calendar.current.isDate(date, equalTo: .now, toGranularity: .year) {
            date.formatted(.dateTime.month(.abbreviated).day())
        } else {
            date.formatted(.dateTime.month(.abbreviated).day().year())
        }
    }

    private var latestValidFillup: Fillup? {
        fillups.first { $0.fuelEconomy() > 0 }
    }

    private var validFuelEconomies: [Double] {
        fillups.lazy
            .map { $0.fuelEconomy() }
            .filter { $0 > 0 }
            .prefix(2)
            .map { $0 }
    }

    private var latestFuelEconomy: Double? {
        validFuelEconomies.first
    }

    private var previousFuelEconomy: Double? {
        validFuelEconomies.dropFirst().first
    }

    private var formattedFuelEconomyChange: String? {
        guard let latestFuelEconomy, let previousFuelEconomy else { return nil }
        let change = ((latestFuelEconomy - previousFuelEconomy) * 10).rounded() / 10
        guard change != 0 else { return nil }
        return change.formatted(
            .number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))
        )
    }

    private func fuelEconomySubheadline(for fillup: Fillup) -> String {
        let date = formattedFuelEconomyDate(fillup.date)
        if let change = formattedFuelEconomyChange {
            return String(localized: "\(change) • \(date) full tank", comment: "Fill-ups card subtitle. The first value is the signed fuel economy change, and the second is the date of the latest full tank reading.")
        }
        return String(localized: "\(date) full tank")
    }

    private var accessibilityValue: String {
        guard let fillup = latestValidFillup else {
            if fillups.isEmpty {
                return String(localized: "No fill-ups logged. Log fill-ups to see fuel economy trends.")
            } else {
                return String(localized: "Keep logging fill-ups to see fuel economy trends.")
            }
        }

        let economy = fillup.fuelEconomy().formatted(.number.precision(.fractionLength(1)))
        let date = formattedFuelEconomyDate(fillup.date)
        if let change = formattedFuelEconomyChange {
            return String(localized: "\(economy) \(vehicle.fuelEconomyUnit.fullName). Change from previous reading: \(change). Last full tank: \(date).")
        }
        return String(localized: "\(economy) \(vehicle.fuelEconomyUnit.fullName). Last full tank: \(date).")
    }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let vehicle = Vehicle(context: context)
    vehicle.name = "My Car"
    vehicle.odometer = 12345
    
    return FillupsCard( vehicle: vehicle, activesheet: .constant(nil), selectedSection: .constant(nil))
}
