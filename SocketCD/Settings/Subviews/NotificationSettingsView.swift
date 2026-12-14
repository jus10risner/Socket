//
//  NotificationSettingsView.swift
//  SocketCD
//

import SwiftUI

private enum Field: Hashable {
    case distanceAlert, daysAlert, odometerAlert
}

struct NotificationSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var settings: AppSettingsStore
    @State private var notificationsAuthorized: Bool?
    @FocusState private var focusedField: Field?

    var body: some View {
        Form {
            switch notificationsAuthorized {
            case true?:
                MaintenanceDueAlertsSection(
                    isEnabled: $settings.serviceReminderEnabled,
                    distanceBeforeMaintenance: $settings.distanceBeforeMaintenance,
                    daysBeforeMaintenance: $settings.daysBeforeMaintenance,
                    focusedField: $focusedField
                )

                OdometerUpdatesSection(
                    isEnabled: $settings.odometerReminderEnabled,
                    intervalDays: $settings.odometerReminderIntervalDays,
                    focusedField: $focusedField
                )

                IOSNotificationSettingsSection()

#if DEBUG
                NotificationTestingSection()
#endif
            case false?:
                NotificationsUnavailableSection()
            case nil:
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let isAuthorized = await SystemNotificationCenterClient().isAuthorized()
            guard !Task.isCancelled else { return }
            if !isAuthorized {
                focusedField = nil
            }
            notificationsAuthorized = isAuthorized
        }
        .keyboardToolbar(
            isFocused: focusedField != nil,
            canMovePrevious: focusedField == .daysAlert ||
                (focusedField == .odometerAlert && settings.serviceReminderEnabled),
            canMoveNext: focusedField == .distanceAlert ||
                (focusedField == .daysAlert && settings.odometerReminderEnabled),
            onPrevious: focusPreviousField,
            onNext: focusNextField,
            onDone: { focusedField = nil }
        )
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: settings.serviceReminderEnabled) {
            if !settings.serviceReminderEnabled && (focusedField == .distanceAlert || focusedField == .daysAlert) {
                focusedField = nil
            }
            refreshNotifications()
        }
        .onChange(of: settings.distanceBeforeMaintenance) {
            refreshNotifications()
        }
        .onChange(of: settings.daysBeforeMaintenance) {
            refreshNotifications()
        }
        .onChange(of: settings.odometerReminderEnabled) { wasEnabled, isEnabled in
            if isEnabled && !wasEnabled {
                NotificationManager.shared.resetOdometerReminderBaseline()
            }
            refreshNotifications()
        }
        .onChange(of: settings.odometerReminderIntervalDays) { _, newValue in
            if newValue >= 1 {
                refreshNotifications()
            }
        }
    }

    private func focusPreviousField() {
        switch focusedField {
        case .daysAlert:
            focusedField = .distanceAlert
        case .odometerAlert where settings.serviceReminderEnabled:
            focusedField = .daysAlert
        default:
            break
        }
    }

    private func focusNextField() {
        switch focusedField {
        case .distanceAlert:
            focusedField = .daysAlert
        case .daysAlert where settings.odometerReminderEnabled:
            focusedField = .odometerAlert
        default:
            break
        }
    }

    private func refreshNotifications() {
        Task {
            await NotificationManager.shared.refreshAllNotifications()
        }
    }
}

private struct MaintenanceDueAlertsSection: View {
    @Binding var isEnabled: Bool
    @Binding var distanceBeforeMaintenance: Int
    @Binding var daysBeforeMaintenance: Int
    @FocusState.Binding var focusedField: Field?

    var body: some View {
        Section {
            Toggle("Service Reminders", isOn: $isEnabled.animation())
                .tint(.accent)

            if isEnabled {
                LabeledContent("Distance Before Due") {
                    NumericInput("Distance", value: $distanceBeforeMaintenance, focus: $focusedField, field: .distanceAlert)
                        .fontWeight(.medium)
                }
                .contentShape(Rectangle())
                .onTapGesture { focusedField = .distanceAlert }

                LabeledContent("Days Before Due") {
                    NumericInput("Days", value: $daysBeforeMaintenance, focus: $focusedField, field: .daysAlert)
                        .fontWeight(.medium)
                }
                .contentShape(Rectangle())
                .onTapGesture { focusedField = .daysAlert }
            }
        } footer: {
            if isEnabled {
                Text("Distance is measured in each vehicle’s selected units.")
            }
        }
        .multilineTextAlignment(.trailing)
        .keyboardType(.numberPad)
    }
}

private struct OdometerUpdatesSection: View {
    @Binding var isEnabled: Bool
    @Binding var intervalDays: Int
    @FocusState.Binding var focusedField: Field?

    var body: some View {
        Section {
            Toggle(
                "Odometer Reminders",
                isOn: Binding(
                    get: { isEnabled },
                    set: { newValue in
                        if !newValue && focusedField == .odometerAlert {
                            focusedField = nil
                        }

                        withAnimation {
                            isEnabled = newValue
                        }
                    }
                )
            )
            .tint(.accent)
            
            if isEnabled {
                LabeledContent("Days Without Update") {
                    NumericInput("Days", value: $intervalDays, focus: $focusedField, field: .odometerAlert)
                        .fixedSize(horizontal: true, vertical: false)
                        .multilineTextAlignment(.trailing)
                        .fontWeight(.medium)
                }
                .contentShape(Rectangle())
                .onTapGesture { focusedField = .odometerAlert }
            }
        } footer: {
            Text("Get a reminder when your odometer hasn’t been updated for a set number of days.")
        }
        .onChange(of: focusedField == .odometerAlert) { _, isFocused in
            if !isFocused {
                validateInterval()
            }
        }
        .onDisappear {
            validateInterval()
        }
    }

    private func validateInterval() {
        intervalDays = max(1, intervalDays)
    }
}

private struct NotificationsUnavailableSection: View {
    var body: some View {
        Section {
            ContentUnavailableView {
                Label {
                    Text("Enable Notifications")
                        .font(.headline)
                } icon: {
                    Image(systemName: "bell.badge")
                        .imageScale(.small)
                }
            } description: {
                Text("Allow notifications for Socket in Settings to receive and manage reminders.")
                    .font(.subheadline)
            } actions: {
                Button("Open Settings") {
                    Task {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString),
                           await UIApplication.shared.open(url) {
                            return
                        }
                        await AppSettingsStore.openSocketSettings()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
    }
}

private struct IOSNotificationSettingsSection: View {
    var body: some View {
        Button {
            Task {
                await AppSettingsStore.openSocketSettings()
            }
        } label: {
            LabeledContent {
                Image(systemName: "arrow.up.forward")
                    .accessibilityHidden(true)
            } label: {
                Text("Manage Notification Settings")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
private struct NotificationTestingSection: View {
    @State private var errorMessage = ""
    @State private var isShowingError = false

    var body: some View {
        Section {
            Button("Send Test Notification") {
                Task {
                    do {
                        try await NotificationManager.shared.scheduleTestNotification()
                    } catch {
                        errorMessage = error.localizedDescription
                        isShowingError = true
                    }
                }
            }
        } header: {
            Text("Testing")
        } footer: {
            Text("Schedules a notification in 10 seconds. Leave Socket to see it.")
        }
        .alert("Unable to Schedule Test", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage)
        }
    }
}
#endif

#Preview {
    NotificationSettingsView()
        .environmentObject(AppSettingsStore())
}
