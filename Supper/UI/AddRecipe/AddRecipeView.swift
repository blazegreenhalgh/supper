import SwiftUI

extension EnvironmentValues {
    @Entry var openRecipeChat: (() -> Void)? = nil
}

private struct AssistantToolbar: ViewModifier {
    @Environment(\.openRecipeChat) private var openChat
    func body(content: Content) -> some View {
        content.toolbar {
            if let openChat {
                ToolbarItem(placement: .bottomBar) {
                    Button("Ask About Recipe", systemImage: "bubble.left.and.text.bubble.right", action: openChat)
                        .labelStyle(.titleAndIcon)
                        .accessibilityIdentifier("openRecipeChat")
                }
            }
        }
    }
}

extension View {
    func recipeAssistantToolbar() -> some View { modifier(AssistantToolbar()) }
}

struct AddRecipeView: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(EditorialPhotos.self) private var editorialPhotos
    @State private var original: Recipe?
    private let onSaveDraft: ((Recipe) -> Void)?
    @State private var newID = UUID()
    @State private var draft: RecipeDraft
    @State private var loadingPhoto = false
    @State private var photoTask: Task<Void, Never>?
    @State private var editorial = EditorialPhoto()
    @State private var showDetails: Bool
    @State private var incoming: RecipeDraft?
    @State private var pendingImport: RecipeDraft?
    @State private var confirmingDiscard = false
    @State private var initial: RecipeDraft
    @State private var urlText: String
    @State private var showingURLImport = false
    @State private var showingAssistant = false
    @State private var showingChat = false
    @State private var showingCover = false
    @StateObject private var recipeChat = RecipeChatSession()
    @State private var errorMessage: String?
    @State private var householdID: UUID?

    init(recipe: Recipe? = nil, initialCollectionIDs: Set<UUID> = [], onSaveDraft: ((Recipe) -> Void)? = nil) {
        _original = State(initialValue: recipe)
        _showDetails = State(initialValue: recipe != nil)
        self.onSaveDraft = onSaveDraft
        var initial = recipe.map(RecipeDraft.init(recipe:)) ?? RecipeDraft()
        if recipe == nil { initial.collectionIDs = initialCollectionIDs }
        _initial = State(initialValue: initial)
        _draft = State(initialValue: initial)
        _urlText = State(initialValue: recipe?.sourceURL?.absoluteString ?? "")
    }

    private var hasChanges: Bool {
        draft != initial || urlText != (initial.sourceURL?.absoluteString ?? "") || editorial.source != nil
    }

    var body: some View {
        editor
            .environment(\.openRecipeChat, { showingChat = true })
            .sheet(isPresented: $showingChat) {
                RecipeEditorChatView(draft: assistantDraft, session: recipeChat)
            }
            .interactiveDismissDisabled(hasChanges || loadingPhoto)
            .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { editorial.reset(); dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onChange(of: draft.imageData) { _, image in
                if editorial.source != image { editorial.reset() }
            }
            .onChange(of: draft.ingredients.isEmpty && draft.steps.isEmpty) { _, empty in
                if !empty { showDetails = true }
            }
            .onAppear {
                if householdID == nil { householdID = store.activeHouseholdID }
                #if DEBUG
                recipeChat.loadUITestProposal(draft: assistantDraft.wrappedValue, collections: store.collections, householdID: store.activeHouseholdID)
                #endif
            }
            .onDisappear {
                photoTask?.cancel()
                loadingPhoto = false
                recipeChat.stop()
            }
    }

    private var editor: some View {
        NavigationStack {
            Form {
                MealPhotoPicker(imageData: $draft.imageData, loading: $loadingPhoto, work: $photoTask,
                                error: $errorMessage, compact: editingOriginalPhoto) {
                    showingCover = true
                }
                Section {
                    TextField("Recipe name", text: $draft.title)
                        .font(.title3.weight(.semibold))
                        .submitLabel(.done)
                }
                if !editingOriginalPhoto { editorialActions }
                if original == nil || (draft.ingredients.isEmpty && draft.steps.isEmpty) {
                    Section {
                        if !showDetails {
                            Button("Add Recipe Details", systemImage: "list.bullet") { showDetails = true }
                                .accessibilityIdentifier("addRecipeDetails")
                        }
                        Menu("Import Recipe", systemImage: "square.and.arrow.down") {
                            Button("From Website", systemImage: "link") { showingURLImport = true }
                            Button("From Text or Screenshot", systemImage: "text.viewfinder") { showingAssistant = true }
                        }.disabled(loadingPhoto)
                    } footer: {
                        if !showDetails {
                            Text("Save with just a name. You can add ingredients and steps later.")
                        }
                    }
                }
                if showDetails { details }
                if editingOriginalPhoto { editorialActions }
                if draft.imageData == nil {
                    Section {
                        Button("Find or Generate a Cover", systemImage: "photo.badge.plus") { showingCover = true }
                            .disabled(loadingPhoto)
                            .accessibilityIdentifier("generateRecipeCover")
                    }
                }
            }
            .listSectionSpacing(.compact)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden).background(SupperStyle.canvas)
            .navigationTitle(original == nil ? "New Recipe" : "Edit Recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { confirmingDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(onSaveDraft == nil ? "Save" : "Done", action: save)
                        .disabled(loadingPhoto || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .recipeAssistantToolbar()
            .sheet(isPresented: $showingURLImport, onDismiss: finishImport) { URLImportView(onImported: imported) }
            .sheet(isPresented: $showingAssistant, onDismiss: finishImport) { RecipeAssistanceView(onImported: imported) }
            .sheet(isPresented: $showingCover) { RecipeCoverView(draft: assistantDraft, initialMode: draft.imageData == nil ? .generated : .enhanced) }
            .alert("Replace recipe details?", isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }), presenting: pendingImport) { value in
                Button("Replace Details", role: .destructive) { applyImport(value) }
                Button("Keep Draft", role: .cancel) {}
            } message: { _ in Text("Your name, photo, notes and collections will be kept. Imported details will replace the other fields.") }
            .supperError($errorMessage, title: "Recipe")
        }
    }

    private var editingOriginalPhoto: Bool {
        original != nil && draft.imageData == original?.imageData
    }

    @ViewBuilder private var editorialActions: some View {
        if let source = draft.imageData, !loadingPhoto, onSaveDraft == nil {
            Section {
                if let original, editorialPhotos.current(for: original, in: householdID) != nil,
                   source == original.imageData {
                    Text("You can review the pending cover on the recipe.").foregroundStyle(.secondary)
                } else {
                    EditorialPhotoControls(job: editorial, source: source, apply: { proposal in
                        draft = try proposal.applying(to: draft)
                    })
                }
            }
        }
    }

    @ViewBuilder private var details: some View {
        Section("Recipe") {
            NavigationLink {
                IngredientListEditor(content: $draft.ingredientSections, availableSections: draft.methodSections.sections.map(\.title), sourceURL: URL(string: urlText)) {
                    recipeChat.editingField = $0 ? "ingredient" : nil
                }
            } label: {
                editorLink("Ingredients", systemImage: "carrot", detail: draft.ingredients.isEmpty ? "Add" : "\(draft.ingredients.count) items")
            }.accessibilityIdentifier("editIngredients")
            NavigationLink {
                MethodListEditor(content: $draft.methodSections, availableSections: draft.ingredientSections.sections.map(\.title)) {
                    recipeChat.editingField = $0 ? "step" : nil
                }
            } label: {
                editorLink("Method", systemImage: "list.number", detail: draft.steps.isEmpty ? "Add" : "\(draft.steps.count) steps")
            }.accessibilityIdentifier("editMethod")
        }
        Section("Time & servings") {
            LabeledContent("Duration") {
                HStack(spacing: 4) {
                    TextField("Optional", value: $draft.durationMinutes, format: .number)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityLabel("Duration in minutes")
                    Text("min").foregroundStyle(.secondary)
                }
            }
            LabeledContent("Base servings") {
                TextField("Optional", value: $draft.servings, format: .number)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityLabel("Base servings")
            }
        }
        Section("Details") {
            NavigationLink {
                RecipeTagsEditor(tags: $draft.tags, draft: draft)
            } label: { editorLink("Tags", systemImage: "tag", detail: draft.tags.isEmpty ? "Add" : "\(draft.tags.count)") }
            NavigationLink {
                DraftCollectionsEditor(selected: $draft.collectionIDs)
            } label: { editorLink("Collections", systemImage: "folder", detail: draft.collectionIDs.isEmpty ? "Add" : "\(draft.collectionIDs.count)") }
            NavigationLink {
                Form {
                    Section("Notes") { TextField("Anything you’d like to remember", text: $draft.notes, axis: .vertical).lineLimit(8...30) }
                }.navigationTitle("Notes").navigationBarTitleDisplayMode(.inline)
            } label: { editorLink("Notes", systemImage: "note.text", detail: draft.notes.isEmpty ? "Add" : "Edit") }
        }
        Section("Source") {
            TextField("Website URL (optional)", text: $urlText).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }
    private var assistantDraft: Binding<RecipeDraft> {
        Binding(get: {
            var value = draft
            let source = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
            value.sourceURL = source.isEmpty ? nil : URL(string: source)
            return value
        }, set: { draft = $0 })
    }
    private func imported(_ value: RecipeDraft) {
        incoming = value
        showingURLImport = false
        showingAssistant = false
    }

    private func finishImport() {
        guard let value = incoming else { return }
        incoming = nil
        if !draft.ingredients.isEmpty || !draft.steps.isEmpty || !urlText.isEmpty ||
           !draft.tags.isEmpty || draft.servings != nil || draft.durationMinutes != nil {
            pendingImport = value
        } else { applyImport(value) }
    }

    private func applyImport(_ value: RecipeDraft) {
        draft = draft.importingDetails(from: value)
        urlText = draft.sourceURL?.absoluteString ?? ""
        showDetails = true
    }
    private func editorLink(_ title: String, systemImage: String, detail: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }
    private func save() {
        do {
            guard onSaveDraft != nil || householdID == store.activeHouseholdID else { throw SupperError.invalid("The active household changed. Switch back before saving this draft.") }
            let source = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !source.isEmpty {
                guard let url = URL(string: source), ["http", "https"].contains(url.scheme ?? ""), url.host != nil else { throw SupperError.invalid("Use a complete http or https source URL, or leave it empty.") }
                draft.sourceURL = url
            } else { draft.sourceURL = nil }
            draft.tags = RecipeTagNames.normalized(draft.tags)
            guard draft.servings.map({ $0 > 0 }) ?? true, draft.durationMinutes.map({ $0 > 0 }) ?? true else {
                throw SupperError.invalid("Servings and duration must be positive, or leave them empty.")
            }
            guard draft.ingredients.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }), draft.steps.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw SupperError.invalid("Fill in or remove any blank ingredient rows and method steps before saving.")
            }
            if let onSaveDraft, let original {
                onSaveDraft(draft.applying(to: original))
            } else if let original {
                guard let householdID else { throw SupperError.invalid("Choose a household before saving.") }
                try store.saveDraft(draft, original: original, householdID: householdID)
            } else {
                var recipe = draft.makeRecipe()
                recipe.id = newID
                try store.addRecipe(recipe)
            }
            if onSaveDraft == nil, editorial.source != nil, let householdID,
               let recipe = store.recipes.first(where: { $0.id == (original?.id ?? newID) }) {
                editorialPhotos.retain(editorial, for: recipe, in: householdID)
            }
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
