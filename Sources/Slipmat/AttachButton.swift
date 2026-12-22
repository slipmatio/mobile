#if os(iOS)
import AVFoundation
#endif
#if !os(Android)
import PhotosUI
#endif
import SwiftUI

/// Gives the file of a photo that the user chose.
typealias PhotoLoader = @Sendable () async throws -> ChatMessage.Photo

/// Lets the user choose photos from the library, or take one with the camera.
struct AttachButton: View {
    /// How many more photos fit in the draft.
    let limit: Int
    /// Shows the photo library.
    @Binding var isChoosing: Bool
    let attach: ([PhotoLoader]) -> Void
    #if !os(Android)
    @State private var chosen: [PhotosPickerItem] = []
    #endif
    #if os(iOS)
    @State private var isTaking = false
    @State private var isCameraRefused = false
    #endif

    var body: some View {
        button
            .disabled(limit <= 0)
            .accessibilityLabel("Add a photo")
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

    @ViewBuilder private var button: some View {
        if hasCamera {
            Menu {
                Button {
                    isChoosing = true
                } label: {
                    SymbolLabel("Photo library", symbol: "photo.on.rectangle")
                }
                Button {
                    takePhoto()
                } label: {
                    SymbolLabel("Camera", symbol: "camera")
                }
            } label: {
                label
            }
            .buttonStyle(.plain)
            #if os(Android)
            .composeModifier { MenuStyleModifier(hex: Theme.panelHex) }
            #endif
        } else {
            Button {
                isChoosing = true
            } label: {
                label
            }
            .buttonStyle(.plain)
        }
    }

    private var label: some View {
        Symbol("plus", size: 18)
            .foregroundStyle(.white.opacity(limit > 0 ? 1 : 0.35))
            .frame(width: 42, height: 42)
            .glassCircle()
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
