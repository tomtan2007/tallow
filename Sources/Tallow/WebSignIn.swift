import AppKit
import AuthenticationServices
import Security
import TallowCore

/// Shows the Google sign-in page in the person's own browser, so Tallow never sees a password.
@MainActor final class WebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL) async throws -> URL? {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { done in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Account.callbackScheme) { @Sendable back, error in
                if let error, (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
                    done.resume(throwing: error)
                } else {
                    done.resume(returning: back)
                }
            }
            session.presentationContextProvider = self
            self.session = session
            // When this is false the handler is never called.
            if !session.start() { done.resume(throwing: URLError(.cannotLoadFromNetwork)) }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? ASPresentationAnchor()
    }
}

/// Keeps the sign-in in the login keychain.
enum Keychain {
    private static func item(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.tallow.timer", kSecAttrAccount: name]
    }

    static func load(_ name: String = "friends") -> Data? {
        var found: CFTypeRef?
        let query = item(name).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }

    static func save(_ data: Data?, _ name: String = "friends") {
        guard let data else { SecItemDelete(item(name) as CFDictionary); return }
        let status = SecItemUpdate(item(name) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound { SecItemAdd(item(name).merging([kSecValueData: data]) { $1 } as CFDictionary, nil) }
    }
}
