import SwiftUI

/// Both tabs edit a private copy. A recipe in an editor or discovery preview
/// hands the changes back to its owner instead of writing through to the store.
struct RecipeOrganizationSheet: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss
    @State private var original: Recipe
    @State private var draft: RecipeDraft
    @State private var pending: [RecipeCollection]
    @State private var kind: OrganizationKind
    @State private var newName = ""
    @State private var addedTags: [String] = []
    @State private var householdID: UUID?
    @State private var error: String?
    @FocusState private var typing: Bool
    private let isPreview: Bool
    private let onSaveDraft: ((RecipeDraft, [RecipeCollection]) -> Void)?

    init(recipe: Recipe, kind: OrganizationKind, pending: [RecipeCollection] = [], isPreview: Bool = false,
         onSaveDraft: ((RecipeDraft, [RecipeCollection]) -> Void)? = nil) {
        _original = State(initialValue: recipe)
        _draft = State(initialValue: RecipeDraft(recipe: recipe))
        _pending = State(initialValue: pending)
        _kind = State(initialValue: kind)
        self.isPreview = isPreview
        self.onSaveDraft = onSaveDraft
    }

    private var collections: [RecipeCollection] { pending + store.userCollections }
    private var tags: [String] {
        RecipeTagNames.normalized(addedTags + original.tags + store.tags + draft.tags)
    }
    private var cleanName: String { RecipeTagNames.clean(newName) }

    var body: some View {
        NavigationStack {
            List {
                Picker("Organize recipe", selection: $kind) {
                    ForEach(OrganizationKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                .onChange(of: kind) { old, _ in
                    addName(to: old)
                    typing = false
                }
                Section {
                    if kind == .tags || !isPreview { nameField }
                    if kind == .collections {
                        ForEach(collections) { collection in
                            choice(collection.name, selected: draft.collectionIDs.contains(collection.id)) {
                                if !draft.collectionIDs.insert(collection.id).inserted {
                                    draft.collectionIDs.remove(collection.id)
                                }
                            }
                        }
                        if collections.isEmpty && isPreview {
                            Text("Create collections in your library to use them here.").foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(tags, id: \.self) { tag in
                            let matches: (String) -> Bool = { $0.caseInsensitiveCompare(tag) == .orderedSame }
                            choice(tag, selected: draft.tags.contains(where: matches)) {
                                if draft.tags.contains(where: matches) { draft.tags.removeAll(where: matches) }
                                else { draft.tags.append(tag) }
                            }
                        }
                    }
                }
                if kind == .tags { TagSuggestions(draft: $draft) }
            }
            .accessibilityIdentifier("organizationChoices")
            .listSectionSpacing(.compact)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Organize Recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(onSaveDraft == nil ? "Save" : "Done", action: save) }
            }
            .onAppear { if householdID == nil { householdID = store.activeHouseholdID } }
            .supperError($error, title: "Couldn’t update recipe")
        }
    }

    private var nameField: some View {
        HStack {
            TextField(kind.newTitle, text: $newName)
                .focused($typing)
                .submitLabel(.done).onSubmit { addName(to: kind) }
                .accessibilityIdentifier(kind == .tags ? "recipeTagsText" : "recipeCollectionText")
            Button(kind == .tags ? "Add tag" : "Add collection", systemImage: "plus.circle.fill") {
                addName(to: kind)
                typing = false
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).font(.title2)
            .disabled(cleanName.isEmpty)
            .accessibilityIdentifier(kind == .tags ? "addSingleRecipeTag" : "addRecipeCollection")
        }
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: kind.symbol)
                Spacer()
                if selected { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func addName(to target: OrganizationKind) {
        let name = cleanName
        newName = ""
        guard !name.isEmpty else { return }
        if target == .tags {
            let match = tags.first { $0.caseInsensitiveCompare(name) == .orderedSame }
            if match == nil { addedTags.insert(name, at: 0) }
            draft.tags = RecipeTagNames.normalized(draft.tags + [match ?? name])
        } else if let existing = collections.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            draft.collectionIDs.insert(existing.id)
        } else if !isPreview {
            var collection = store.newCollection(named: name)
            collection.order += pending.count
            pending.append(collection)
            draft.collectionIDs.insert(collection.id)
        }
    }

    private func save() {
        do {
            guard let householdID, householdID == store.activeHouseholdID else {
                throw SupperError.invalid("The household changed. Reopen the recipe to continue.")
            }
            addName(to: kind)
            if let onSaveDraft { onSaveDraft(draft, pending) }
            else { try store.saveDraft(draft, original: original, householdID: householdID, newCollections: pending) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct TagSuggestions: View {
    @Binding var draft: RecipeDraft
    @State private var suggestions: [String] = []
    @State private var task: Task<Void, Never>?
    @State private var error: String?

    var body: some View {
        Section {
            if task != nil {
                ProgressView("Suggesting tags…")
                Button("Cancel suggestions") { task?.cancel() }
            } else { Button("Suggest tags", systemImage: "sparkles", action: suggest) }
            ForEach(suggestions, id: \.self) { tag in
                Button("Add “\(tag)”", systemImage: "plus.circle") {
                    draft.tags = RecipeTagNames.normalized(draft.tags + [tag])
                    suggestions.removeAll { $0 == tag }
                }
            }
        }
        .onDisappear { task?.cancel() }.supperError($error, title: "Tag suggestions")
    }

    private func suggest() {
        task = Task {
            defer { task = nil }
            do {
                let values = try await OnDeviceRecipeAssistant().suggestTags(for: draft)
                try Task.checkCancellation()
                suggestions = RecipeTagNames.normalized(values).filter { candidate in
                    !draft.tags.contains { $0.caseInsensitiveCompare(candidate) == .orderedSame }
                }
                if suggestions.isEmpty { error = "No additional tags suggested. You can add your own tag above." }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
