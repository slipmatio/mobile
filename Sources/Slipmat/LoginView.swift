import SwiftUI

struct LoginView: View {
    @Environment(Session.self) private var session
    @Environment(\.openURL) private var openURL

    private let red = Color(red: 0.886, green: 0.114, blue: 0.141)

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image("SlipmatLogo", bundle: .module)
                .resizable()
                .scaledToFit()
                .frame(width: 144, height: 144)
                .accessibilityHidden(true)
            Text("Slipmat Mobile")
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
            Spacer()
            if let errorMessage = session.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(red.opacity(0.25))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            controls
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.035, green: 0.051, blue: 0.071).ignoresSafeArea())
    }

    @ViewBuilder private var controls: some View {
        switch session.state {
        case .restoring, .signedIn:
            progress("Checking your session…")
        case .restoreFailed:
            mainButton("Try again") {
                Task { await session.restore() }
            }
        case .signedOut:
            mainButton("Sign in with Slipmat") {
                session.signIn { url, completion in openURL(url, completion: completion) }
            }
        case .connecting:
            progress("Connecting to Slipmat…")
            cancelButton
        case .waitingForBrowser:
            progress("Continue in your browser to sign in.")
            cancelButton
        case .signingOut:
            progress("Signing out…")
        }
    }

    private var cancelButton: some View {
        Button("Cancel") { session.cancelSignIn() }
            .foregroundStyle(.white)
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(text)
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 52)
    }

    private func mainButton(_ title: String, action: @escaping @MainActor @Sendable () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(red)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
