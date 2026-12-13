import SwiftUI

struct RecipeDetailView: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(EditorialPhotos.self) private var editorialPhotos
    let recipeID: UUID
    private var preview: Binding<Recipe>?
    @State private var showingIngredients = false
    @State private var showingEditor = false
    @State private var organizing: OrganizationKind?
    @State private var selectedServings: Int?
    @State private var section = "Ingredients"
    @State private var byShoppingCategory = false
    private var recipe: Recipe? { preview?.wrappedValue ?? store.recipes.first { $0.id == recipeID } }

    init(recipeID: UUID) { self.recipeID = recipeID; preview = nil }
    init(preview: Binding<Recipe>) { recipeID = preview.wrappedValue.id; self.preview = preview }

    var body: some View {
        Group {
            if let recipe {
                ScrollView {
                    VStack(spacing: 0) {
                        if recipe.imageData != nil { hero(recipe) }
                        VStack(alignment: .leading, spacing: 22) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(recipe.title).font(.title.bold())
                                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                                metadata(recipe)
                            }
                            if preview == nil, let source = recipe.imageData, let household = store.activeHouseholdID,
                               let pending = editorialPhotos.current(for: recipe, in: household) {
                                photoActions(job: pending, source: source, household: household)
                            }
                            if preview == nil && recipe.isInExplore {
                                RecipeLocationButton(recipe: recipe).buttonStyle(.bordered)
                            }
                            if recipe.ingredients.isEmpty && recipe.steps.isEmpty {
                                Button { showingEditor = true } label: {
                                    Label("Add Recipe Details", systemImage: "list.bullet").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered).controlSize(.large)
                                .accessibilityIdentifier("completeRecipe")
                            } else if recipe.servings != nil {
                                servings(recipe)
                            }
                            if !recipe.ingredients.isEmpty {
                                HStack(spacing: 12) {
                                    if recipe.steps.isEmpty {
                                        Text("Ingredients").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                                        Spacer()
                                    } else {
                                        Picker("Recipe section", selection: $section) {
                                            Text("Ingredients").tag("Ingredients")
                                            Text("Method").tag("Method")
                                        }.pickerStyle(.segmented)
                                    }
                                    if section == "Ingredients" || recipe.steps.isEmpty { ingredientGrouping }
                                }
                            }
                            if !recipe.ingredients.isEmpty && (section == "Ingredients" || recipe.steps.isEmpty) { ingredients(recipe) }
                            if !recipe.steps.isEmpty && (section == "Method" || recipe.ingredients.isEmpty) { RecipeMethodView(steps: recipe.steps, ingredients: recipe.ingredients, baseServings: recipe.servings, selectedServings: selectedServings) }
                            let notes = RecipePhotoProposal.cookingNotes(recipe.notes)
                            if !notes.isEmpty {
                                DisclosureGroup("Notes") { Text(notes).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 10) }.tint(.primary)
                            }
                            if preview == nil && !recipe.ingredients.isEmpty && (section == "Ingredients" || recipe.steps.isEmpty) {
                                Button { showingIngredients = true } label: {
                                    Label("Add to groceries", systemImage: "cart.badge.plus").frame(maxWidth: .infinity)
                                }.buttonStyle(.borderedProminent).controlSize(.large)
                            }
                            if let url = recipe.sourceURL {
                                Link("Original recipe", destination: url)
                                    .font(.subheadline).buttonStyle(.plain).foregroundStyle(.tint)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.vertical, 6)
                            }
                        }
                        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 40)
                        .frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
                    }
                }
                .background(SupperStyle.canvas)
                .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: section)
                .ignoresSafeArea(.container, edges: recipe.imageData == nil ? [] : .top)
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Edit") { showingEditor = true }.accessibilityIdentifier("editRecipe") }
                    ToolbarItem(placement: .topBarTrailing) {
                        if preview == nil {
                            Menu("Recipe options", systemImage: "ellipsis") {
                                RecipeLocationButton(recipe: recipe)
                                if !recipe.ingredients.isEmpty {
                                    Button("Add to groceries", systemImage: "cart.badge.plus") { showingIngredients = true }
                                        .accessibilityIdentifier("recipeMenuAddToGroceries")
                                }
                                if let url = recipe.sourceURL { ShareLink(item: url) }
                            }
                        }
                    }
                }
                .sheet(isPresented: $showingEditor) {
                    if let preview { AddRecipeView(recipe: recipe, onSaveDraft: { preview.wrappedValue = $0 }) }
                    else { AddRecipeView(recipe: recipe) }
                }
                .sheet(isPresented: $showingIngredients) { AddIngredientsToGroceryView(recipe: recipe, servings: selectedServings ?? recipe.servings) }
                .sheet(item: $organizing) { kind in
                    if let preview {
                        RecipeOrganizationSheet(recipe: recipe, kind: kind, isPreview: true) { draft, _ in
                            preview.wrappedValue.tags = draft.tags
                            preview.wrappedValue.collectionIDs = draft.collectionIDs
                        }
                    } else { RecipeOrganizationSheet(recipe: recipe, kind: kind) }
                }
                .onAppear { if selectedServings == nil { selectedServings = recipe.servings } }
                .onChange(of: recipe.servings) { _, value in selectedServings = value }
            } else { ContentUnavailableView("Recipe unavailable", systemImage: "fork.knife") }
        }
    }
    private func metadata(_ recipe: Recipe) -> some View {
        let names = store.userCollections.filter { recipe.collectionIDs.contains($0.id) }.map(\.name)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { metadataItems(recipe, collections: names) }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 0) { metadataItems(recipe, collections: names) }
        }
        .font(.subheadline).foregroundStyle(.secondary)
    }

    @ViewBuilder private func metadataItems(_ recipe: Recipe, collections: [String]) -> some View {
        if let duration = recipe.durationMinutes {
            Label("\(duration) min", systemImage: "clock")
        }
        ForEach(OrganizationKind.allCases) { kind in
            let items = kind == .collections ? collections : recipe.tags
            let label = (items.first ?? kind.rawValue) + (items.count > 1 ? " +\(items.count - 1)" : "")
            Button { organizing = kind } label: {
                Label(label, systemImage: kind.symbol)
                    .lineLimit(2).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.tint)
            .accessibilityLabel(kind.rawValue)
            .accessibilityValue(items.joined(separator: ", "))
            .accessibilityIdentifier(kind == .collections ? "recipeCollections" : "recipeTags")
        }
    }

    private func photoActions(job: EditorialPhoto, source: Data, household: UUID) -> some View {
        EditorialPhotoControls(job: job, source: source, saved: true) { proposal in
            guard store.activeHouseholdID == household,
                  let latest = store.recipes.first(where: { $0.id == recipeID }),
                  editorialPhotos.current(for: latest, in: household) === job else {
                throw SupperError.invalid("The recipe changed. Reopen it to review the latest photo.")
            }
            try store.acceptCover(proposal, recipeID: recipeID, householdID: household)
            editorialPhotos.remove(recipeID)
        }
    }

    private func hero(_ recipe: Recipe) -> some View {
        Color.clear.aspectRatio(1.16, contentMode: .fit).frame(maxHeight: 480)
            .overlay { RecipeImage(data: recipe.imageData) }
            .overlay(alignment: .bottom) {
                if !reduceTransparency {
                    LinearGradient(colors: [SupperStyle.canvas.opacity(0), SupperStyle.canvas], startPoint: .top, endPoint: .bottom)
                        .frame(height: 50).allowsHitTesting(false)
                }
            }
            .accessibilityIdentifier("recipeHero")
    }
    @ViewBuilder private func servings(_ recipe: Recipe) -> some View {
        if let base = recipe.servings, base > 0 {
            VStack(alignment: .leading, spacing: 6) {
                Stepper(value: Binding(get: { selectedServings ?? base }, set: { selectedServings = $0 }), in: 1...100) {
                    Label("\(selectedServings ?? base) servings", systemImage: "person.2")
                }
                if (selectedServings ?? base) != base {
                    Button("Reset to recipe’s \(base) servings") { selectedServings = base }.font(.caption)
                }
            }
        }
    }
    private var ingredientGrouping: some View {
        Menu("Ingredient grouping", systemImage: "line.3.horizontal.decrease") {
            Picker("Organise ingredients by", selection: $byShoppingCategory) {
                Text("Recipe sections").tag(false)
                Text("Shopping categories").tag(true)
            }
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
    }

    private func ingredients(_ recipe: Recipe) -> some View {
        let scaled = recipe.ingredients.map { $0.scaled(from: recipe.servings, to: selectedServings) }
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(IngredientSection.sections(scaled, byShoppingCategory: byShoppingCategory)) { group in
                VStack(alignment: .leading, spacing: 8) {
                    if group.title != "Ingredients" { Text(group.title.capitalized).font(.subheadline.weight(.semibold)).textCase(nil).padding(.top, 12).accessibilityAddTraits(.isHeader) }
                    LazyVStack(spacing: 4) {
                        ForEach(group.ingredients) { ingredient in
                            IngredientLabel(ingredient: ingredient)
                        }
                    }
                }
            }
        }
    }
}

private struct RecipeMethodView: View {
    let steps: [RecipeStep]
    let ingredients: [Ingredient]
    let baseServings: Int?
    let selectedServings: Int?
    @State private var ingredientMatches: StepIngredientMatches?
    @State private var selectedStep = 0
    @State private var showingFullScreen = false

    var body: some View {
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Button { showingFullScreen = true } label: {
                    Label("Start Cooking", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("fullScreenMethod")
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                        VStack(alignment: .leading, spacing: 8) {
                            if !step.group.isEmpty, index == 0 || steps[index - 1].group != step.group {
                                Text(step.group).font(.headline).accessibilityAddTraits(.isHeader)
                            }
                            Text("Step \(index + 1)")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                            Text(step.text)
                                .font(.callout).foregroundStyle(.primary)
                                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .fullScreenCover(isPresented: $showingFullScreen) {
                FullScreenMethodView(steps: steps, ingredients: ingredients, baseServings: baseServings, selectedServings: selectedServings, selectedStep: $selectedStep, matches: $ingredientMatches)
            }
        }
    }
}

private struct FullScreenMethodView: View {
    @Environment(\.dismiss) private var dismiss
    let steps: [RecipeStep]
    let ingredients: [Ingredient]
    let baseServings: Int?
    let selectedServings: Int?
    @Binding var selectedStep: Int
    @Binding var matches: StepIngredientMatches?
    @State private var isMatching = false
    @State private var retry = 0
    private struct MatchingRequest: Hashable { let input: StepIngredientInput; let retry: Int }
    private var input: StepIngredientInput { StepIngredientInput(ingredients: ingredients, steps: steps) }
    private var displayedMatches: StepIngredientMatches {
        if let matches, matches.input == input { return matches }
        return StepIngredientMatching.explicitMatches(input)
    }
    private var currentIndex: Int { min(max(selectedStep, 0), max(steps.count - 1, 0)) }
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                if !steps.isEmpty {
                    VStack(alignment: .leading, spacing: 24) {
                        Color.clear.frame(height: 0).id("stepTop")
                        ProgressView(value: Double(currentIndex + 1), total: Double(steps.count))
                            .accessibilityLabel("Recipe step")
                        if !steps[currentIndex].group.isEmpty {
                            Text(steps[currentIndex].group).font(.headline).foregroundStyle(.secondary)
                        }
                        Text(steps[currentIndex].text)
                            .font(.title2).lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("fullScreenStepText")
                        if !ingredients.isEmpty { stepIngredients }
                    }.padding(24).frame(maxWidth: 680).frame(maxWidth: .infinity)
                }
            }
            .onChange(of: currentIndex) { _, _ in proxy.scrollTo("stepTop", anchor: .top) }
            }
            .task(id: MatchingRequest(input: input, retry: retry)) { await matchIngredients(force: retry > 0) }
            .background(SupperStyle.canvas)
            .navigationTitle("Step \(currentIndex + 1) of \(steps.count)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("closeFullScreenMethod")
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Previous", systemImage: "chevron.left") { selectedStep = currentIndex - 1 }
                        .supperGlassButton().disabled(currentIndex == 0)
                        .accessibilityIdentifier("previousFullScreenStep")
                    Spacer(minLength: 12)
                    Button("Next", systemImage: "chevron.right") { selectedStep = currentIndex + 1 }
                        .supperGlassButton(prominent: true).disabled(currentIndex >= steps.count - 1)
                        .accessibilityIdentifier("nextFullScreenStep")
                }.controlSize(.large).padding(20).frame(maxWidth: 680).frame(maxWidth: .infinity)
                    .background(SupperStyle.canvas)
            }
        }
    }
    private var stepIngredients: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("For this step").font(.headline).accessibilityAddTraits(.isHeader)
            if isMatching {
                ProgressView("Matching recipe ingredients…").font(.caption)
            }
            let relevant = displayedMatches.ingredients(for: steps[currentIndex].id,
                baseServings: baseServings, selectedServings: selectedServings)
            if relevant.isEmpty {
                Text("No ingredients identified for this step.").font(.callout).foregroundStyle(.secondary)
            } else {
                ingredientRows(relevant, prefix: "stepIngredient")
            }
            if !relevant.isEmpty { Text(amountsNote).font(.caption).foregroundStyle(.secondary) }
            if !isMatching, let notice = displayedMatches.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
                Button("Retry matching") { retry += 1 }.font(.caption).disabled(isMatching)
            }
            DisclosureGroup("All ingredients") {
                ingredientRows(ingredients.map { $0.scaled(from: baseServings, to: selectedServings) }, prefix: "allIngredient")
            }.font(.subheadline).padding(.top, 8)
        }
    }
    private var amountsNote: String {
        if let baseServings, baseServings > 0, let selectedServings, selectedServings > 0 {
            return "Recipe amounts for \(selectedServings) servings. Follow any split amounts in the step."
        }
        return "Recipe amounts. Follow any split amounts in the step."
    }
    private func ingredientRows(_ items: [Ingredient], prefix: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(IngredientSection.sections(items, byShoppingCategory: false)) { section in
                if section.title != "Ingredients" {
                    Text(section.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 8)
                }
                ForEach(section.ingredients) { ingredient in
                    IngredientLabel(ingredient: ingredient)
                        .accessibilityIdentifier("\(prefix)-\(ingredient.name)")
                }
            }
        }
    }
    @MainActor private func matchIngredients(force: Bool = false) async {
        guard RecipeEditorAssistant.isAvailable, !ingredients.isEmpty, force || matches?.input != input else { return }
        isMatching = true
        defer { isMatching = false }
        do {
            let result = try await CloudRecipeAssistant().ingredientsByStep(input)
            try Task.checkCancellation()
            matches = result
        } catch { /* Closing the sheet cancels assistance without changing the recipe. */ }
    }

}
