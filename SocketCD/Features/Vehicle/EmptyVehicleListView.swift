//
//  EmptyVehicleListView.swift
//  SocketCD
//
//  Created by Justin Risner on 5/16/24.
//

import SwiftUI

struct EmptyVehicleListView: View {
    @ObservedObject private var monitor = CloudKitSyncMonitor.shared
    
    var body: some View {
        ZStack(alignment: .bottom) {
            ContentUnavailableView {
                Label {
                    Text("Add a Vehicle")
                } icon: {
                    Image(systemName: "car.fill")
                        .foregroundStyle(Color(.socketPurple))
                }
            } description: {
                Text("Tap the plus button to get started.")
            }
                
            if monitor.isSyncing == true {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(Color.primary)
                    
                    Text("Checking for iCloud data")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
        }
    }
}

#Preview {
    EmptyVehicleListView()
}
