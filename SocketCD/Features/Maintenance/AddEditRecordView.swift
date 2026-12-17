import SwiftUI

struct AddEditRecordView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DraftVisit
    @State private var presentingEditor = false
    @State private var showingServices = false
    @State private var showingDeleteAlert = false
    @State private var warning: OdometerWarning?
    @State private var errorMessage: String?
    @State private var didFocus = false
    @FocusState private var focus: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Field: Hashable {
        case repair(UUID), odometer, cost, note
    }

    private let vehicle: Vehicle
    private let startsInPicker: Bool
    private let section: AppSection
    private let onDelete: (() -> Void)?
    @State private var start = Date.now

    init(service: Service? = nil, services: [Service] = [], vehicle: Vehicle,
         record: ServiceRecord? = nil, repair: Repair? = nil, startingRepair: Bool = false,
         onDelete: (() -> Void)? = nil) {
        self.vehicle = vehicle
        self.onDelete = onDelete
        startsInPicker = !startingRepair && service == nil && record == nil
        section = startingRepair ? .repairs : .maintenance
        _draft = State(initialValue: DraftVisit(vehicle: vehicle, record: record, repair: repair,
                                               preselectedServices: services.isEmpty ? [service].compactMap { $0 } : services,
                                               startingRepair: startingRepair))
    }

    var body: some View {
        NavigationStack {
            if startsInPicker {
                SelectedServicesListView(draft: draft, vehicle: vehicle, onNext: { presentingEditor = true }, onCancel: cancel)
                    .navigationDestination(isPresented: $presentingEditor) {
                        if draft.scheduling {
                            ScheduleServicesView(draft: draft, vehicle: vehicle, start: start, finish: cancel)
                        } else {
                            editor
                        }
                    }
            } else {
                editor
            }
        }
        .interactiveDismissDisabled(draft.hasPendingAttachments)
        .tint(section.color)
    }

    private var title: String {
        if section == .repairs { return draft.repair == nil ? String(localized: "New Repair") : String(localized: "Edit Repair") }
        return draft.record == nil ? String(localized: "New Service Log") : String(localized: "Edit Service Log")
    }

    private var deleteTitle: String {
        if draft.repair != nil { return String(localized: "Delete Repair") }
        if (draft.record?.serviceLog?.itemCount ?? 0) > 1 { return String(localized: "Remove Service from Visit") }
        return String(localized: "Delete Service Log")
    }

    private var editor: some View {
        Form {
            FormHeaderView(symbolName: section.symbol(filled: true), primaryText: title, accentColor: section.color)
            work
            
            Section("Details") {
                DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                
                LabeledInput(label: "Odometer") {
                    NumericInput("Required", value: $draft.odometer, focus: $focus, field: .odometer)
                }
                
                LabeledInput(label: "Total Cost") {
                    NumericInput("Optional", value: $draft.cost.zeroAsNil, focus: $focus, field: .cost)
                }
            }
            
            FormFooterView(note: $draft.note, photos: $draft.photos, documents: $draft.documents,
                           deleteButtonTitle: deleteTitle, focusedField: $focus, noteField: .note,
                           onDelete: onDelete == nil ? nil : { showingDeleteAlert = true })
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardToolbar(isFocused: focus != nil, canMovePrevious: focus != fields.first,
                         canMoveNext: focus != .note, onPrevious: { move(-1) },
                         onNext: { move(1) }, onDone: { focus = nil })
        .task {
            // Keep the keyboard from resizing the form during the push from the picker.
            guard !startsInPicker, !didFocus, draft.record == nil, draft.repair == nil else { return }
            didFocus = true
            await Task.yield()
            if !Task.isCancelled { focus = fields.first }
        }
        .toolbar {
            if !startsInPicker {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel, action: cancel)
                        .labelStyle(.adaptive).adaptiveTint()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    focus = nil
                    guard let reading = draft.odometer else { return }
                    warning = OdometerValidator.warning(entered: reading, current: vehicle.odometer, context: .historicalRecord)
                    if warning == nil { save() }
                }
                .labelStyle(.adaptive)
                .disabled(!draft.canBeSaved)
            }
        }
        .sheet(isPresented: $showingServices) {
            NavigationStack { SelectedServicesListView(draft: draft, vehicle: vehicle) }
                .tint(AppSection.maintenance.color)
        }
        .alert(deleteTitle, isPresented: $showingDeleteAlert) {
            Button("Delete", role: .destructive) {
                draft.discardPendingAttachments()
                if let record = draft.record { DataController.shared.delete(record) }
                if let repair = draft.repair { DataController.shared.delete(repair) }
                dismiss()
                onDelete?()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let record = draft.record, let log = record.serviceLog, log.itemCount > 1 {
                Text("Remove \(record.service?.name ?? "") from this visit? The other work and visit total will stay unchanged.")
            } else {
                Text("Permanently delete this record? This cannot be undone.")
            }
        }
        .odometerWarningAlert(warning: $warning, entered: draft.odometer, current: vehicle.odometer,
                              distanceUnit: vehicle.distanceUnit.abbreviated, onConfirm: save)
        .alert("Unable to Save", isPresented: .init(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(errorMessage ?? "") }
    }

    private var work: some View {
        Section("Work Performed") {
            ForEach(draft.selected) { service in
                HStack {
                    Text(service.name)
                    
                    Spacer()
                    
                    Button {
                        draft.selectedServiceIDs.remove(service.id)
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(service.name)")
                }
            }
            ForEach($draft.repairs) { $repair in
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                
                layout {
                    TextField("Repair name", text: $repair.name)
                        .textInputAutocapitalization(.words)
                        .focused($focus, equals: .repair(repair.id))
                        .selectAllOnFocus()
                    RepairCategoryMenu(selection: $repair.category)
                }
                .swipeActions {
                    Button("Remove", role: .destructive) {
                        let id = repair.id
                        draft.repairs.removeAll { $0.id == id }
                    }
                }
            }
            
            Button(draft.repairs.isEmpty ? "Add Repair" : "Add Another Repair", systemImage: "plus") {
                let repair = VisitRepair()
                draft.repairs.append(repair)
                focus = .repair(repair.id)
            }
            if !startsInPicker || draft.selected.isEmpty {
                Button("Add Service", systemImage: "plus") {
                    focus = nil
                    if startsInPicker { presentingEditor = false } else { showingServices = true }
                }
            }
        }
    }

    private var fields: [Field] {
        draft.repairs.map { .repair($0.id) } + [.odometer, .cost, .note]
    }

    private func move(_ offset: Int) {
        guard let focus, let index = fields.firstIndex(of: focus), fields.indices.contains(index + offset) else { return }
        self.focus = fields[index + offset]
    }

    private func cancel() {
        draft.discardPendingAttachments()
        dismiss()
    }

    private func save() {
        guard let context = vehicle.managedObjectContext else { return }
        do {
            try VisitWriter.save(draft, for: vehicle, in: context)
            dismiss()
            if let record = draft.record, record.isDeleted || record.managedObjectContext == nil { onDelete?() }
            if let repair = draft.repair, repair.isDeleted || repair.managedObjectContext == nil { onDelete?() }
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct ScheduleServicesView: View {
    @Bindable var draft: DraftVisit
    let vehicle: Vehicle
    let start: Date
    let finish: () -> Void
    @State private var useTargets = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Picker("Schedule Input", selection: $useTargets) {
                Text("Remaining").tag(false)
                Text("Due", comment: "Schedule input mode for entering the exact date or odometer reading when service is due.").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                if draft.schedules.contains(where: { ($0.distance ?? 0) > 0 }) {
                    LabeledContent("Current Odometer", value: "\(vehicle.odometer.formatted()) \(vehicle.distanceUnit.abbreviated)")
                }
                if draft.schedules.contains(where: { ($0.time ?? 0) > 0 }) {
                    LabeledContent("Today’s Date", value: start.formatted(date: .abbreviated, time: .omitted))
                }
            }

            ForEach($draft.choices) { $choice in
                if choice.canSchedule && draft.selectedServiceIDs.contains(choice.id) {
                    ScheduleTargets(choice: $choice, vehicle: vehicle, start: start, useTargets: useTargets)
                }
            }
        }
        .onAppear {
            for index in draft.choices.indices where draft.selectedServiceIDs.contains(draft.choices[index].id)
                && draft.choices[index].canSchedule {
                draft.choices[index].prepareSchedule(from: start, odometer: vehicle.odometer)
            }
        }
        .navigationTitle("Schedule Services")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    do {
                        try VisitWriter.setup(draft.schedules, for: vehicle, startingOn: start)
                        finish()
                    } catch { errorMessage = error.localizedDescription }
                }
                .labelStyle(.adaptive)
                .disabled(draft.schedules.isEmpty || !draft.schedules.allSatisfy {
                    $0.canStart(date: start, odometer: vehicle.odometer)
                })
            }
        }
        .alert("Unable to Save", isPresented: .init(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(errorMessage ?? "") }
    }
}

private struct ScheduleTargets: View {
    @Binding var choice: DraftService
    let vehicle: Vehicle
    let start: Date
    @FocusState private var focus: Field?
    private enum Field { case distance, odometer, duration }

    let useTargets: Bool

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 0) {
                Text(choice.name)
                    .font(.headline)

                Text(choice.intervalDescription(unit: vehicle.distanceUnit))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if (choice.distance ?? 0) > 0 {
                distanceRow
            }

            if (choice.time ?? 0) > 0 {
                dateRow
            }
        }
        .onChange(of: useTargets) { focus = nil }
    }

    private var distanceRow: some View {
        let current = vehicle.odometer
        let unit = vehicle.distanceUnit.abbreviated
        let remaining = choice.distanceOffset(from: current)
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                if useTargets {
                    distanceField(.odometer, value: Binding(
                        get: { choice.firstOdometer },
                        set: { choice.selectReading($0) }
                    ))
                } else {
                    distanceField(.distance, value: Binding(
                        get: { choice.distanceOffset(from: current) },
                        set: { choice.setDistanceOffset($0, from: current) }
                    ))
                }
            } label: {
                Text(useTargets ? "Due Odometer" : "Distance Remaining")
                
                Group {
                    if useTargets, let remaining {
                        Text("Distance Remaining: \(remaining.formatted()) \(unit)")
                    } else if let reading = choice.firstOdometer {
                        Text("Due Odometer: \(reading.formatted()) \(unit)")
                    }
                    if let reading = choice.firstOdometer, reading <= current {
                        Text("Enter a reading above the current odometer.")
                    }
                }
                .font(.caption)
            }
        }
    }

    private var dateRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                if useTargets {
                    DatePicker("Due Date", selection: Binding(
                        get: { choice.firstDate ?? start },
                        set: { choice.selectDate($0, from: start) }
                    ), in: Calendar.current.startOfDay(for: start)..., displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                } else {
                    durationInput
                }
            } label: {
                Text(useTargets ? "Due Date" : "Time Remaining")
                
                Group {
                    if let date = choice.firstDate, !Calendar.current.isDate(date, inSameDayAs: start) {
                        if useTargets {
                            Text("Time Remaining: \(remainingDuration)")
                        } else {
                            Text("Due Date: \(date.formatted(date: .abbreviated, time: .omitted))")
                        }
                    } else {
                        Text("Choose a future date.")
                    }
                }
                .font(.caption)
            }
        }
    }

    private var remainingDuration: String {
        var components = DateComponents()
        components.setValue(choice.dueIn, for: choice.dueUnit)
        return DateComponentsFormatter.localizedString(from: components, unitsStyle: .full) ?? "—"
    }

    private var durationInput: some View {
        HStack(spacing: 4) {
            NumericInput("Required", value: Binding<Int?>(
                get: { choice.dueIn },
                set: { choice.setDueIn($0, unit: choice.dueUnit, from: start) }
            ), focus: $focus, field: .duration)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 80)
            .accessibilityLabel("Time Remaining")
            Picker("Time unit", selection: Binding(
                get: { choice.dueUnit },
                set: { choice.setDueIn(choice.dueIn, unit: $0, from: start) }
            )) {
                Text(choice.dueIn == 1 ? "Day" : "Days").tag(Calendar.Component.day)
                Text(choice.dueIn == 1 ? "Month" : "Months").tag(Calendar.Component.month)
                Text(choice.dueIn == 1 ? "Year" : "Years").tag(Calendar.Component.year)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }

    private func distanceField(_ field: Field, value: Binding<Int?>) -> some View {
        HStack(spacing: 6) {
            TextField("Required", text: Binding(
                get: {
                    guard let number = value.wrappedValue else { return "" }
                    return focus == field ? String(number) : number.formatted()
                },
                set: { text in
                    guard text.allSatisfy(\.isNumber) else { return }
                    value.wrappedValue = Int(text)
                }
            ))
            .keyboardType(.numberPad)
            .focused($focus, equals: field)
            .selectAllOnFocus()
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 110)
            .accessibilityLabel(field == .distance ? "Distance Remaining" : "Due Odometer")
            Text(vehicle.distanceUnit.abbreviated)
        }
    }
}
