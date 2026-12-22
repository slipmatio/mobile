import SwiftUI

/// The commands to choose from while the user types one. After the name, it shows what the command still needs.
struct CommandList: View {
    @Environment(ChatSession.self) private var chats
    let chat: Chat
    @Binding var caret: Int?

    var body: some View {
        CompletionList(
            label: "Commands", items: caret.map { chats.commandMatches(in: chat, caret: $0) } ?? [], rowHeight: 54,
            lineInset: 14
        ) { command in
            chat.draft = command.draft
            caret = command.draft.utf16.count
        } row: { command in
            CommandLabel(command: command)
        }
    }
}

struct CommandLabel: View {
    let command: Command

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("/\(command.rawValue)")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                if !command.parameters.isEmpty {
                    Text(command.parameters.joined(separator: " "))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.link)
                }
            }
            Text(command.summary)
                .font(.system(size: 14))
                .foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All commands, with what they need and what they do.
struct CommandHelp: View {
    @Environment(\.dismiss) private var dismiss
    let commands: [Command]
    let choose: (Command) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach([false, true], id: \.self) { isForAdmins in
                    let group = commands.filter { $0.isForAdmins == isForAdmins }
                    if !group.isEmpty { section(group, title: isForAdmins ? "For admins" : "For everyone") }
                }
            }
            .listStyle(.insetGrouped)
            #if os(Android)
            .listSectionCornerRadius(20)
            #endif
            .scrollContentBackground(.hidden)
            .themedScreen()
            .navigationTitle("Commands")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        #if os(Android)
        // Skip draws it above the sheet, over the bar of the chat.
        .presentationDragIndicator(.hidden)
        #endif
    }

    private func section(_ commands: [Command], title: String) -> some View {
        Section {
            ForEach(commands) { command in
                Button {
                    choose(command)
                    dismiss()
                } label: {
                    CommandLabel(command: command)
                        #if !os(Android)
                        .contentShape(Rectangle())
                        #endif
                }
                .infoCard()
            }
        } header: {
            InfoTitle(title)
        }
    }
}
