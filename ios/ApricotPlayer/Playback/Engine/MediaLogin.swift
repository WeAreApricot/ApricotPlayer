import AVFoundation
import ObjectiveC

/// Gives the login of a private podcast to its own server when the system player is asked for it.
/// Every request is asked separately, so a redirect or a part on another server never gets it.
final class MediaLogin: NSObject, AVAssetResourceLoaderDelegate, Sendable {
    nonisolated(unsafe) private static var key: UInt8 = 0
    private let login: PodcastLogin
    private let origin: URL

    init(_ login: PodcastLogin, for origin: URL) {
        self.login = login
        self.origin = origin
    }

    /// The loader does not keep its delegate, so the asset does.
    func attach(to asset: AVURLAsset) {
        asset.resourceLoader.setDelegate(self, queue: .global(qos: .userInitiated))
        objc_setAssociatedObject(asset, &Self.key, self, .OBJC_ASSOCIATION_RETAIN)
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader, shouldWaitForResponseTo challenge: URLAuthenticationChallenge
    ) -> Bool {
        guard let credential = login.credential(for: challenge.protectionSpace, origin: origin, failures: challenge.previousFailureCount) else {
            return false
        }
        challenge.sender?.use(credential, for: challenge)
        return true
    }
}

extension PodcastLogin {
    /// Without a proposal nothing else was tried.
    func matches(_ proposed: URLCredential?) -> Bool {
        guard let proposed else { return true }
        return proposed.user == user && proposed.password == password
    }

    /// Nil for another server, a connection without HTTPS, and a login that was already refused.
    func credential(
        for space: URLProtectionSpace, origin: URL, failures: Int, persistence: URLCredential.Persistence = .none
    ) -> URLCredential? {
        guard failures == 0, origin.isSecure, !space.isProxy(), space.protocol == NSURLProtectionSpaceHTTPS,
              space.authenticationMethod == NSURLAuthenticationMethodHTTPBasic,
              space.host.lowercased() == origin.host()?.lowercased(), space.port == origin.port ?? 443 else { return nil }
        return URLCredential(user: user, password: password, persistence: persistence)
    }
}
