import SwiftUI

struct URLImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var importTask: Task<Void, Never>?
    @State private var isImporting = false
    @State private var errorMessage: String?

    let onImported: (RecipeDraft) -> Void
    private let importer = RecipeImportService()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $urlText)
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .onSubmit(importRecipe)
                        .disabled(isImporting)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Recipe URL")
                } footer: {
                    Text("Paste a recipe link. Review the ingredients and steps before saving.")
                }

                Section {
                    Button {
                        importRecipe()
                    } label: {
                        HStack {
                            if isImporting { ProgressView() }
                            Text(isImporting ? "Importing…" : "Import Recipe")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .supperGlassButton(prominent: true)
                    .controlSize(.large)
                    .disabled(parsedURL == nil || isImporting)
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SupperStyle.canvas)
            .navigationTitle("Import from URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { importTask?.cancel(); dismiss() } }
            }
            .onDisappear { importTask?.cancel() }
            .alert("Couldn't import recipe", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "Unknown error")
            }
        }
    }

    private var parsedURL: URL? {
        guard let url = URL(string: urlText.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }

    private func importRecipe() {
        guard !isImporting, let url = parsedURL else { return }
        isImporting = true
        importTask = Task {
            do {
                let draft = try await importer.importRecipe(from: url)
                await MainActor.run {
                    isImporting = false
                    guard !Task.isCancelled else { return }
                    onImported(draft)
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    if !(error is CancellationError) { errorMessage = error.localizedDescription }
                }
            }
        }
    }
}
