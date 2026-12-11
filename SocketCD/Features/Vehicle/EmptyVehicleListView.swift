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
                    Text("Add a Vehicle")
                } icon: {
                    Image(systemName: "car.fill")
                        .foregroundStyle(Color(.socketPurple))
                }
            } description: {
                VStack(spacing: 8) {
                    Text("Tap the plus button to get started.")

                    if monitor.accountStatus == .noAccount {
                        Text("Already have vehicles in iCloud? Sign in to your Apple Account in Settings to sync them here.")
                            .font(.footnote)
                    }
                }
            }
        }
    }
}

#Preview {
    EmptyVehicleListView()
}
