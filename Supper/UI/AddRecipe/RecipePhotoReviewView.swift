import SwiftUI

struct RecipePhotoReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let proposal: RecipePhotoProposal
    let blocker: String?
    var savesImmediately = false
    var keepOriginal: (() -> Void)? = nil
    let apply: () -> Void
    @State private var showingOriginal = false

    private var comparisonImage: Data? { proposal.originalPhoto ?? proposal.previousImage }
    private var caption: String {
        guard showingOriginal else { return proposal.caption }
        return proposal.kind == .enhanced ? "Your original photo" : "Current recipe cover"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if comparisonImage != nil {
                        Picker("Photo comparison", selection: $showingOriginal) {
                            Text(proposal.kind == .enhanced ? "Original" : "Current").tag(true)
                            Text(proposal.kind == .enhanced ? "Generated" : "Proposed").tag(false)
                        }.pickerStyle(.segmented).accessibilityIdentifier("photoComparison")
                    }
                    RecipeImage(data: showingOriginal ? comparisonImage : proposal.image)
                        .aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 24))
                        // A portrait fill can extend above its clipped square and
                        // intercept the comparison picker. This image is display-only.
                        .allowsHitTesting(false)
                    Text(caption).font(.headline).accessibilityIdentifier("recipePhotoCaption")
                    if let source = proposal.source {
                        Link(destination: source.url) { Label(source.title, systemImage: "link") }
                        Text("The source credit is saved in Notes with this photo.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if keepOriginal != nil {
                        Text(showingOriginal ? "Keep Original discards the generated cover." :
                              (savesImmediately ? "Use Photo replaces the cover on the shared recipe." : "Use Photo updates your draft. Save the recipe to keep it."))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if proposal.kind == .enhanced {
                        Text("Check the dish against your original. Select Generated to use the new cover.").font(.footnote).foregroundStyle(.secondary)
                    } else if proposal.kind == .generated {
                        Text("AI-generated artwork illustrating the dish.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let blocker { Text(blocker).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("recipePhotoBlocker") }
                    if keepOriginal == nil {
                        Text("Use Photo updates your draft. Save the recipe to keep it.").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(20).frame(maxWidth: 680).frame(maxWidth: .infinity)
            }.background(SupperStyle.canvas)
                .navigationTitle("Photo Preview").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() }.accessibilityIdentifier("closePhotoPreview") }
                    ToolbarItem(placement: .confirmationAction) {
                        if showingOriginal, let keepOriginal {
                            Button("Keep Original", action: keepOriginal)
                                .accessibilityIdentifier("keepOriginalPhoto")
                        } else {
                            Button("Use Photo", action: apply).disabled(blocker != nil || showingOriginal).accessibilityIdentifier("applyRecipePhoto")
                        }
                    }
                }
        }
    }
}
