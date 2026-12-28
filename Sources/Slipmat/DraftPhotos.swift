import SwiftUI

/// The photos that go with the next message or report.
struct DraftPhotos: View {
    let photos: [DraftPhoto]
    let openPhoto: (URL) -> Void
    let remove: (DraftPhoto.ID) -> Void
    private static let height: CGFloat = 108

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(photos) { draft in
                        tile(draft)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                            .id(draft.id)
                    }
                }
                .padding(6)
            }
            #if !os(Android)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            #endif
            .onChange(of: photos.count) { old, new in
                guard new > old, let last = photos.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: .trailing) }
            }
        }
        .frame(height: Self.height + 12)
    }

    private func tile(_ draft: DraftPhoto) -> some View {
        ZStack {
            if let url = draft.photo?.source {
                Button {
                    openPhoto(url)
                } label: {
                    // The same size as in the message, which then has the photo at once.
                    RemotePhoto(url: url, maxPixels: 1000)
                        .frame(width: width(of: draft), height: Self.height)
                        .clipped()
                        #if !os(Android)
                        // For the reason, see "a button does nothing" in `learnings.md`.
                        .contentShape(Rectangle())
                        #endif
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo")
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: width(of: draft), height: Self.height)
        .background(Theme.photoPlaceholder)
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .overlay(alignment: .topTrailing) { removeButton(draft) }
    }

    private func width(of draft: DraftPhoto) -> CGFloat {
        guard let photo = draft.photo, let width = photo.width, let height = photo.height, height > 0 else {
            return Self.height
        }
        // A very narrow or wide photo is cropped.
        return min(max(Self.height * CGFloat(width) / CGFloat(height), 72), 190)
    }

    private func removeButton(_ draft: DraftPhoto) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { remove(draft.id) }
        } label: {
            Symbol("xmark", size: 10)
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.black.opacity(0.6))
                .clipShape(Circle())
                .padding(5)
                // The area to tap is larger than the circle.
                .padding(.leading, 8)
                .padding(.bottom, 8)
                #if !os(Android)
                .contentShape(Rectangle())
                #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove the photo")
    }
}
