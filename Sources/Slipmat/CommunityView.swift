import SwiftUI

struct CommunityView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Notice(
                "Coming soon", "The Slipmat Community is on its way to the app. Until then, meet everyone on the website.",
                symbol: "person.2.fill"
            ) {
                Button {
                    openURL(Self.page)
                } label: {
                    Text("Open on the website")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .eventButton(isWide: false, color: Theme.accent, minHeight: 44)
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
            }
            .multilineTextAlignment(.center)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .miniPlayerInset()
            .themedScreen()
            .navigationTitle("Community")
            .logoInBar()
        }
    }

    /// The page itself does not exist for a browser that is not signed in. The sign-in page goes on to it at once in one
    /// that is.
    private static let page = API.site.appending(path: "login/")
        .appending(queryItems: [URLQueryItem(name: "next", value: "/community/")])
}
