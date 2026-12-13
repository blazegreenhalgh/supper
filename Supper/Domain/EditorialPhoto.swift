import Foundation
import Observation

/// A request belongs to the photo that started it. A late response must never
/// replace another image, even if the original request ignored cancellation.
@MainActor @Observable final class EditorialPhoto {
    enum Phase {
        case idle
        case creating(Date)
        case ready(RecipePhotoProposal)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var source: Data?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var requestID: UUID?

    var label: String? {
        switch phase {
        case .idle: nil
        case .creating: "Creating photo…"
        case .ready: "Review photo"
        case .failed: "Photo needs attention"
        }
    }

    func start(source: Data, generate: @escaping @Sendable (Data) async throws -> RecipePhotoProposal) {
        guard task == nil else { return }
        let id = UUID()
        self.source = source
        requestID = id
        phase = .creating(Date())
        task = Task { [weak self] in
            defer { if self?.requestID == id { self?.task = nil } }
            do {
                let proposal = try await generate(source)
                guard !Task.isCancelled, self?.requestID == id else { return }
                guard proposal.previousImage == source, proposal.kind == .enhanced else {
                    throw SupperError.invalid("The photo changed. Choose the photo you want to use and try again.")
                }
                self?.phase = .ready(proposal)
            } catch {
                guard !Task.isCancelled, self?.requestID == id else { return }
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    func waitForCompletion() async { await task?.value }

    func reset() {
        requestID = nil
        task?.cancel()
        task = nil
        source = nil
        phase = .idle
    }

    deinit { task?.cancel() }
}

/// In-flight and unaccepted covers stay local to this session. Only Save can
/// transfer an editor's request to a saved recipe in the same household.
@MainActor @Observable final class EditorialPhotos {
    private var saved: [UUID: EditorialPhoto] = [:]
    private var householdID: UUID?

    func current(for recipe: Recipe, in household: UUID?) -> EditorialPhoto? {
        guard let household, household == householdID,
              let job = saved[recipe.id], job.source == recipe.imageData else { return nil }
        return job
    }

    func retain(_ job: EditorialPhoto, for recipe: Recipe, in household: UUID) {
        if household != householdID { reset() }
        householdID = household
        guard job.source != nil, job.source == recipe.imageData else { job.reset(); return }
        if saved[recipe.id] !== job { remove(recipe.id) }
        saved[recipe.id] = job
    }

    func reconcile(_ recipes: [Recipe], in household: UUID?) {
        guard householdID == household else { reset(); return }
        guard !saved.isEmpty else { return }
        for (id, job) in saved {
            guard let source = job.source, recipes.contains(where: { $0.id == id && $0.imageData == source }) else {
                remove(id)
                continue
            }
        }
    }

    func remove(_ id: UUID) { saved.removeValue(forKey: id)?.reset() }

    func reset() {
        for job in saved.values { job.reset() }
        saved.removeAll()
        householdID = nil
    }
}
