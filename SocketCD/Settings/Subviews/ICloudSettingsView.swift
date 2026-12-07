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
}

private struct ICloudStatusSection: View {
    let accountStatus: CKAccountStatus?
    let hasRecentError: Bool
    let lastActivity: Date?
    let isSyncing: Bool

    var body: some View {
        Section {
            header
            
            SyncActivityRow(
                date: lastActivity,
                isSyncing: isSyncing
            )
        }
    }
    
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "circle.fill")
                    .foregroundStyle(color.gradient)
                    .font(.system(size: 10))
                    .accessibilityHidden(true)

                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }

            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var title: LocalizedStringKey {
        switch accountStatus {
        case nil: "Checking iCloud"
        case .noAccount: "iCloud Not Connected"
        case .restricted: "iCloud Restricted"
        case .temporarilyUnavailable: "iCloud Unavailable"
        case .available where hasRecentError: "Sync Issue"
        case .available where lastActivity == nil: "Waiting for iCloud"
        case .available: "Sync Available"
        default: "iCloud Status Unknown"
        }
    }

    private var detail: LocalizedStringKey {
        switch accountStatus {
        case nil: "Checking whether iCloud is available for Socket."
        case .noAccount: "Sign in to your Apple Account in Settings to enable iCloud. Existing vehicle data in iCloud can sync to Socket."
        case .restricted: "This device or account restricts access to iCloud."
        case .temporarilyUnavailable: "Your iCloud account is temporarily unavailable."
        case .available: "Socket stores your data securely in iCloud and keeps it up to date across your devices. Changes may take some time to sync."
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
