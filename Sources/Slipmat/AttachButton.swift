#if os(iOS)
import AVFoundation
#endif
#if !os(Android)
import PhotosUI
#endif
import SwiftUI

/// Gives the file of a photo that the user chose.
typealias PhotoLoader = @Sendable () async throws -> ChatMessage.Photo

/// Gives the MP3 file that the user chose.
typealias AudioLoader = @Sendable () async throws -> ChatMessage.Audio

/// Lets the user choose photos from the library, take one with the camera, or choose an MP3 file if there is an
/// `attachAudio`.
struct AttachButton: View {
    /// How many more photos fit in the draft.
    let limit: Int
    /// Shows the photo library.
    @Binding var isChoosing: Bool
    let attach: ([PhotoLoader]) -> Void
    var attachAudio: ((@escaping AudioLoader) -> Void)?
    #if !os(Android)
    @State private var chosen: [PhotosPickerItem] = []
    @State private var isChoosingAudio = false
    #endif
    #if os(iOS)
    @State private var isTaking = false
    @State private var isCameraRefused = false
    #endif

    var body: some View {
        button
            .accessibilityLabel(attachAudio == nil ? "Add a photo" : "Add a photo or an MP3 file")
            #if os(Android)
            .onChange(of: isChoosing) {
                guard isChoosing else { return }
                isChoosing = false
                AndroidPhotos.pick(limit: limit) { uris in
                    attach(uris.map { uri in { try await PhotoMaker.shared.photo(from: uri) } })
                }
            }
            #else
            .photosPicker(
                isPresented: $isChoosing, selection: $chosen, maxSelectionCount: limit, selectionBehavior: .ordered,
                matching: .images, preferredItemEncoding: .current)
            .onChange(of: chosen) {
                guard !chosen.isEmpty else { return }
                attach(chosen.map { item in
                    {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw Failure(errorDescription: "Could not open the photo.")
                        }
                        return try await PhotoMaker.shared.photo(from: data)
                    }
                })
                chosen = []
            }
            .fileImporter(isPresented: $isChoosingAudio, allowedContentTypes: [.mp3]) { result in
                if case .success(let url) = result { attachAudio? { try await AudioFiles.audio(from: url) } }
            }
            #endif
            #if os(iOS)
            .fullScreenCover(isPresented: $isTaking) {
                Camera { data in attach([{ try await PhotoMaker.shared.photo(from: data) }]) }
                    .ignoresSafeArea()
            }
            .alert("Slipmat cannot use the camera", isPresented: $isCameraRefused) {
                Button("Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow the camera in Settings to take photos.")
            }
            #endif
    }

    private var button: some View {
        AttachMenu(
            limit: limit, choosePhotos: { isChoosing = true }, takePhoto: takePhoto,
            chooseAudio: attachAudio == nil ? nil : { chooseAudio() })
            #if !os(Android)
            .equatable()
            #endif
    }

    private func chooseAudio() {
        #if os(Android)
        AndroidFiles.pickAudio { uri in attachAudio? { try await AudioFiles.audio(from: uri) } }
        #else
        isChoosingAudio = true
        #endif
    }

    private func takePhoto() {
        #if os(Android)
        AndroidPhotos.takePhoto { uri in attach([{ try await PhotoMaker.shared.photo(from: uri) }]) }
        #elseif os(iOS)
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { isTaking = true } else { isCameraRefused = true }
        }
        #endif
    }
}

/// Each new message makes the composer again. On iOS, an update of the open menu cancels the touch of the user, so only
/// `limit` counts as a change. The closures must not depend on anything else that changes.
struct AttachMenu: View, Equatable {
    let limit: Int
    let choosePhotos: () -> Void
    let takePhoto: () -> Void
    let chooseAudio: (() -> Void)?

    nonisolated static func == (a: AttachMenu, b: AttachMenu) -> Bool { a.limit == b.limit }

    var body: some View {
        Menu {
            Button(action: choosePhotos) {
                SymbolLabel("Photo library", symbol: "photo.on.rectangle")
            }
            .disabled(limit <= 0)
            if hasCamera {
                Button(action: takePhoto) {
                    SymbolLabel("Camera", symbol: "camera")
                }
                .disabled(limit <= 0)
            }
            if let chooseAudio {
                Button(action: chooseAudio) {
                    SymbolLabel("MP3 file", symbol: "music.note")
                }
            }
        } label: {
            Symbol("plus", size: 18)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .glassCircle()
        }
        .buttonStyle(.plain)
        #if os(Android)
        .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
        #endif
    }

    private var hasCamera: Bool {
        #if os(iOS)
        UIImagePickerController.isSourceTypeAvailable(.camera)
        #elseif os(Android)
        AndroidPhotos.hasCamera()
        #else
        false
        #endif
    }
}

#if os(iOS)
private struct Camera: UIViewControllerRepresentable {
    let onTake: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let camera: Camera

        init(_ camera: Camera) {
            self.camera = camera
        }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95) { camera.onTake(data) }
            camera.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            camera.dismiss()
        }
    }
}
#endif

#if SKIP
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.unit.dp

/// Gives a menu the round corners and the color of the other panels.
struct MenuStyleModifier: ContentModifier {
    let hex: Int

    func modify(view: any View) -> any View {
        let color = androidx.compose.ui.graphics.Color(red: (hex >> 16) & 0xFF, green: (hex >> 8) & 0xFF, blue: hex & 0xFF)
        return ComposeView { context in
            MaterialTheme(
                colorScheme: MaterialTheme.colorScheme.copy(surfaceContainer: color),
                shapes: MaterialTheme.shapes.copy(extraSmall: RoundedCornerShape(18.dp))
            ) {
                view.Compose(context: context)
            }
        }
    }
}
#endif
