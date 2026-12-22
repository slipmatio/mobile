import SwiftUI

struct ContentView: View {
    @State private var session = Session()

    var body: some View {
        ZStack {
            if case .signedIn(let api) = session.state {
                NavigationStack {
                    ChatView(room: ChatRoom(api: api))
                }
            } else {
                LoginView()
            }
        }
        .environment(session)
        .task { await session.restore() }
    }
}
