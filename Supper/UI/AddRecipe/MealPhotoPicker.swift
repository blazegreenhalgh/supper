import AVFoundation
import PhotosUI
import SwiftUI

struct MealPhotoPicker: View {
    @Binding var imageData: Data?
    @Binding var loading: Bool
    @Binding var work: Task<Void, Never>?
    @Binding var error: String?
    var compact = false
    let morePhotos: () -> Void
    @State private var selection: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var denied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if let imageData, !compact {
                RecipeImage(data: imageData)
                    .frame(height: 220)
                    .listRowInsets(EdgeInsets())
            }
            if imageData == nil, UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera", action: takePhoto)
            }
            // Section forwards presentation modifiers to every row. Keep one
            // presenter for both initial selection and replacing a photo.
            photoSource
                .photosPicker(isPresented: $showLibrary, selection: $selection, matching: .images)
                .onChange(of: selection) { _, item in
                    guard let item else { return }
                    selection = nil
                    load { try await item.loadTransferable(type: Data.self) }
                }
                .fullScreenCover(isPresented: $showCamera) {
                    MealCamera { image in
                        showCamera = false
                        if let image { load { image.jpegData(compressionQuality: 0.95) } }
                    }.ignoresSafeArea()
                }
                .alert("Allow camera access", isPresented: $denied) {
                    Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Allow Supper to use the camera in Settings, or choose a photo from your library.") }
            #if DEBUG
            if imageData == nil && EditorialPhotoFixture.enabled {
                Button("Use sample photo") {
                    load { UIImage(named: "DiscoveryFood")?.jpegData(compressionQuality: 0.9) }
                }.accessibilityIdentifier("sampleMealPhoto")
            }
            #endif
            if loading { ProgressView("Preparing photo…") }
        }
        .disabled(loading)
    }

    @ViewBuilder private var photoSource: some View {
        if let imageData {
            HStack(spacing: 16) {
                if compact {
                    RecipeImage(data: imageData)
                        .frame(width: 64, height: 64)
                        .clipShape(.rect(cornerRadius: 12))
                }
                changePhoto
            }
        } else {
            Button("Choose Photo", systemImage: "photo.on.rectangle") { showLibrary = true }
                .accessibilityIdentifier("chooseMealPhoto")
        }
    }

    private var changePhoto: some View {
        Menu("Change Photo", systemImage: "photo") {
            sources
            Button("Remove Photo", systemImage: "trash", role: .destructive) { imageData = nil }
        }
    }

    @ViewBuilder private var sources: some View {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button("Take Photo", systemImage: "camera", action: takePhoto)
        }
        Button("Choose Photo", systemImage: "photo.on.rectangle") { showLibrary = true }
        Button("More Photo Options", systemImage: "sparkles", action: morePhotos)
    }

    private func takePhoto() {
        work?.cancel()
        work = Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            guard !Task.isCancelled else { return }
            if allowed { showCamera = true } else { denied = true }
        }
    }

    private func load(_ read: @escaping @Sendable () async throws -> Data?) {
        work?.cancel()
        loading = true
        work = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                guard let data = try await read() else { throw SupperError.invalid("This photo couldn’t be loaded. Choose another photo.") }
                try Task.checkCancellation()
                let prepared = try await RecipePhotoImage.prepare(data)
                try Task.checkCancellation()
                imageData = prepared
            } catch {
                if !Task.isCancelled { self.error = (error as? SupperError)?.localizedDescription ?? "Couldn’t open that photo. Try choosing it again." }
            }
        }
    }
}

private struct MealCamera: UIViewControllerRepresentable {
    let complete: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let complete: (UIImage?) -> Void
        init(complete: @escaping (UIImage?) -> Void) { self.complete = complete }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            complete(info[.originalImage] as? UIImage)
        }
    }
}
