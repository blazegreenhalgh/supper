import SwiftUI

enum OrganizationKind: String, Identifiable, CaseIterable {
    case collections = "Collections"
    case tags = "Tags"

    var id: Self { self }
    var symbol: String { self == .collections ? "folder" : "tag" }
    var newTitle: String { self == .collections ? "New Collection" : "New Tag" }
}

/// Keep navigation and pending confirmations with the library presentation
/// while a household sync or a save refreshes the views behind it.
@Observable final class LibraryOrganization: Identifiable {
    var kind: OrganizationKind
    fileprivate var editing: LibraryItem? {
        didSet { if editing == nil { confirmingDeletion = false } }
    }
    var confirmingDeletion = false
    var query = ""

    init(_ kind: OrganizationKind) { self.kind = kind }
}

struct LibraryOrganizationView: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss
    @Bindable var organization: LibraryOrganization
    private var query: String { organization.query }
    private var kind: OrganizationKind { organization.kind }

    private var collections: [RecipeCollection] {
        store.userCollections.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    private var tags: [String] {
        store.tags.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Organize", selection: $organization.kind) {
                    ForEach(OrganizationKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                .onChange(of: kind) { organization.query = "" }

                Section {
                    Button(kind.newTitle, systemImage: "plus") {
                        organization.editing = kind == .collections ? .collection(store.newCollection(named: "")) : .tag("")
                    }
                    .accessibilityIdentifier(kind == .collections ? "newLibraryCollection" : "newLibraryTag")
                    if kind == .collections {
                        ForEach(collections) { collection in
                            row(.collection(collection), count: store.recipes.filter { $0.collectionIDs.contains(collection.id) }.count)
                        }
                    } else {
                        ForEach(tags, id: \.self) { tag in
                            row(.tag(tag), count: store.recipes.filter { $0.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }.count)
                        }
                    }
                }
                if !query.isEmpty && (kind == .collections ? collections.isEmpty : tags.isEmpty) {
                    ContentUnavailableView.search(text: query)
                        .listRowBackground(Color.clear)
                } else if kind == .collections && !collections.isEmpty && query.isEmpty {
                    NavigationLink { RecipeSectionOrderView() } label: {
                        Label("Reorder Recipe Sections", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
            .listSectionSpacing(.compact)
            .navigationTitle("Organize").navigationBarTitleDisplayMode(.inline)
            .modifier(OrganizationSearch(query: $organization.query, kind: kind, count: kind == .collections ? store.userCollections.count : store.tags.count))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .navigationDestination(item: $organization.editing) { item in
                LibraryItemEditor(item: item, recipes: store.recipes, confirmingDeletion: $organization.confirmingDeletion) {
                    organization.kind = item.kind
                    organization.query = ""
                }
            }
            .onChange(of: store.activeHouseholdID) { dismiss() }
        }
    }

    private func row(_ item: LibraryItem, count: Int) -> some View {
        Button {
            organization.confirmingDeletion = false
            organization.editing = item
        } label: {
            HStack {
                Label(item.name, systemImage: kind.symbol).foregroundStyle(.primary)
                Spacer()
                Text(count, format: .number).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.name)
        .accessibilityValue(count == 1 ? "1 recipe" : "\(count) recipes")
        .accessibilityIdentifier((kind == .collections ? "manageCollection-" : "manageTag-") + item.name)
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", role: .destructive) {
                organization.confirmingDeletion = true
                organization.editing = item
            }
        }
    }
}

private struct OrganizationSearch: ViewModifier {
    @Binding var query: String
    let kind: OrganizationKind
    let count: Int

    func body(content: Content) -> some View {
        if count > 8 || !query.isEmpty {
            content.searchable(text: $query, prompt: kind == .collections ? "Find a collection" : "Find a tag")
        } else { content }
    }
}

fileprivate enum LibraryItem: Hashable {
    case collection(RecipeCollection)
    case tag(String)

    var name: String {
        switch self {
        case .collection(let value): value.name
        case .tag(let value): value
        }
    }
    var kind: OrganizationKind {
        switch self {
        case .collection: .collections
        case .tag: .tags
        }
    }
    func contains(_ recipe: Recipe) -> Bool {
        switch self {
        case .collection(let value): recipe.collectionIDs.contains(value.id)
        case .tag(let value): recipe.tags.contains { $0.caseInsensitiveCompare(value) == .orderedSame }
        }
    }
}

private struct LibraryItemEditor: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var naming: Bool
    @State private var name: String
    @State private var onHome = false
    @State private var selected: Set<UUID>
    @State private var error: String?
    private let item: LibraryItem
    private let initial: Set<UUID>
    @Binding private var confirmingDeletion: Bool
    private let onSave: () -> Void
    private var isNew: Bool { item.name.isEmpty }
    private var title: String {
        if isNew { return item.kind.newTitle }
        return item.kind == .collections ? "Edit Collection" : "Edit Tag"
    }

    init(item: LibraryItem, recipes: [Recipe], confirmingDeletion: Binding<Bool>, onSave: @escaping () -> Void) {
        self.item = item
        let ids = Set(recipes.filter(item.contains).map(\.id))
        initial = ids
        _selected = State(initialValue: ids)
        _name = State(initialValue: item.name)
        if case .collection(let collection) = item { _onHome = State(initialValue: collection.isOnHome) }
        _confirmingDeletion = confirmingDeletion
        self.onSave = onSave
    }

    var body: some View {
        Form {
            Section {
                TextField(item.kind == .collections ? "Collection name" : "Tag name", text: $name)
                    .focused($naming).font(.title3.weight(.semibold)).submitLabel(.done)
                if !store.recipes.isEmpty {
                    NavigationLink { OrganizationRecipePicker(recipes: store.recipes, selected: $selected) } label: {
                        LabeledContent(selected.isEmpty ? "Add Recipes" : "Recipes",
                                       value: selected.isEmpty ? "" : "\(selected.count)")
                    }.accessibilityIdentifier("chooseRecipes")
                }
            } footer: {
                if item.kind == .tags && !isNew && item.name != name {
                    Text("Renaming updates every recipe. An existing name combines the tags.")
                }
            }
            if item.kind == .collections { Toggle("Show in Recipes", isOn: $onHome) }
            if !isNew {
                Section {
                    if confirmingDeletion {
                        Text("Remove “\(item.name)” from your library? All recipes will be kept.")
                            .foregroundStyle(.secondary)
                        Button("Cancel", role: .cancel) { confirmingDeletion = false }
                        Button("Delete", role: .destructive, action: delete)
                            .accessibilityIdentifier("confirmOrganizationDelete")
                    } else {
                        Button(item.kind == .collections ? "Delete Collection" : "Delete Tag", role: .destructive) {
                            naming = false
                            confirmingDeletion = true
                        }
                    }
                }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(confirmingDeletion || RecipeTagNames.clean(name).isEmpty)
            }
        }
        .task { if isNew { naming = true } }
        .supperError($error, title: "Couldn’t save changes")
    }

    private func delete() {
        do {
            switch item {
            case .collection(let collection): try store.deleteCollection(collection.id)
            case .tag(let tag): try store.deleteTag(tag)
            }
            confirmingDeletion = false
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        do {
            let added = selected.subtracting(initial)
            let removed = initial.subtracting(selected)
            switch item {
            case .collection(var collection):
                collection.name = name
                collection.isOnHome = onHome
                try store.saveCollection(collection, adding: added, removing: removed)
            case .tag(let tag):
                try store.saveTag(name, replacing: isNew ? nil : tag, adding: added, removing: removed)
            }
            onSave()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// A home section can be empty even when Explore recipes belong to it.
/// Add only the chosen recipes, leaving those hidden memberships untouched.
struct AddCollectionRecipesView: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss
    let collection: RecipeCollection
    @State private var selected: Set<UUID> = []
    @State private var error: String?

    var body: some View {
        NavigationStack {
            OrganizationRecipePicker(recipes: store.recipes.filter(RecipeBrowseScope.recipes.includes), selected: $selected)
                .navigationTitle(collection.name)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            guard let current = store.userCollections.first(where: { $0.id == collection.id }) else {
                                error = "This collection is no longer available."
                                return
                            }
                            do { try store.saveCollection(current, adding: selected); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }.disabled(selected.isEmpty)
                    }
                }
                .onChange(of: store.activeHouseholdID) { dismiss() }
                .supperError($error, title: "Couldn’t add recipes")
        }
    }
}

private struct OrganizationRecipePicker: View {
    let recipes: [Recipe]
    @Binding var selected: Set<UUID>
    @State private var query = ""

    var body: some View {
        List {
            ForEach(recipes.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }) { recipe in
                Button {
                    if !selected.insert(recipe.id).inserted { selected.remove(recipe.id) }
                } label: {
                    HStack(spacing: 12) {
                        RecipeImage(data: recipe.imageData).frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 9))
                        Text(recipe.title).foregroundStyle(.primary)
                        Spacer()
                        if selected.contains(recipe.id) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }.contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recipe.title)
                .accessibilityAddTraits(selected.contains(recipe.id) ? .isSelected : [])
            }
        }
        .searchable(text: $query, prompt: "Find a recipe")
        .navigationTitle("Recipes").navigationBarTitleDisplayMode(.inline)
    }
}

private struct RecipeSectionOrderView: View {
    @EnvironmentObject private var store: RecipeStore
    @State private var error: String?
    var body: some View {
        List {
            ForEach(store.collectionSections) { collection in
                if collection.id == RecipeCollection.allRecipesID {
                    Label("My Recipes", systemImage: "square.grid.2x2")
                } else {
                    Label(collection.name, systemImage: collection.isOnHome ? "folder" : "eye.slash")
                        .foregroundStyle(collection.isOnHome ? .primary : .secondary)
                }
            }.onMove { offsets, destination in
                var ids = store.collectionSections.map(\.id)
                ids.move(fromOffsets: offsets, toOffset: destination)
                do { try store.reorderCollections(ids) }
                catch { self.error = error.localizedDescription }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Recipe Sections").navigationBarTitleDisplayMode(.inline)
        .supperError($error, title: "Couldn’t reorder sections")
    }
}

struct RecipeLocationButton: View {
    @EnvironmentObject private var store: RecipeStore
    let recipe: Recipe

    var body: some View {
        Button(recipe.isInExplore ? "Move to My Recipes" : "Move to Explore", systemImage: recipe.isInExplore ? "fork.knife" : "safari") {
            do { try store.setExplore(!recipe.isInExplore, recipeID: recipe.id) }
            catch { store.errorMessage = error.localizedDescription }
        }
        .accessibilityIdentifier("moveRecipeLocation")
        .accessibilityHint(recipe.isInExplore ? "Moves this recipe from Explore to your regular recipes" : "Saves this recipe for later in Explore")
    }
}
