import SwiftUI

/// The code or the document that a person shared.
struct PostView: View {
    @Environment(ChatSession.self) private var chats
    let message: ChatMessage
    @State private var problem: String?

    var body: some View {
        content
            .themedScreen()
            .navigationTitle(message.post?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let post { CopyButton(text: post.code.isEmpty ? post.source : post.code, color: .white) }
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
    }

    private var post: Post? { chats.posts[message.id] }

    @ViewBuilder private var content: some View {
        if let post {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    author
                    if post.code.isEmpty {
                        PostBlocks(blocks: PostBlock.blocks(of: post.html))
                    } else {
                        CodePanel(code: post.code, lang: post.lang)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if !os(Android)
            .textSelection(.enabled)
            #endif
        } else {
            VStack(spacing: 12) {
                if let problem {
                    Text(problem)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        Task { await load() }
                    }
                    .foregroundStyle(Theme.accent)
                } else {
                    ProgressView()
                }
            }
            .foregroundStyle(Theme.muted)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var author: some View {
        HStack(spacing: 10) {
            Avatar(
                photoURL: chats.profiles[message.pid]?.photo, initials: Avatar.initials(of: message.nick),
                colorKey: message.pid, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(message.nick)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(message.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func load() async {
        problem = nil
        do {
            _ = try await chats.post(of: message)
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}

struct PostBlocks: View {
    let blocks: [PostBlock]
    var spacing: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(blocks.indices, id: \.self) { PostBlockView(block: blocks[$0]) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PostBlockView: View {
    let block: PostBlock

    var body: some View {
        switch block {
        case .heading(let level, let runs):
            let size: CGFloat = [27, 22, 19][min(level, 3) - 1]
            Text(Self.attributed(runs, size: size, weight: .bold))
                .padding(.top, level == 1 ? 0 : 8)
        case .paragraph(let runs):
            Text(Self.attributed(runs))
                .lineSpacing(3)
        case .quote(let blocks):
            HStack(spacing: 12) {
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 3)
                PostBlocks(blocks: blocks)
                    .opacity(0.8)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .list(let start, let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 8) {
                        Text(start.map { "\($0 + index)." } ?? "•")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.link)
                            .frame(minWidth: 18, alignment: start == nil ? .center : .trailing)
                        PostBlocks(blocks: items[index], spacing: 8)
                    }
                }
            }
        case .code(let code, let lang):
            CodePanel(code: code, lang: lang ?? "")
        case .table(let rows):
            table(rows)
        case .line:
            Theme.line
                .frame(height: 1)
        }
    }

    /// The columns share the width of the screen, so that the reader never scrolls sideways.
    private func table(_ rows: [[[TextRun]]]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(rows[row].indices, id: \.self) { column in
                        Text(Self.attributed(rows[row][column], size: 15, weight: row == 0 ? .semibold : .regular))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(row == 0 ? Color.white.opacity(0.07) : .clear)
                if row < rows.count - 1 { Theme.line.frame(height: 1) }
            }
        }
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private static func attributed(
        _ runs: [TextRun], size: CGFloat = 17, weight: Font.Weight = .regular
    ) -> AttributedString {
        runs.reduce(into: AttributedString()) { result, run in
            var part = AttributedString(run.text)
            var font = Font.system(
                size: run.isCode ? size - 2 : size, weight: run.isBold ? .bold : weight,
                design: run.isCode ? .monospaced : .default)
            if run.isItalic { font = font.italic() }
            part.font = font
            part.foregroundColor = run.isCode ? Color(hex: 0xA5D6FF) : .white
            if run.isStruck {
                part.strikethroughStyle = .single
                part.foregroundColor = Theme.muted
            }
            if let url = run.url {
                part.link = url
                part.foregroundColor = Theme.link
            }
            result += part
        }
    }
}

/// Code that scrolls sideways.
struct CodePanel: View {
    let code: String
    let lang: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            CodeLines(code: code, lang: lang)
                .padding(14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// Each line has the same height, so that the height is known before the code is.
struct CodeLines: View {
    let code: String
    let lang: String
    var limit = Int.max

    private static let lineHeight: CGFloat = 19

    static func height(_ lines: Int) -> CGFloat { CGFloat(lines) * lineHeight }

    var body: some View {
        let lines = CodeColors.lines(of: code, lang: lang).prefix(limit)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index])
                    .font(.system(size: 13, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: Self.lineHeight)
            }
        }
    }
}
