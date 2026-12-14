//
//  EmptyVehicleListView.swift
//  SocketCD
//
//  Created by Justin Risner on 5/16/24.
//

import CloudKit
import SwiftUI

struct EmptyVehicleListView: View {
    @ObservedObject private var monitor = CloudKitSyncMonitor.shared
    @Binding var showingAddVehicle: Bool
    
    var body: some View {
        if monitor.isCheckingForVehicles && monitor.accountStatus != .noAccount {
            VStack(spacing: 10) {
                ProgressView()
                    .accessibilityHidden(true)

                Text("Checking for vehicles in iCloud…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label {
                    Text("No Vehicles")
                } icon: {
                    Image(systemName: "car.2.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.accent)
                        .imageScale(.large)
                }
            } description: {
                Text("Add one to begin logging maintenance, repairs, and fill-ups.")
            } actions: {
                Button("Add Vehicle") {
                    showingAddVehicle = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
    }
}

#Preview {
    EmptyVehicleListView(showingAddVehicle: .constant(false))
}
