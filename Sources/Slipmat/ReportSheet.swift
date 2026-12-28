import SwiftUI

/// Sends a bug report or feedback.
struct ReportSheet: View {
    @Environment(ChatSession.self) private var chats
    @Environment(\.dismiss) private var dismiss
    @State private var report: Report
    @State private var sending: Task<Void, Never>?
    @State private var problem: String?
    @State private var isChoosingPhotos = false
    @State private var photo: PhotoItem?
    @FocusState private var isWriting: Bool
    private let onSent: () -> Void

    static let sentText = "Thank you! We answer in your inbox on the website."

    init(report: Report, onSent: @escaping () -> Void) {
        _report = State(initialValue: report)
        self.onSent = onSent
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                form
            }
            .scrollDismissesKeyboard(.interactively)
            .themedScreen()
            .navigationTitle(report.kind == .bug ? "Report a bug" : "Send feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton() }
                ToolbarItem(placement: .confirmationAction) {
                    ZStack {
                        if sending != nil {
                            ProgressView()
                        } else {
                            Button("Send", action: send).disabled(!canSend)
                        }
                    }
                }
            }
        }
        #if os(Android)
        // Skip draws the handle above the sheet.
        .presentationDragIndicator(.hidden)
        #endif
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(!report.text.isEmpty || !report.photos.isEmpty)
        .fullScreenCover(item: $photo) { PhotoViewer(url: $0.url) }
        .task { isWriting = true }
        .onDisappear { sending?.cancel() }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            field
            HStack(spacing: 8) {
                AttachButton(
                    limit: Report.maxPhotos - report.photos.count, isChoosing: $isChoosingPhotos, attach: attach)
                if report.photos.isEmpty {
                    Text(report.kind == .bug ? "Add screenshots" : "Add photos")
                        .foregroundStyle(Theme.muted)
                } else {
                    DraftPhotos(photos: report.photos, openPhoto: { photo = PhotoItem(url: $0) }) { id in
                        report.photos.removeAll { $0.id == id }
                    }
                }
            }
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
            }
            Text("We also get your app version, phone model, system, language and time zone\(report.chatSlug == nil ? "" : ", and the link to this chat").")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .disabled(sending != nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private var field: some View {
        TextField(
            "", text: $report.text,
            prompt: Text(report.kind == .bug ? "What did you do, and what went wrong?" : "What do you like, and what can we do better?")
                .foregroundStyle(Theme.muted),
            axis: .vertical
        )
        .foregroundStyle(.white)
        .focused($isWriting)
        .textFieldStyle(.plain)
        #if !os(Android)
        // Android has its own space inside a field.
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        #endif
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture { isWriting = true }
    }

    private var canSend: Bool { !report.title.isEmpty && report.photos.allSatisfy { $0.photo != nil } }

    private func attach(_ loaders: [PhotoLoader]) {
        problem = nil
        for load in loaders {
            let draft = DraftPhoto()
            report.photos.append(draft)
            Task {
                do {
                    let photo = try await load()
                    guard photo.file?.hasSuffix(".gif") != true else {
                        throw Failure(errorDescription: "You cannot add a GIF here.")
                    }
                    guard let index = report.photos.firstIndex(where: { $0.id == draft.id }) else { return }
                    report.photos[index].photo = photo
                } catch {
                    Log.error("Could not add a photo: \(error)")
                    report.photos.removeAll { $0.id == draft.id }
                    problem = (error as? Failure)?.errorDescription ?? "Could not open the photo."
                }
            }
        }
    }

    private func send() {
        problem = nil
        sending = Task {
            defer { sending = nil }
            do {
                try await chats.submit(report)
                onSent()
                dismiss()
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }
}
