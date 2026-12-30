import AuthenticationServices
import SwiftUI

/// Opens Google's page in the system's sign-in sheet. The app never sees the
/// Google password.
struct DriveSignInButton: View {
    @Environment(DriveSyncModel.self) private var model
    @Environment(\.webAuthenticationSession) private var session
    let title: LocalizedStringResource

    var body: some View {
        Button(action: signIn) { Label { Text(title) } icon: { Image(systemName: "person.badge.key") } }
            .disabled(model.isWorking)
    }

    private func signIn() {
        guard let authorization = model.authorization(), let url = authorization.url else { return }
        Task {
            do {
                let callback = try await session.authenticate(
                    using: url, callback: .customScheme(authorization.configuration.scheme),
                    additionalHeaderFields: [:]
                )
                await model.signedIn(authorization, callback: callback)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // The user closed the page. The system returns focus to the button.
            } catch {
                model.signInFailed(error)
            }
        }
    }
}
