import CoreData
import SwiftUI

struct AddEditRepairView: View {
    var vehicle: Vehicle? = nil
    var repair: Repair? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        if let owner = vehicle ?? repair?.vehicle {
            AddEditRecordView(vehicle: owner, repair: repair, startingRepair: true, onDelete: onDelete)
        }
    }
}

struct RepairCategoryMenu: View {
    @Environment(\.managedObjectContext) private var context
    @Binding var selection: RepairCategory?
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \RepairCategory.name_, ascending: true)],
                  predicate: NSPredicate(format: "isArchived == NO"))
    private var categories: FetchedResults<RepairCategory>
    @State private var creating = false
    @State private var managing = false
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            Picker("Category", selection: $selection) {
                Text("None").tag(nil as RepairCategory?)
                ForEach(RepairCategoryMaintenance.visibleCategories(from: Array(categories))) { category in
                    Text(category.name).tag(Optional(category))
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("New Category…", systemImage: "plus") {
                name = ""
                creating = true
            }
            Button("Manage Categories…", systemImage: "list.bullet") { managing = true }
        } label: {
            HStack(spacing: 5) {
                Text(selection?.name ?? String(localized: "Category"))
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Repair category")
        .accessibilityValue(selection?.name ?? String(localized: "None"))
        .alert("New Category", isPresented: $creating) {
            TextField("Category Name", text: $name).textInputAutocapitalization(.words)
            Button("Add") {
                do { selection = try RepairCategoryMaintenance.add(name, in: context) }
                catch { errorMessage = error.localizedDescription }
            }.disabled(name.isBlank)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Unable to Save", isPresented: .init(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(errorMessage ?? "") }
        .sheet(isPresented: $managing) {
            NavigationStack {
                RepairCategorySelectionView(selection: $selection)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { managing = false } }
                    }
            }
        }
        .onChange(of: categories.map(\.objectID)) {
            if selection?.isArchived == true || selection?.isDeleted == true { selection = nil }
        }
    }
}

private struct RepairCategorySelectionView: View {
    @Environment(\.managedObjectContext) private var context
    @Binding private var selection: RepairCategory?
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \RepairCategory.name_, ascending: true)],
        predicate: NSPredicate(format: "isArchived == NO")
    ) private var categories: FetchedResults<RepairCategory>

    @State private var showingNewCategoryAlert = false
    @State private var newCategoryName = ""
    @State private var showingRenameAlert = false
    @State private var categoryToRename: RepairCategory?
    @State private var renamedCategory = ""
    @State private var showingDeleteConfirmation = false
    @State private var categoryToDelete: RepairCategory?

    init(selection: Binding<RepairCategory?>) {
        self._selection = selection
    }

    private var visibleCategories: [RepairCategory] {
        RepairCategoryMaintenance.visibleCategories(from: Array(categories))
    }

    var body: some View {
        List {
            Section {
                ForEach(visibleCategories, id: \.objectID) { category in
                    Button {
                        selection = isSelected(category) ? nil : category
                    } label: {
                        LabeledContent(category.name) {
                            if isSelected(category) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(AppSection.repairs.color)
                            } else {
                                Image(systemName: "circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .imageScale(.large)
                        .foregroundStyle(Color.primary)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash") {
                            categoryToDelete = category
                            showingDeleteConfirmation = true
                        }
                        .tint(.red)
                    }
                    .swipeActions(edge: .leading) {
                        Button("Rename", systemImage: "pencil") {
                            categoryToRename = category
                            renamedCategory = category.name
                            showingRenameAlert = true
                        }
                        .tint(AppSection.repairs.color)
                    }
                }
            } footer: {
                Text("Use categories to organize repairs and group them in the repairs list.")
            }
        }
        .navigationTitle("Category")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Category", systemImage: "plus") {
                    newCategoryName = ""
                    showingNewCategoryAlert = true
                }
            }
        }
        .alert("New Category", isPresented: $showingNewCategoryAlert) {
            TextField("Category Name", text: $newCategoryName)
                .textInputAutocapitalization(.words)

            Button("Add") {
                addCategory()
            }
            .disabled(newCategoryName.isBlank)

            Button("Cancel", role: .cancel) {
                newCategoryName = ""
            }
        }
        .alert("Rename Category", isPresented: $showingRenameAlert) {
            TextField("Category Name", text: $renamedCategory)
                .textInputAutocapitalization(.words)

            Button("Rename") {
                renameCategory()
            }
            .disabled(renamedCategory.isBlank)

            Button("Cancel", role: .cancel) { }
        }
        .confirmationDialog(
            "Delete Category?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteCategory()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Repairs in this category will become uncategorized.")
        }
        .tint(nil)
    }

    private func addCategory() {
        do {
            selection = try RepairCategoryMaintenance.add(newCategoryName, in: context)
            newCategoryName = ""
        } catch {
            print("Failed to create category: \(error.localizedDescription)")
        }
    }

    private func renameCategory() {
        guard let categoryToRename else { return }
        let replacement = normalized(renamedCategory)

        let wasSelected = isSelected(categoryToRename)
        do {
            let category = try RepairCategoryMaintenance.rename(
                categoryToRename, to: replacement, in: context
            )
            if wasSelected { selection = category }
            save()
        } catch {
            print("Failed to rename category: \(error.localizedDescription)")
        }
        self.categoryToRename = nil
    }

    private func deleteCategory() {
        guard let categoryToDelete else { return }

        let wasSelected = isSelected(categoryToDelete)
        do {
            try withAnimation {
                try RepairCategoryMaintenance.archive(categoryToDelete, in: context)
                if wasSelected { selection = nil }
                save()
            }
        } catch {
            print("Failed to delete category: \(error.localizedDescription)")
        }
        self.categoryToDelete = nil
    }

    private func isSelected(_ category: RepairCategory) -> Bool {
        guard let selection else { return false }
        return comparisonKey(for: selection.name) == comparisonKey(for: category.name)
    }

    private func comparisonKey(for category: String) -> String {
        RepairCategoryMaintenance.comparisonKey(for: category)
    }

    private func normalized(_ category: String) -> String {
        category.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        try? context.save()
    }
}

#Preview {
    let context = DataController.preview.container.viewContext
    let vehicle = Vehicle(context: context)
    vehicle.name = "My Car"
    vehicle.odometer = 12345
    
    let repair = Repair(context: context)
    
    return AddEditRepairView(vehicle: vehicle, repair: repair)
}
