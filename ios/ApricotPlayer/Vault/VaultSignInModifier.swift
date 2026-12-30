import SwiftUI

/// Presents the sign-in sheet on the visible AudioVault screen, so focus returns to the control that asked for it.
struct VaultSignInModifier: ViewModifier {
    @Bindable var model: VaultModel

    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .sheet(isPresented: $model[isSigningInWhen: isVisible], onDismiss: model.signInDismissed) {
                VaultSignInView(model: model)
            }
    }
}

extension VaultModel {
    /// Lets only the visible screen present the sheet.
    subscript(isSigningInWhen isVisible: Bool) -> Bool {
        get { isVisible && isSigningIn }
        set { if isVisible { isSigningIn = newValue } }
    }
}

extension View {
    func vaultSignIn(_ model: VaultModel) -> some View {
        modifier(VaultSignInModifier(model: model))
    }
}
