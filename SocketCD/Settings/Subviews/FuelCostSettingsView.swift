//
//  FuelCostSettingsView.swift
//  SocketCD
//
//  Created by Justin Risner on 9/29/25.
//

import SwiftUI

struct FuelCostSettingsView: View {
    @EnvironmentObject var settings: AppSettingsStore
    
    var body: some View {
        List {
            Section(footer: Text("Choose how to enter the cost of a fill-up.")) {
                Picker("Fuel Cost Entry", selection: $settings.fillupCostType) {
                    ForEach(FillupCostTypes.allCases, id: \.self) { type in
                        Text(type.title)
                            .tag(type)
                    }
                }
            }
            
            Section(footer: Text(settings.fillupCostType.verificationDescription)) {
                Toggle("Show Calculated Cost", isOn: $settings.showCalculatedCost)
                    .tint(.accent)
            }
        }
        .navigationTitle("Fuel Cost")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    FuelCostSettingsView()
        .environmentObject(AppSettingsStore())
}
