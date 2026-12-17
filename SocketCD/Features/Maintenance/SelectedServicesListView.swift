import SwiftUI

struct SelectedServicesListView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var draft: DraftVisit
    let vehicle: Vehicle
    var onNext: (() -> Void)?
    var onCancel: (() -> Void)?
    @State private var search = ""
    @State private var expanded: UUID?
    @State private var adding = false
    @State private var searching = false

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var selection: [DraftService] { draft.scheduling ? draft.schedules : draft.selected }
    private var canCreate: Bool { !query.isEmpty && !draft.choices.contains { $0.matches(query) } }

    var body: some View {
        List {
            if onNext != nil {
                Picker("Action", selection: $draft.scheduling) {
                    Text("Log Completed").tag(false)
                    Text("Schedule Future").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            
            if canCreate {
                Button("Create “\(query)”", systemImage: "plus") { adding = true }
            }
            
            serviceSection(suggested: false)
            
            serviceSection(suggested: true)
        }
        .searchable(text: $search, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search or add custom service…")
        .navigationTitle("Services")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onCancel {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel, action: onCancel)
                        .labelStyle(.adaptive)
                        .adaptiveTint()
                }
            }
            
            ToolbarItem(placement: .confirmationAction) {
                if let onNext {
                    Button("Next", action: onNext)
                        .disabled(selection.isEmpty || !selection.allSatisfy(\.valid))
                } else {
                    Button("Done", systemImage: "checkmark") {
                        dismiss()
                    }
                    .labelStyle(.adaptive)
                    .disabled(!draft.validSelection)
                }
            }
        }
        .sheet(isPresented: $adding) {
            AddEditServiceView(vehicle: vehicle, name: query, existing: draft.choices) { choice in
                draft.choices.append(choice)
                draft.selectedServiceIDs.insert(choice.id)
                search = ""
                searching = false
            }
        }
    }

    @ViewBuilder private func serviceSection(suggested: Bool) -> some View {
        let matches = $draft.choices.filter { binding in
            let choice = binding.wrappedValue
            return choice.suggested == suggested && (!draft.scheduling || choice.canSchedule)
                && (query.isEmpty || choice.name.localizedStandardContains(query))
        }
        if !matches.isEmpty {
            Section {
                ForEach(matches, id: \.wrappedValue.id) { row($0) }
            } header: {
                Text(suggested ? "Suggested Services" : "Your Services")
            } footer: {
                if suggested {
                    Text("Suggested intervals are starting points. Check your vehicle’s maintenance schedule.")
                }
            }
        }
    }

    private func row(_ binding: Binding<DraftService>) -> some View {
        let choice = binding.wrappedValue
        let checked = draft.selectedServiceIDs.contains(choice.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    if checked {
                        draft.selectedServiceIDs.remove(choice.id)
                        if expanded == choice.id { expanded = nil }
                    } else {
                        draft.selectedServiceIDs.insert(choice.id)
                    }
                } label: {
                    HStack {
                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(checked ? AppSection.maintenance.color : .secondary)
                        VStack(alignment: .leading) {
                            Text(choice.name)
                            Text(choice.intervalDescription(unit: vehicle.distanceUnit))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(checked ? .isSelected : [])
                if checked {
                    Button(expanded == choice.id ? "Done" : "Edit") {
                        expanded = expanded == choice.id ? nil : choice.id
                    }.buttonStyle(.borderless)
                }
            }
            if checked && expanded == choice.id {
                IntervalInputs(choice: binding, unit: vehicle.distanceUnit)
            }
        }
    }
}

private struct IntervalInputs: View {
    @Binding var choice: DraftService
    let unit: DistanceUnits
    @FocusState private var field: Field?
    private enum Field { case distance, time }

    var body: some View {
        ServiceIntervalFields(distance: $choice.distance, time: $choice.time, months: $choice.months,
                              unit: unit, focus: $field, distanceField: .distance, timeField: .time)
        if !choice.valid && !choice.name.isBlank {
            Text("Enter a distance or time interval.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
