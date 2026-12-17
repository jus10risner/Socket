//
//  AddEditServiceView.swift
//  SocketCD
//
//  Created by Justin Risner on 3/15/24.
//

import SwiftUI

struct AddEditServiceView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draftService: DraftService
    @FocusState private var focusedField: Field?
    @State private var showingDeleteAlert = false

    private let vehicle: Vehicle
    private let existing: [DraftService]
    private let onAdd: ((DraftService) -> Void)?
    private let onDelete: (() -> Void)?

    init(vehicle: Vehicle, service: Service, onDelete: (() -> Void)? = nil) {
        self.vehicle = vehicle
        existing = vehicle.sortedServicesArray.filter { $0 != service }.map(DraftService.init)
        self.onDelete = onDelete
        onAdd = nil
        _draftService = State(initialValue: DraftService(service))
    }

    init(vehicle: Vehicle, name: String, existing: [DraftService], onAdd: @escaping (DraftService) -> Void) {
        self.vehicle = vehicle
        self.existing = existing
        self.onAdd = onAdd
        onDelete = nil
        _draftService = State(initialValue: DraftService(name))
    }

    private var duplicate: Bool { existing.contains { $0.matches(draftService.name) } }

    // MARK: - Body
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    FormHeaderView(
                        symbolName: AppSection.maintenance.symbol(),
                        primaryText: draftService.isNew ? "New Service" : "Edit Service",
                        accentColor: AppSection.maintenance.color
                    )

                    Section {
                        TextField("Service Name (e.g. Oil Change)", text: $draftService.name)
                            .textInputAutocapitalization(.words)
                            .focused($focusedField, equals: .name)
                            .selectAllOnFocus()
                            .id(Field.name)
                        if duplicate {
                            Text("This service already exists.").font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        ServiceIntervalFields(
                            distance: $draftService.distance,
                            time: $draftService.time,
                            months: $draftService.months, unit: vehicle.distanceUnit,
                            focus: $focusedField, distanceField: .distance, timeField: .time
                        )
                        .id(Field.distance)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.center)
                        .keyboardType(.numberPad)
                        .padding(.vertical, UIDevice.current.systemVersion.hasPrefix("18.") ? 5 : 0)
                    } header: {
                        VStack(alignment: .leading) {
                            Text("Service Interval")
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)

                            Text("""
                                Enter distance, time, or both.
                                Service is due when the first is reached.
                                """)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .headerProminence(.increased)

                    Section {
                        TextField("Service Note", text: $draftService.note, axis: .vertical)
                            .focused($focusedField, equals: .note)
                            .selectAllOnFocus()
                            .id(Field.note)
                    }

                    if onDelete != nil {
                        Button("Delete Service", role: .destructive) {
                            focusedField = nil
                            showingDeleteAlert = true
                        }
                    }

                }
                .scrollDismissesKeyboard(.interactively)
                .navigationBarTitleDisplayMode(.inline)
                .keyboardToolbar(
                    isFocused: focusedField != nil,
                    canMovePrevious: focusedField != .name,
                    canMoveNext: focusedField != .note,
                    onPrevious: { focusPreviousField(using: proxy) },
                    onNext: { focusNextField(using: proxy) },
                    onDone: { focusedField = nil }
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(draftService.isNew ? "Add" : "Done", systemImage: "checkmark") {
                            focusedField = nil
                            draftService.name = draftService.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            if let service = draftService.source {
                                service.updateAndSave(draftService: draftService)
                            } else {
                                onAdd?(draftService)
                            }
                            dismiss()
                        }
                        .labelStyle(.adaptive)
                        .disabled(!draftService.valid || duplicate)
                    }

                    ToolbarItem(placement: .principal) {
                        Text(draftService.isNew ? "New Service" : "Edit Service").opacity(0)
                    }

                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark", role: .cancel) {
                            focusedField = nil
                            dismiss()
                        }
                            .labelStyle(.adaptive)
                            .adaptiveTint()
                    }
                }
                .tint(AppSection.maintenance.color)
                .alert("Delete Service", isPresented: $showingDeleteAlert) {
                    Button("Delete", role: .destructive) {
                        focusedField = nil
                        if let service = draftService.source { DataController.shared.delete(service) }

                        dismiss()
                        onDelete?()
                    }

                    Button("Cancel", role: .cancel) { focusedField = nil }
                } message: {
                    Text("Permanently delete this service and all of its records? This cannot be undone.")
                }
            }
        }
        .tint(nil)
    }

    // MARK: - Methods

    private enum Field: Hashable {
        case name, distance, time, note
    }

    private func focusPreviousField(using proxy: ScrollViewProxy) {
        switch focusedField {
        case .distance:
            focus(.name, using: proxy)
        case .time:
            focus(.distance, using: proxy)
        case .note:
            focus(.time, using: proxy)
        default:
            break
        }
    }

    private func focusNextField(using proxy: ScrollViewProxy) {
        switch focusedField {
        case .name:
            focus(.distance, using: proxy)
        case .distance:
            focus(.time, using: proxy)
        case .time:
            focus(.note, using: proxy)
        default:
            break
        }
    }

    private func focus(_ field: Field, using proxy: ScrollViewProxy) {
        let currentField = focusedField
        // Distance and Time share one form row.
        let row = field == .time ? Field.distance : field

        withAnimation(.default, completionCriteria: .removed) {
            proxy.scrollTo(row)
        } completion: {
            // Don't restore focus if the user dismissed the keyboard or chose another field.
            guard focusedField == currentField else { return }
            focusedField = field
        }
    }

}


// MARK: - Subviews

struct ServiceIntervalFields<Field: Hashable>: View {
    @Binding var distance: Int?
    @Binding var time: Int?
    @Binding var months: Bool
    let unit: DistanceUnits
    let focus: FocusState<Field?>.Binding
    let distanceField: Field
    let timeField: Field

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { distanceInput; timeInput }
            VStack(alignment: .leading) { distanceInput; timeInput }
        }
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.center)
    }

    private var distanceInput: some View {
        HStack {
            NumericInput("5000", value: $distance, focus: focus, field: distanceField)
                .fixedSize()
                .accessibilityLabel("Distance interval")
                .accessibilityHint("Enter the number of " + unit.rawValue)
            Text("\(unit.abbreviated) or").accessibilityHidden(true)
        }
    }

    private var timeInput: some View {
        HStack {
            NumericInput("6", value: $time, focus: focus, field: timeField)
                .fixedSize()
                .accessibilityLabel("Time interval")
                .accessibilityHint("Enter the number of months or years")
            MonthsYearsToggle(monthsInterval: $months, timeInterval: time ?? 0)
                .buttonStyle(.borderless)
        }
    }
}

struct MonthsYearsToggle: View {
    @Binding var monthsInterval: Bool
    let timeInterval: Int

    @State private var boxRotation = 0.001 // Using 0.0 here causes error: "ignoring singular matrix..." on iOS 16+
    @State private var textRotation = 0.0 // ""

    var body: some View {
        Button {
            flipButton()
            monthsInterval.toggle()
        } label: {
            Text(labelText)
        }
        .buttonStyle(.bordered)
        .rotation3DEffect(.degrees(textRotation), axis: (x: 0, y: 1, z: 0))
        .rotation3DEffect(.degrees(boxRotation), axis: (x: 0, y: 1, z: 0))
        .accessibilityLabel("Time unit")
        .accessibilityValue(labelText)
        .accessibilityHint("Double-tap to switch between months and years.")
    }

    private var labelText: String {
        monthsInterval
            ? (timeInterval == 1 ? "month" : "months")
            : (timeInterval == 1 ? "year" : "years")
    }

    // Animates button toggle
    private func flipButton() {
        let animationDuration = 0.3

        withAnimation(.linear(duration: animationDuration)) {
            if monthsInterval {
                boxRotation += 180
            } else {
                boxRotation -= 180
            }
        }

        withAnimation(.linear(duration: 0.001).delay(animationDuration / 2)) {
            if monthsInterval {
                textRotation += 180
            } else {
                textRotation -= 180
            }
        }
    }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let vehicle = Vehicle(context: context)
    vehicle.name = "My Car"
    vehicle.odometer = 12345

    let service = Service(context: context)
    service.vehicle = vehicle
    service.name = "Oil Change"
    service.distanceInterval = 5000
    service.timeInterval = 1
    service.monthsInterval = false

    return AddEditServiceView(vehicle: vehicle, service: service)
}
