import SwiftUI

struct AISettingsView: View {
    @ObservedObject private var settings = OpenAISettings.shared
    @State private var key = ""
    @State private var status: String?
    @State private var error: String?
    @State private var testing = false
    @State private var task: Task<Void, Never>?
    @State private var confirmingRemoval = false
    @FocusState private var keyFocused: Bool

    var body: some View {
        Form {
            Section {
                Label(settings.isConfigured ? "API key saved on this device" : "Connect your OpenAI account", systemImage: settings.isConfigured ? "checkmark.shield" : "key")
                SecureField(settings.isConfigured ? "Replacement API key" : "OpenAI API key", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                    .focused($keyFocused)
                    .accessibilityIdentifier("openAIKeyInput")
                Button(settings.isConfigured ? "Replace key" : "Save key") {
                    do { try settings.save(key); key = ""; keyFocused = false; status = "Key saved in Keychain." }
                    catch { self.error = error.localizedDescription }
                }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || testing)
                    .accessibilityIdentifier("saveOpenAIKey")
                if settings.isConfigured {
                    if testing { ProgressView("Checking model access…") }
                    Button("Test connection", systemImage: "network") { test(photo: false) }
                        .disabled(testing || !key.isEmpty)
                    Button("Check Photo Model", systemImage: "photo") { test(photo: true) }
                        .disabled(testing || !key.isEmpty)
                        .accessibilityIdentifier("checkEditorialModel")
                    Text("Test connection checks the text model. Check Photo Model looks up the editorial model without sending a photo or creating an image.")
                        .font(.footnote).foregroundStyle(.secondary)
                    DisclosureGroup("Remove key", isExpanded: $confirmingRemoval) {
                        Text("Your recipes will stay in your library. You’ll need a key to use AI features again.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Remove from This Device", systemImage: "trash", role: .destructive) {
                            do {
                                try settings.remove()
                                confirmingRemoval = false
                                key = ""
                                status = "Key removed. Your recipes have not changed."
                            } catch { self.error = error.localizedDescription }
                        }.accessibilityIdentifier("confirmRemoveOpenAIKey")
                    }
                    .disabled(testing || !key.isEmpty)
                }
                if let status { Text(status).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("openAIKeyStatus") }
            } header: { Text("Your API key") } footer: {
                Text("Your key stays in Keychain on this device. Set up AI separately on each device. The connection test needs permission to read models.")
            }
            Section("AI features") {
                LabeledContent("Recipe search & editing", value: "GPT-5.6 Terra")
                LabeledContent("Recipe covers", value: "GPT Image 2.5 Flare")
                LabeledContent("Covers from your photo", value: "GPT Image 2.5 Sunburst")
                Text("Recipe discovery only imports published recipes. Ask AI shows online sources and lets you review changes before applying them.")
                Text("Formatting, simple tags and text recognition stay on-device. Manual editing and URL import don’t require a key.")
            }
            Section {
                Text("Editorial photos send your chosen image to OpenAI with camera metadata removed. Generating a cover from a recipe sends its name and ingredients. Other AI features send relevant recipe content, including text recognised on your device. Online searches download photos and recipes from publishers.")
                Text("OpenAI bills API usage separately from ChatGPT. You can browse Supper while a requested photo is being created. OpenAI’s API data policies apply.")
                Link("Create an API key", destination: URL(string: "https://platform.openai.com/api-keys")!)
                Link("Manage API billing", destination: URL(string: "https://platform.openai.com/settings/organization/billing/overview")!)
                Link("OpenAI API data policies", destination: URL(string: "https://developers.openai.com/api/docs/guides/your-data")!)
            } header: { Text("Privacy & usage") }
        }
        .navigationTitle("AI").navigationBarTitleDisplayMode(.inline)
        .onAppear { settings.refresh() }
        .onDisappear { task?.cancel(); key = "" }
        .supperError($error, title: "OpenAI connection")
    }

    private func test(photo: Bool) {
        testing = true; status = nil
        task = Task {
            defer { testing = false }
            do {
                let client = try OpenAIKeyStore.client()
                if photo { try await client.checkEditorialPhotoModel() }
                else { try await client.testConnection() }
                try Task.checkCancellation()
                status = photo
                    ? "OpenAI lists the editorial model for this key. Edit permission and credits are checked when you create a photo."
                    : "Connected to the text model. Use Check Photo Model to check editorial photos."
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
