import SwiftUI

struct EditorialPhotoControls: View {
    let job: EditorialPhoto
    let source: Data
    var saved = false
    var onStart: (() -> Void)? = nil
    let apply: (RecipePhotoProposal) throws -> Void
    @ObservedObject private var settings = OpenAISettings.shared
    @State private var reviewing: RecipePhotoProposal?
    @State private var saveError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch job.phase {
            case .idle:
                if settings.isConfigured || EditorialPhotoFixture.enabled {
                    Button(action: create) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Create Editorial Photo", systemImage: "sparkles")
                                .font(.headline).foregroundStyle(.tint)
                            Text("Sends this photo to OpenAI. API charges apply.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Create Editorial Photo")
                    .accessibilityHint("Sends this photo to OpenAI. API charges apply.")
                    .accessibilityIdentifier("createEditorialPhoto")
                } else {
                    NavigationLink { AISettingsView() } label: {
                        Label("Set Up Editorial Photos", systemImage: "sparkles")
                    }
                }
            case .creating(let start):
                HStack {
                    ProgressView()
                    Text("Creating photo…")
                    Spacer()
                    Text(start, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                }.accessibilityElement(children: .combine).accessibilityIdentifier("creatingEditorialPhoto")
                Text(saved ? "Keep Supper open. You can browse while your photo is being created." : "You can save now and review the cover on this recipe while Supper stays open.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Stop", role: .cancel) { job.reset() }
            case .ready(let proposal):
                Button { reviewing = proposal } label: {
                    HStack(spacing: 12) {
                        RecipeImage(data: proposal.image).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 10))
                        Text("Review Editorial Photo").font(.headline).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary).imageScale(.small)
                    }.contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("reviewEditorialPhoto")
            case .failed(let details):
                Label("Couldn’t create the photo", systemImage: "exclamationmark.triangle").font(.headline)
                Text(details.components(separatedBy: "\n\n").first ?? details)
                    .font(.subheadline).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { recovery(details) }
                    VStack(alignment: .leading, spacing: 12) { recovery(details) }
                }
                NavigationLink("Open AI Settings") { AISettingsView() }.font(.subheadline)
            }
        }
        .buttonStyle(.borderless)
        .padding(saved ? 16 : 0)
        .background(saved ? SupperStyle.surface : Color.clear, in: .rect(cornerRadius: 20))
        .sheet(item: $reviewing) { proposal in
            RecipePhotoReviewView(proposal: proposal, blocker: proposal.previousImage == source ? nil : "Your photo has changed.", savesImmediately: saved, keepOriginal: {
                job.reset()
                reviewing = nil
            }) {
                do {
                    try apply(proposal)
                    job.reset()
                    reviewing = nil
                } catch {
                    reviewing = nil
                    saveError = error.localizedDescription
                }
            }
        }
        .supperError($saveError, title: "Couldn’t use this photo")
    }

    @ViewBuilder private func recovery(_ details: String) -> some View {
        Button("Try Again", action: create)
        Button("Copy Details") { UIPasteboard.general.string = details }
        Button("Dismiss") { job.reset() }
    }

    private func create() {
        job.start(source: source) { try await RecipePhotoService.editorialCover(from: $0) }
        onStart?()
    }
}
