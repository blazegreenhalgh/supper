import Foundation
import Testing
@testable import SupperCore

struct RecipePhotoTests {
    private let page = URL(string: "https://recipes.example/food/naan")!

    @Test func recipeNotesHideOnlyStandaloneGeneratedPhotoCredits() throws {
        let reference = Data([1])
        let photo = RecipePhotoProposal(image: Data([2]), previousImage: reference, originalPhoto: reference, kind: .enhanced)
        let credit = try photo.applying(to: RecipeDraft(imageData: reference)).notes
        #expect(!credit.isEmpty)
        #expect(RecipePhotoProposal.cookingNotes(credit).isEmpty)
        let note = "Serve warm.\n\nCover photo: some photographer"
        #expect(RecipePhotoProposal.cookingNotes(note + "\n\n" + credit) == note)
        #expect(RecipePhotoProposal.cookingNotes(credit + " My own note.") == credit + " My own note.")
    }

    @MainActor @Test func editorialPhotoFollowsOnlyItsSavedSourceAndHousehold() async throws {
        let jobs = EditorialPhotos()
        let job = EditorialPhoto()
        let source = Data([1])
        let household = UUID()
        var recipe = Recipe(title: "Noodles", imageData: source)
        let response = RecipePhotoProposal(image: Data([2]), previousImage: source, originalPhoto: source, kind: .enhanced)
        job.start(source: source) { _ in response }
        job.start(source: source) { _ in Issue.record("A double tap started another upload"); return response }
        #expect(jobs.current(for: recipe, in: household) == nil)
        jobs.retain(job, for: recipe, in: household)
        await job.waitForCompletion()
        recipe.notes = "Add lime"
        jobs.reconcile([recipe], in: household)
        #expect(jobs.current(for: recipe, in: household) === job)
        #expect(jobs.current(for: recipe, in: UUID()) == nil)
        guard case .ready(let photo) = job.phase else {
            Issue.record("A matching result should be available for review")
            return
        }
        #expect(recipe.imageData == source)
        let approved = try photo.applying(to: RecipeDraft(recipe: recipe))
        #expect(approved.imageData == response.image)
        #expect(approved.notes.contains("Add lime"))
        recipe.imageData = Data([3])
        jobs.reconcile([recipe], in: household)
        #expect(job.source == nil)
        #expect(jobs.current(for: recipe, in: household) == nil)
    }

    @MainActor @Test func editorialPhotoRejectsOldResultsAndSupportsManualRetry() async {
        let job = EditorialPhoto()
        let old = Data([1])
        let new = Data([2])
        job.start(source: old) { data in
            RecipePhotoProposal(image: Data([3]), previousImage: data, originalPhoto: data, kind: .enhanced)
        }
        job.reset()
        job.start(source: new) { _ in
            RecipePhotoProposal(image: Data([3]), previousImage: old, originalPhoto: old, kind: .enhanced)
        }
        await job.waitForCompletion()
        guard case .failed = job.phase else { Issue.record("Mismatched source was accepted"); return }
        #expect(job.source == new)
        job.start(source: new) { data in
            RecipePhotoProposal(image: Data([4]), previousImage: data, originalPhoto: data, kind: .enhanced)
        }
        await job.waitForCompletion()
        guard case .ready(let photo) = job.phase else { Issue.record("Retry failed"); return }
        #expect(photo.image == Data([4]))
    }

    @MainActor @Test func changingHouseholdDropsUnapprovedPhotos() async {
        let jobs = EditorialPhotos()
        let job = EditorialPhoto()
        let source = Data([1])
        let recipe = Recipe(title: "Pasta", imageData: source)
        let household = UUID()
        job.start(source: source) { _ in throw SupperError.invalid("Offline") }
        jobs.retain(job, for: recipe, in: household)
        await job.waitForCompletion()
        guard case .failed(let message) = job.phase else { Issue.record("Expected a visible failure"); return }
        #expect(message.contains("Offline"))
        jobs.reconcile([recipe], in: UUID())
        #expect(job.source == nil)
        #expect(jobs.current(for: recipe, in: household) == nil)
    }

    @Test func editingNamePreservesNewHouseholdIngredientsNotesAndMemberships() throws {
        let first = UUID(), second = UUID(), local = UUID()
        let base = Recipe(title: "Rice", collectionIDs: [first])
        var draft = RecipeDraft(recipe: base)
        draft.title = "Chicken rice"
        draft.collectionIDs = [local]
        var latest = base
        latest.collectionIDs.formUnion([second, RecipeCollection.exploreID])
        latest.notes = "Toast the rice"
        latest.imageData = Data([4])
        latest.ingredients = [Ingredient(name: "Chicken")]
        let merged = try draft.merging(changesFrom: base, into: latest)
        #expect(merged.title == "Chicken rice")
        #expect(merged.collectionIDs == [second, local, RecipeCollection.exploreID])
        #expect(merged.notes == latest.notes)
        #expect(merged.ingredients == latest.ingredients)
        #expect(merged.imageData == latest.imageData)
        #expect(merged.createdAt == latest.createdAt)
    }

    @Test func simultaneousCoverReplacementsRequireReview() throws {
        let base = Recipe(title: "Rice", imageData: Data([1]))
        var draft = RecipeDraft(recipe: base)
        draft.imageData = Data([2])
        var latest = base
        latest.imageData = Data([3])
        #expect(throws: SupperError.self) { try draft.merging(changesFrom: base, into: latest) }
        latest.imageData = draft.imageData
        #expect(try draft.merging(changesFrom: base, into: latest) == latest)
    }

    @Test func photoMetadataUsesRealStructuredAndSocialImages() {
        let html = #"""
        <script type="application/ld+json">{"@type":"Recipe","name":"Naan","image":"https://cdn.example/naan.jpg"}</script>
        <meta content='/photos/naan.jpg?w=800&amp;h=800' property='og:image'>
        <meta name="twitter:image" content="https://cdn.example/naan.jpg">
        <meta property="og:image:secure_url" content="//cdn.example/second.jpg">
        """#
        #expect(RecipePhotoMetadata.imageURLs(html: html, pageURL: page).map(\.absoluteString) == [
            "https://cdn.example/naan.jpg", "https://recipes.example/photos/naan.jpg?w=800&h=800", "https://cdn.example/second.jpg"
        ])
    }

    @Test func rejectsPrivateInsecureAndInventedPhotoLinks() {
        let html = #"""
        Text claiming a photo lives at https://invented.example/photo.jpg
        <img src="https://ads.example/banner.jpg">
        <meta property="og:image" content="http://cdn.example/insecure.jpg">
        <meta property="og:image" content="https://127.0.0.1/private.jpg">
        <meta property="og:image" content="https://localhost/private.jpg">
        <meta property="og:image" content="https://cdn.example:8000/other.jpg">
        <meta property="og:image" content="data:image/jpeg;base64,abc">
        <meta property="og:title" content="Naan &amp; pizza">
        """#
        #expect(RecipePhotoMetadata.imageURLs(html: html, pageURL: page).isEmpty)
        #expect(RecipePhotoMetadata.title(html: html, pageURL: page) == "Naan & pizza")
    }

    @Test func applyingOnlinePhotoPreservesNewRecipeEditsAndCreditsSource() throws {
        var draft = RecipeDraft(title: "Naan pizza", ingredients: [Ingredient(name: "Cheese")])
        let photo = RecipePhotoProposal(image: Data([1, 2]), previousImage: nil, kind: .online,
            source: RecipeAssistantSource(title: "Publisher", url: page), imageURL: URL(string: "https://cdn.example/naan.jpg")!)
        draft.ingredients.append(Ingredient(name: "Fresh basil")); draft.notes = "My new note"
        draft.sourceURL = URL(string: "https://recipes.example/pizza")
        let changed = try photo.applying(to: draft)
        #expect(changed.ingredients == draft.ingredients)
        #expect(changed.sourceURL == draft.sourceURL)
        #expect(changed.notes.hasPrefix("My new note\n\n"))
        #expect(changed.notes.contains(page.absoluteString))
        #expect(changed.notes.contains("https://cdn.example/naan.jpg"))
        #expect(changed.imageData == Data([1, 2]))
        #expect(try RecipeAssistantUndo(before: draft, after: changed).restoring(changed) == draft)
    }

    @Test func newerManualPhotoAndMissingProvenanceBlockApply() {
        var draft = RecipeDraft(title: "Naan")
        let generated = RecipePhotoProposal(image: Data([1]), previousImage: nil, kind: .generated)
        draft.imageData = Data([2])
        #expect(throws: (any Error).self) { try generated.applying(to: draft) }
        draft.imageData = nil
        let uncredited = RecipePhotoProposal(image: Data([1]), previousImage: nil, kind: .online)
        let noOriginal = RecipePhotoProposal(image: Data([1]), previousImage: nil, kind: .enhanced)
        #expect(throws: (any Error).self) { try uncredited.applying(to: draft) }
        #expect(throws: (any Error).self) { try noOriginal.applying(to: draft) }
        let fromReference = RecipePhotoProposal(image: Data([1]), previousImage: nil, originalPhoto: Data([3]), kind: .enhanced)
        #expect((try? fromReference.applying(to: draft).notes.contains("generated with AI using a supplied food photo as reference")) == true)
        #expect((try? fromReference.applying(to: draft).imageData) == Data([1]))
    }
}
