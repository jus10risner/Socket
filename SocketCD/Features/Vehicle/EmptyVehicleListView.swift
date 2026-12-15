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
        if monitor.isCheckingForVehicles && monitor.accountStatus == .available {
            ContentUnavailableView {
                Label {
                    Text("Checking for vehicles in iCloud…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } icon: {
                    ProgressView()
                        .accessibilityHidden(true)
                }
            }
        } else {
            ContentUnavailableView {
                Label {
                    Text("No Vehicles")
                } icon: {
                    Image(systemName: "car.2.fill")
                        .symbolRenderingMode(.hierarchical)
                        .imageScale(.large)
                }
            } actions: {
                Button("Add Vehicle") {
                    showingAddVehicle = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .padding(.top, 20)
                .tint(.prominentButtonTint)
            }
        }
    }
}

#Preview {
    EmptyVehicleListView(showingAddVehicle: .constant(false))
}
