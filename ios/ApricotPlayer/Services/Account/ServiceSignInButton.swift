import AuthenticationServices
import SwiftUI

/// Opens the service's page in the system's sign-in sheet. The app never sees the password.
struct ServiceSignInButton: View {
    @Environment(\.webAuthenticationSession) private var session
    @State private var isWorking = false
    @State private var message: String?
    let account: ServiceAccount

    var body: some View {
        Button("Prijava v \(account.provider.service.name)", systemImage: "person.badge.key", action: signIn)
            .disabled(isWorking)
            .errorAlert($message)
    }

    private func signIn() {
        let authorization = ServiceAuthorization(provider: account.provider)
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let callback = try await session.authenticate(
                    using: authorization.url, callback: .customScheme(account.provider.scheme), additionalHeaderFields: [:]
                )
                try await account.signIn(authorization, callback: callback)
                Announcer.post(String(localized: "Povezano"), isUrgent: true)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // The user closed the page. The system returns focus to the button.
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
