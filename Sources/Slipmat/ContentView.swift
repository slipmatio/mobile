import SwiftUI

struct ContentView: View {
    @State private var session = Session()

    var body: some View {
        ZStack {
            if case .signedIn(let api, let account) = session.state {
                MainView(chats: ChatSession(api: api, account: account))
            } else {
                LoginView()
            }
        }
        .environment(session)
        .task { await session.restore() }
    }
}
