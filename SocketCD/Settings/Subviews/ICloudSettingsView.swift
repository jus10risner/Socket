//
//  ICloudSettingsView.swift
//  SocketCD
//
//  Created by Justin Risner on 11/30/26.
//

import CloudKit
import SwiftUI

struct ICloudSettingsView: View {
    @ObservedObject private var monitor = CloudKitSyncMonitor.shared

    var body: some View {
        Form {
            header
            
            ICloudStatusSection(
                accountStatus: monitor.accountStatus,
                hasRecentError: monitor.hasRecentError,
                lastActivity: [monitor.lastImport, monitor.lastExport].compactMap { $0 }.max(),
                isSyncing: monitor.isSyncing
            )
        }
        .navigationTitle("iCloud Sync")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await monitor.refreshAccountStatus()
            monitor.refreshHistory()
        }
    }
    
    private var header: some View {
        VStack(spacing: 20) {
            Image(systemName: "icloud.fill")
                .font(.system(size: 50))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.cyan, .blue],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .dynamicTypeSize(.medium)
                .accessibilityHidden(true)
                
                Text("Your data is stored in iCloud and stays up to date across your devices when you’re signed in to the same Apple Account.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }
}

private struct ICloudStatusSection: View {
    let accountStatus: CKAccountStatus?
    let hasRecentError: Bool
    let lastActivity: Date?
    let isSyncing: Bool

    var body: some View {
        Section {
            LabeledContent("Status") {
                HStack {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(color.gradient)
                        .accessibilityHidden(true)
                    
                    Text(title)
                }
            }
            
            SyncActivityRow(
                date: lastActivity,
                isSyncing: isSyncing
            )
        } footer: {
            if let detail {
                Text(detail)
            }
        }
    }

    private var title: LocalizedStringKey {
        switch accountStatus {
        case nil: "Checking iCloud"
        case .noAccount: "Not Connected"
        case .restricted: "Restricted"
        case .temporarilyUnavailable: "Unavailable"
        case .available where hasRecentError: "Sync Issue"
        case .available where lastActivity == nil: "Waiting for iCloud"
        case .available: "Available"
        default: "Unknown"
        }
    }

    private var detail: LocalizedStringKey? {
        switch accountStatus {
        case nil: nil
        case .noAccount: "Sign in to iCloud in Settings to sync your data. Items already in your account will sync to Socket."
        case .restricted: "This device or account restricts access to iCloud."
        case .temporarilyUnavailable: "Your iCloud account is temporarily unavailable."
        case .available where hasRecentError: "A recent sync didn't finish. Check your connection and make sure iCloud is enabled for Socket."
        case .available where lastActivity != nil: nil
        case .available: "Sync may take some time. Make sure iCloud is enabled for Socket in Settings."
        default: "Socket couldn't check your iCloud account. Try again later."
        }
    }

    private var color: Color {
        switch accountStatus {
        case .available where hasRecentError: .orange
        case .available where lastActivity != nil: .green
        case .available, nil: .secondary
        default: .orange
        }
    }
}

private struct SyncActivityRow: View {
    let date: Date?
    let isSyncing: Bool

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @State private var showSyncing = false

    var body: some View {
        LabeledContent("Last Sync") {
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                HStack(spacing: 8) {
                    if showSyncing {
                        ProgressView()
                            .accessibilityHidden(true)
                    }
                    Text(activityText)
                }
            }
        }
        .task(id: isSyncing) {
            guard isSyncing else {
                showSyncing = false
                return
            }
            do {
                try await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                showSyncing = true
            } catch {
                // A completed sync cancels the pending indicator.
            }
        }
    }

    private var activityText: String {
        if showSyncing {
            return String(localized: "Syncing…")
        }
        guard let date else {
            return String(localized: "No activity yet")
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}

#Preview {
    ICloudSettingsView()
}
