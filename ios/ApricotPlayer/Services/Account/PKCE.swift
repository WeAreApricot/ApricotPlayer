import CryptoKit
import Foundation

/// The random values of a sign-in without a client secret.
enum PKCE {
    static func random(_ count: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return encode(Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    static func challenge(of verifier: String) -> String {
        encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
