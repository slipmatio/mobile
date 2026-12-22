import SwiftUI

struct ContentView: View {
    @State private var session = Session()

    var body: some View {
        ZStack {
            if case .signedIn(let api, let account) = session.state {
                MainView(api: api, chats: ChatSession(api: api, account: account, store: session.store))
            } else {
                LoginView()
            }
        }
        .environment(session)
        .task { await session.restore() }
    }
}
